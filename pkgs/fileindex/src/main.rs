//! fileindex: indexes file names and text content in the home folder and
//! serves instant searches over a per-user Unix socket.
//!
//! Written in safe Rust: `#![forbid(unsafe_code)]`, standard library only.
#![forbid(unsafe_code)]

mod index;

use index::{Index, ScanReport};
use std::env;
use std::fs;
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex, RwLock};
use std::thread;
use std::time::Duration;

const POLL_SECONDS: u64 = 5;

struct Shared {
    index: RwLock<Index>,
    ready: AtomicBool,
    wake: (Mutex<bool>, Condvar),
}

fn state_dir() -> PathBuf {
    match env::var_os("XDG_STATE_HOME") {
        Some(dir) if !dir.is_empty() => PathBuf::from(dir).join("dotfiles/fileindex"),
        _ => PathBuf::from(env::var_os("HOME").unwrap_or_default()).join(".local/state/dotfiles/fileindex"),
    }
}

fn socket_path() -> PathBuf {
    if let Some(path) = env::var_os("FILEINDEX_SOCKET") {
        if !path.is_empty() {
            return PathBuf::from(path);
        }
    }
    match env::var_os("XDG_RUNTIME_DIR") {
        Some(dir) if !dir.is_empty() => PathBuf::from(dir).join("dotfiles/fileindex.sock"),
        _ => PathBuf::from(format!(
            "/tmp/fileindex-{}.sock",
            env::var("USER").unwrap_or_else(|_| "user".to_string())
        )),
    }
}

fn json_escape(value: &str) -> String {
    let mut out = String::with_capacity(value.len() + 2);
    for ch in value.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

fn write_search_json<W: Write>(out: &mut W, root: &Path, hits: &[index::Hit]) -> std::io::Result<()> {
    write!(out, "{{\"ok\":true,\"results\":[")?;
    for (i, hit) in hits.iter().enumerate() {
        if i > 0 {
            write!(out, ",")?;
        }
        let path = root.join(&hit.rel);
        write!(
            out,
            "{{\"kind\":\"{}\",\"folder\":{},\"path\":\"{}\",\"rel\":\"{}\",\"name\":\"{}\",\"dir\":\"{}\",\"line\":{},\"snippet\":\"{}\",\"score\":{}}}",
            if hit.is_dir { "folder" } else { "file" },
            hit.is_dir,
            json_escape(&path.to_string_lossy()),
            json_escape(&hit.rel),
            json_escape(&hit.name),
            json_escape(&hit.dir),
            hit.line,
            json_escape(&hit.snippet),
            hit.score
        )?;
    }
    writeln!(out, "]}}")
}

fn handle_connection(stream: UnixStream, shared: &Arc<Shared>) {
    let Ok(reader_stream) = stream.try_clone() else {
        return;
    };
    let mut reader = BufReader::new(reader_stream);
    let mut writer = BufWriter::new(stream);
    let mut line = String::new();
    if reader.read_line(&mut line).is_err() {
        return;
    }
    let line = line.trim_end_matches(['\n', '\r']);
    let parts: Vec<&str> = line.splitn(4, '\t').collect();
    let written = match parts.as_slice() {
        ["search", mode, limit, query] => {
            let limit: usize = limit.parse().unwrap_or(20).clamp(1, 500);
            let guard = match shared.index.read() {
                Ok(guard) => guard,
                Err(_) => return,
            };
            let hits = if *mode == "content" {
                guard.search_content(query, limit)
            } else {
                guard.search_name(query, limit)
            };
            write_search_json(&mut writer, &guard.root, &hits)
        }
        ["status"] => {
            let guard = match shared.index.read() {
                Ok(guard) => guard,
                Err(_) => return,
            };
            writeln!(
                writer,
                "{{\"ok\":true,\"ready\":{},\"files\":{},\"folders\":{},\"content_files\":{},\"tokens\":{},\"content_bytes\":{}}}",
                shared.ready.load(Ordering::SeqCst),
                guard.file_count(),
                guard.dir_count(),
                guard.content_count(),
                guard.token_count(),
                guard.content_bytes()
            )
        }
        ["reindex"] => {
            let (lock, cv) = &shared.wake;
            if let Ok(mut notified) = lock.lock() {
                *notified = true;
                cv.notify_all();
            }
            writeln!(writer, "{{\"ok\":true}}")
        }
        _ => writeln!(writer, "{{\"ok\":false,\"error\":\"unknown request\"}}"),
    };
    let _ = written.and_then(|_| writer.flush());
}

fn serve(root_arg: Option<PathBuf>) -> ExitCode {
    let root = root_arg
        .or_else(|| env::var_os("HOME").map(PathBuf::from))
        .unwrap_or_default();
    let Ok(root) = fs::canonicalize(&root) else {
        eprintln!("fileindex: root folder does not exist: {}", root.display());
        return ExitCode::FAILURE;
    };
    let dir = state_dir();
    if let Err(error) = fs::create_dir_all(&dir) {
        eprintln!("fileindex: cannot create {}: {error}", dir.display());
        return ExitCode::FAILURE;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&dir, fs::Permissions::from_mode(0o700));
    }
    let snapshot = dir.join("index.bin");

    let loaded = Index::load(&snapshot, &root);
    let had_snapshot = loaded.is_some();
    let index = loaded.unwrap_or_else(|| Index::new(root.clone()));
    let shared = Arc::new(Shared {
        index: RwLock::new(index),
        ready: AtomicBool::new(had_snapshot),
        wake: (Mutex::new(false), Condvar::new()),
    });

    let socket = socket_path();
    if let Some(parent) = socket.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if socket.exists() {
        let _ = fs::remove_file(&socket);
    }
    let listener = match UnixListener::bind(&socket) {
        Ok(listener) => listener,
        Err(error) => {
            eprintln!("fileindex: cannot bind {}: {error}", socket.display());
            return ExitCode::FAILURE;
        }
    };

    // Background scanner: full metadata walk every few seconds, reading only
    // new or changed files, then persisting the snapshot if anything changed.
    {
        let shared = Arc::clone(&shared);
        let snapshot = snapshot.clone();
        thread::spawn(move || loop {
            let report = {
                let mut guard = match shared.index.write() {
                    Ok(guard) => guard,
                    Err(_) => return,
                };
                let report = guard.scan();
                let should_save = report.dirty() || !had_snapshot;
                if should_save {
                    if let Err(error) = guard.save(&snapshot) {
                        eprintln!("fileindex: save failed: {error}");
                    }
                }
                report
            };
            let _ = report;
            shared.ready.store(true, Ordering::SeqCst);
            let (lock, cv) = &shared.wake;
            let Ok(guard) = lock.lock() else {
                return;
            };
            let Ok((_guard, _timeout)) = cv.wait_timeout(guard, Duration::from_secs(POLL_SECONDS)) else {
                continue;
            };
        });
    }

    for stream in listener.incoming() {
        let Ok(stream) = stream else {
            continue;
        };
        let shared = Arc::clone(&shared);
        thread::spawn(move || handle_connection(stream, &shared));
    }
    ExitCode::SUCCESS
}

