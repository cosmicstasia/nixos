//! In-memory file + content index. Standard library only, no unsafe code.
//!
//! Files under the root (skipping hidden paths, symlinks and bulky build
//! directories) are tracked by path with their size and mtime. Text files up to
//! 2 MiB are also kept in memory and split into lowercase word tokens so that
//! content searches can intersect posting lists instantly.

use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::{self, BufReader, BufWriter, Read, Write};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

const MAX_FILE_SIZE: u64 = 2 * 1024 * 1024;
const MAX_ENTRIES: usize = 200_000;
const MAX_TEXT_BYTES: usize = 128 * 1024 * 1024;
const SKIP_DIRS: &[&str] = &[
    "node_modules",
    "target",
    "__pycache__",
    ".direnv",
    ".venv",
    "venv",
    "dist-newstyle",
];
const MAGIC: &[u8; 8] = b"DFIDX1\0\0";

#[derive(Clone)]
pub struct Entry {
    pub id: u32,
    pub rel: String,
    pub name: String,
    pub dir: String,
    name_lower: String,
    path_lower: String,
    pub is_dir: bool,
    pub size: u64,
    pub mtime: u128,
    pub text: Option<String>,
}

#[derive(Clone, Copy)]
struct Posting {
    id: u32,
    count: u32,
}

pub struct Index {
    pub root: PathBuf,
    next_id: u32,
    entries: HashMap<u32, Entry>,
    by_rel: HashMap<String, u32>,
    postings: HashMap<String, Vec<Posting>>,
    text_bytes: usize,
}

pub struct Hit {
    pub rel: String,
    pub name: String,
    pub dir: String,
    pub is_dir: bool,
    pub line: u32,
    pub snippet: String,
    pub score: i64,
}

struct Meta {
    rel: String,
    is_dir: bool,
    size: u64,
    mtime: u128,
}

#[derive(Default)]
pub struct ScanReport {
    pub added: usize,
    pub changed: usize,
    pub removed: usize,
}

impl ScanReport {
    pub fn dirty(&self) -> bool {
        self.added + self.changed + self.removed > 0
    }
}

impl Index {
    pub fn new(root: PathBuf) -> Self {
        Self {
            root,
            next_id: 1,
            entries: HashMap::new(),
            by_rel: HashMap::new(),
            postings: HashMap::new(),
            text_bytes: 0,
        }
    }

    pub fn file_count(&self) -> usize {
        self.entries.values().filter(|e| !e.is_dir).count()
    }

    pub fn dir_count(&self) -> usize {
        self.entries.values().filter(|e| e.is_dir).count()
    }

    pub fn content_count(&self) -> usize {
        self.entries.values().filter(|e| e.text.is_some()).count()
    }

    pub fn token_count(&self) -> usize {
        self.postings.len()
    }

    pub fn content_bytes(&self) -> usize {
        self.text_bytes
    }

    fn add_entry(&mut self, rel: String, meta: &Meta, text: Option<String>) -> u32 {
        let id = self.next_id;
        self.next_id += 1;
        let name = rel.rsplit('/').next().unwrap_or(&rel).to_string();
        let dir = match rel.rfind('/') {
            Some(pos) => rel[..pos].to_string(),
            None => String::new(),
        };
        let entry = Entry {
            id,
            name_lower: name.to_lowercase(),
            path_lower: rel.to_lowercase(),
            rel,
            name,
            dir,
            is_dir: meta.is_dir,
            size: meta.size,
            mtime: meta.mtime,
            text: text.clone(),
        };
        if let Some(t) = &entry.text {
            self.text_bytes += t.len();
            let counts = tokenize_counts(t);
            for (token, count) in counts {
                self.postings.entry(token).or_default().push(Posting { id, count });
            }
        }
        self.by_rel.insert(entry.rel.clone(), id);
        self.entries.insert(id, entry);
        id
    }

    fn remove_entry(&mut self, id: u32) {
        let Some(entry) = self.entries.remove(&id) else {
            return;
        };
        self.by_rel.remove(&entry.rel);
        if let Some(text) = &entry.text {
            self.text_bytes = self.text_bytes.saturating_sub(text.len());
            let tokens: HashSet<String> = tokenize_counts(text).into_keys().collect();
            for token in tokens {
                let mut empty = false;
                if let Some(list) = self.postings.get_mut(&token) {
                    if let Ok(pos) = list.binary_search_by_key(&id, |p| p.id) {
                        list.remove(pos);
                    }
                    empty = list.is_empty();
                }
                if empty {
                    self.postings.remove(&token);
                }
            }
        }
    }