fn send_request(request: &str) -> Result<String, String> {
    let socket = socket_path();
    let mut stream = UnixStream::connect(&socket)
        .map_err(|error| format!("fileindex is not running ({}: {error})", socket.display()))?;
    stream
        .write_all(request.as_bytes())
        .map_err(|error| error.to_string())?;
    stream.write_all(b"\n").map_err(|error| error.to_string())?;
    stream.flush().map_err(|error| error.to_string())?;
    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    reader.read_line(&mut line).map_err(|error| error.to_string())?;
    if line.is_empty() {
        return Err("fileindex closed the connection".to_string());
    }
    Ok(line.trim_end().to_string())
}

fn usage() -> ExitCode {
    eprintln!(
        "usage: fileindex serve [--root DIR]\n       fileindex search [--name|--content] [--limit N] QUERY...\n       fileindex status|reindex"
    );
    ExitCode::from(2)
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let Some(command) = args.first() else {
        return usage();
    };
    match command.as_str() {
        "serve" => {
            let mut root = None;
            let mut i = 1;
            while i < args.len() {
                if args[i] == "--root" && i + 1 < args.len() {
                    root = Some(PathBuf::from(&args[i + 1]));
                    i += 2;
                } else {
                    return usage();
                }
            }
            serve(root)
        }
        "search" => {
            let mut mode = "name";
            let mut limit: usize = 20;
            let mut words: Vec<String> = Vec::new();
            let mut i = 1;
            while i < args.len() {
                if args[i] == "--" {
                    words.extend(args[i + 1..].iter().cloned());
                    break;
                }
                match args[i].as_str() {
                    "--content" => mode = "content",
                    "--name" => mode = "name",
                    "--limit" if i + 1 < args.len() => {
                        match args[i + 1].parse::<usize>() {
                            Ok(value) => limit = value.clamp(1, 500),
                            Err(_) => return usage(),
                        }
                        i += 1;
                    }
                    other => words.push(other.to_string()),
                }
                i += 1;
            }
            let query: String = words
                .join(" ")
                .chars()
                .map(|c| if c == '\n' || c == '\r' || c == '\t' { ' ' } else { c })
                .collect();
            if query.trim().is_empty() {
                return usage();
            }
            let request = format!("search\t{mode}\t{limit}\t{}", query.trim());
            match send_request(&request) {
                Ok(response) => {
                    println!("{response}");
                    ExitCode::SUCCESS
                }
                Err(error) => {
                    eprintln!("fileindex: {error}");
                    ExitCode::FAILURE
                }
            }
        }
        "status" | "reindex" => match send_request(command) {
            Ok(response) => {
                println!("{response}");
                ExitCode::SUCCESS
            }
            Err(error) => {
                eprintln!("fileindex: {error}");
                ExitCode::FAILURE
            }
        },
        _ => usage(),
    }
}