    /// Walk the root and apply additions, changes and removals.
    pub fn scan(&mut self) -> ScanReport {
        let mut found: HashMap<String, Meta> = HashMap::new();
        let mut stack = vec![(self.root.clone(), String::new())];
        while let Some((dir_path, rel_dir)) = stack.pop() {
            let Ok(read_dir) = fs::read_dir(&dir_path) else {
                continue;
            };
            for item in read_dir.flatten() {
                if found.len() >= MAX_ENTRIES {
                    break;
                }
                let name = item.file_name();
                let Some(name) = name.to_str() else {
                    continue;
                };
                if name.starts_with('.') {
                    continue;
                }
                let Ok(file_type) = item.file_type() else {
                    continue;
                };
                if file_type.is_symlink() {
                    continue;
                }
                let rel = if rel_dir.is_empty() {
                    name.to_string()
                } else {
                    format!("{rel_dir}/{name}")
                };
                let full = item.path();
                let Ok(meta) = fs::symlink_metadata(&full) else {
                    continue;
                };
                let mtime = meta
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_nanos())
                    .unwrap_or(0);
                if meta.is_dir() {
                    if SKIP_DIRS.contains(&name) {
                        continue;
                    }
                    found.insert(
                        rel.clone(),
                        Meta {
                            rel,
                            is_dir: true,
                            size: 0,
                            mtime,
                        },
                    );
                    stack.push((full, {
                        if rel_dir.is_empty() {
                            name.to_string()
                        } else {
                            format!("{rel_dir}/{name}")
                        }
                    }));
                } else if meta.is_file() {
                    found.insert(
                        rel.clone(),
                        Meta {
                            rel,
                            is_dir: false,
                            size: meta.len(),
                            mtime,
                        },
                    );
                }
            }
        }

        let mut report = ScanReport::default();
        let gone: Vec<u32> = self
            .by_rel
            .iter()
            .filter(|(rel, _)| !found.contains_key(rel.as_str()))
            .map(|(_, id)| *id)
            .collect();
        for id in gone {
            self.remove_entry(id);
            report.removed += 1;
        }

        let root = self.root.clone();
        for meta in found.values() {
            if let Some(&id) = self.by_rel.get(&meta.rel) {
                let Some(entry) = self.entries.get(&id) else {
                    continue;
                };
                if entry.is_dir == meta.is_dir && entry.size == meta.size && entry.mtime == meta.mtime {
                    continue;
                }
                if meta.is_dir {
                    if let Some(entry) = self.entries.get_mut(&id) {
                        entry.is_dir = true;
                        entry.size = 0;
                        entry.mtime = meta.mtime;
                        entry.text = None;
                    }
                    report.changed += 1;
                    continue;
                }
                let new_text = read_text(&root.join(&meta.rel), meta.size, self.text_bytes);
                let same_text = self
                    .entries
                    .get(&id)
                    .map(|e| e.text.as_deref() == new_text.as_deref())
                    .unwrap_or(false);
                if same_text {
                    if let Some(entry) = self.entries.get_mut(&id) {
                        entry.size = meta.size;
                        entry.mtime = meta.mtime;
                    }
                } else {
                    self.remove_entry(id);
                    self.add_entry(meta.rel.clone(), meta, new_text);
                }
                report.changed += 1;
            } else {
                let text = if meta.is_dir {
                    None
                } else {
                    read_text(&root.join(&meta.rel), meta.size, self.text_bytes)
                };
                self.add_entry(meta.rel.clone(), meta, text);
                report.added += 1;
            }
        }
        report
    }

    pub fn search_name(&self, query: &str, limit: usize) -> Vec<Hit> {
        let q = query.trim().to_lowercase();
        let words: Vec<&str> = q.split_whitespace().collect();
        if words.is_empty() {
            return Vec::new();
        }
        let mut hits: Vec<(i64, Hit)> = Vec::new();
        for entry in self.entries.values() {
            let mut score: i64 = 0;
            let mut matched = true;
            for word in &words {
                if !entry.path_lower.contains(word) {
                    matched = false;
                    break;
                }
                if let Some(pos) = entry.name_lower.find(word) {
                    if pos == 0 {
                        score += 300;
                    } else if !entry.name_lower.as_bytes()[pos - 1].is_ascii_alphanumeric() {
                        score += 220;
                    } else {
                        score += 120;
                    }
                } else {
                    score += 40;
                }
            }
            if !matched {
                continue;
            }
            if entry.name_lower == q {
                score += 300;
            } else if entry.name_lower.starts_with(&format!("{q}.")) {
                score += 200;
            }
            let depth = entry.rel.matches('/').count();
            let name_len = entry.name_lower.chars().count().min(60) as i64;
            score -= name_len + (((depth + 1) * 6).min(60) as i64);
            hits.push((
                score,
                Hit {
                    rel: entry.rel.clone(),
                    name: entry.name.clone(),
                    dir: entry.dir.clone(),
                    is_dir: entry.is_dir,
                    line: 0,
                    snippet: String::new(),
                    score,
                },
            ));
        }
        hits.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.rel.cmp(&b.1.rel)));
        hits.truncate(limit);
        hits.into_iter().map(|(_, hit)| hit).collect()
    }

    pub fn search_content(&self, query: &str, limit: usize) -> Vec<Hit> {
        let tokens: Vec<String> = tokenize_counts(query).into_keys().collect();
        if tokens.is_empty() {
            return Vec::new();
        }
        // Union posting lists of every indexed token starting with each query word.
        let mut maps: Vec<HashMap<u32, u64>> = Vec::new();
        for token in &tokens {
            let mut counts: HashMap<u32, u64> = HashMap::new();
            for (indexed, posts) in &self.postings {
                if indexed.starts_with(token.as_str()) {
                    for post in posts {
                        *counts.entry(post.id).or_insert(0) += post.count as u64;
                    }
                }
            }
            if counts.is_empty() {
                return Vec::new();
            }
            maps.push(counts);
        }
        maps.sort_by_key(|m| m.len());
        let smallest = maps.remove(0);
        let mut hits: Vec<(i64, Hit)> = Vec::new();
        for (id, base) in smallest {
            let mut total = base;
            let mut matched = true;
            for other in &maps {
                match other.get(&id) {
                    Some(count) => total += *count,
                    None => {
                        matched = false;
                        break;
                    }
                }
            }
            if !matched {
                continue;
            }
            let Some(entry) = self.entries.get(&id) else {
                continue;
            };
            if entry.is_dir {
                continue;
            }
            let Some(text) = entry.text.as_deref() else {
                continue;
            };
            let name_hits = tokens
                .iter()
                .filter(|t| entry.name_lower.contains(t.as_str()))
                .count() as i64;
            let depth = entry.rel.matches('/').count();
            let score = (total.min(400) as i64) * 3 + name_hits * 250
                - (depth as i64) * 5
                - (entry.name_lower.chars().count().min(60) as i64) / 2;
            let (line, snippet) = make_snippet(text, &tokens);
            hits.push((
                score,
                Hit {
                    rel: entry.rel.clone(),
                    name: entry.name.clone(),
                    dir: entry.dir.clone(),
                    is_dir: false,
                    line,
                    snippet,
                    score,
                },
            ));
        }
        hits.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.rel.cmp(&b.1.rel)));
        hits.truncate(limit);
        hits.into_iter().map(|(_, hit)| hit).collect()
    }

    pub fn save(&self, path: &Path) -> io::Result<()> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                let _ = fs::set_permissions(parent, fs::Permissions::from_mode(0o700));
            }
        }
        let tmp = path.with_extension(format!("tmp.{}", std::process::id()));
        let file = File::create(&tmp)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = file.set_permissions(fs::Permissions::from_mode(0o600));
        }
        let mut out = BufWriter::new(file);
        out.write_all(MAGIC)?;
        write_str(&mut out, &self.root.to_string_lossy())?;
        out.write_all(&self.next_id.to_le_bytes())?;
        let mut entries: Vec<&Entry> = self.entries.values().collect();
        entries.sort_by_key(|e| e.id);
        out.write_all(&(entries.len() as u32).to_le_bytes())?;
        for entry in entries {
            out.write_all(&entry.id.to_le_bytes())?;
            out.write_all(&[u8::from(entry.is_dir)])?;
            out.write_all(&entry.size.to_le_bytes())?;
            out.write_all(&entry.mtime.to_le_bytes())?;
            write_str(&mut out, &entry.rel)?;
            write_str(&mut out, &entry.name)?;
            write_str(&mut out, &entry.dir)?;
            match &entry.text {
                Some(text) => {
                    out.write_all(&[1])?;
                    write_str(&mut out, text)?;
                }
                None => out.write_all(&[0])?,
            }
        }
        out.flush()?;
        drop(out);
        fs::rename(&tmp, path)
    }

    pub fn load(path: &Path, root: &Path) -> Option<Self> {
        let file = File::open(path).ok()?;
        let mut input = BufReader::new(file);
        let mut magic = [0u8; 8];
        input.read_exact(&mut magic).ok()?;
        if &magic != MAGIC {
            return None;
        }
        let stored_root = read_str(&mut input).ok()?;
        if stored_root != root.to_string_lossy() {
            return None;
        }
        let next_id = read_u32(&mut input).ok()?;
        let count = read_u32(&mut input).ok()?;
        let mut index = Self::new(root.to_path_buf());
        index.next_id = next_id;
        for _ in 0..count {
            let id = read_u32(&mut input).ok()?;
            let mut flags = [0u8; 1];
            input.read_exact(&mut flags).ok()?;
            let size = read_u64(&mut input).ok()?;
            let mtime = read_u128(&mut input).ok()?;
            let rel = read_str(&mut input).ok()?;
            let name = read_str(&mut input).ok()?;
            let dir = read_str(&mut input).ok()?;
            let mut has_text = [0u8; 1];
            input.read_exact(&mut has_text).ok()?;
            let text = if has_text[0] == 1 {
                Some(read_str(&mut input).ok()?)
            } else {
                None
            };
            let entry = Entry {
                id,
                name_lower: name.to_lowercase(),
                path_lower: rel.to_lowercase(),
                rel,
                name,
                dir,
                is_dir: flags[0] == 1,
                size,
                mtime,
                text,
            };
            index.by_rel.insert(entry.rel.clone(), id);
            if let Some(t) = &entry.text {
                index.text_bytes += t.len();
                let counts = tokenize_counts(t);
                for (token, count) in counts {
                    index.postings.entry(token).or_default().push(Posting { id, count });
                }
            }
            index.entries.insert(id, entry);
        }
        // Posting lists are written/added in ascending id order; sort defensively.
        for list in index.postings.values_mut() {
            list.sort_by_key(|p| p.id);
        }
        Some(index)
    }
}

fn read_text(path: &Path, size: u64, used_bytes: usize) -> Option<String> {
    if size > MAX_FILE_SIZE || used_bytes.saturating_add(size as usize) > MAX_TEXT_BYTES {
        return None;
    }
    let bytes = fs::read(path).ok()?;
    if bytes.iter().take(8192).any(|&b| b == 0) {
        return None;
    }
    String::from_utf8(bytes).ok()
}

fn tokenize_counts(text: &str) -> HashMap<String, u32> {
    let mut out = HashMap::new();
    let mut token = String::new();
    let mut flush = |token: &mut String, out: &mut HashMap<String, u32>| {
        if token.chars().count() >= 2 {
            *out.entry(token.clone()).or_insert(0) += 1;
        }
        token.clear();
    };
    for ch in text.chars() {
        if ch.is_alphanumeric() {
            for lower in ch.to_lowercase() {
                token.push(lower);
            }
        } else {
            flush(&mut token, &mut out);
        }
    }
    flush(&mut token, &mut out);
    out
}

fn make_snippet(text: &str, tokens: &[String]) -> (u32, String) {
    for (number, line) in text.lines().enumerate() {
        let lower = line.to_lowercase();
        let found = lower
            .split(|c: char| !c.is_alphanumeric())
            .any(|word| tokens.iter().any(|t| word.starts_with(t.as_str())));
        if found {
            let clean = line.split_whitespace().collect::<Vec<_>>().join(" ");
            let mut snippet: String = clean.chars().take(160).collect();
            if clean.chars().count() > 160 {
                snippet.push('…');
            }
            return ((number + 1) as u32, snippet);
        }
    }
    (0, String::new())
}

fn write_str<W: Write>(out: &mut W, value: &str) -> io::Result<()> {
    let bytes = value.as_bytes();
    if bytes.len() > u32::MAX as usize {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "string too large"));
    }
    out.write_all(&(bytes.len() as u32).to_le_bytes())?;
    out.write_all(bytes)
}

fn read_u32<R: Read>(input: &mut R) -> io::Result<u32> {
    let mut buf = [0u8; 4];
    input.read_exact(&mut buf)?;
    Ok(u32::from_le_bytes(buf))
}

fn read_u64<R: Read>(input: &mut R) -> io::Result<u64> {
    let mut buf = [0u8; 8];
    input.read_exact(&mut buf)?;
    Ok(u64::from_le_bytes(buf))
}

fn read_u128<R: Read>(input: &mut R) -> io::Result<u128> {
    let mut buf = [0u8; 16];
    input.read_exact(&mut buf)?;
    Ok(u128::from_le_bytes(buf))
}

fn read_str<R: Read>(input: &mut R) -> io::Result<String> {
    let len = read_u32(input)? as usize;
    if len > 512 * 1024 * 1024 {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "string too large"));
    }
    let mut buf = vec![0u8; len];
    input.read_exact(&mut buf)?;
    String::from_utf8(buf).map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))
}
