#!/usr/bin/env python3
"""Expose Snapper root snapshots as bootable Limine entries.

Each entry boots a writable Btrfs snapshot clone of the Snapper snapshot, using
the kernel/initrd of the NixOS generation whose /etc/static matches the
snapshot.  The clone lives in the top-level subvolume @limine-snapshot-boot and
its /etc/fstab is rewritten to point its root line at that clone, so the
system's remount-fs step sees a consistent root subvolume.

With --secure-boot, Limine only accepts the menu whose hash is embedded in its
signed EFI binary, so every menu change also needs a newly signed binary. The
finished menu goes next to that binary (EFI/limine/limine.conf), which Limine
reads before /limine/limine.conf. NixOS generations from before Secure Boot
only edit the latter, so booting one cannot break the signed pair. The menu is
always built from a root-owned copy of what the NixOS installer wrote, never
from the unprotected EFI partition.
"""

import argparse
import fcntl
import functools
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path

BEGIN = "# >>> limine-snapper-sync"
END = "# <<< limine-snapper-sync"
CLONE_SUBVOL = "@limine-snapshot-boot"
UNBOOTABLE = 3  # exit status: Limine would refuse its current menu


def dest_name(path):
    if path.startswith("/nix/store/"):
        rel = path[len("/nix/store/") :]
    else:
        rel = path.lstrip("/")
    return rel.replace("/", "-")


def readlink_or_none(path):
    try:
        return os.readlink(path)
    except OSError:
        return None


def load_generations(profiles_dir):
    gens = {}
    for entry in Path(profiles_dir).glob("system-*-link"):
        m = re.fullmatch(r"system-(\d+)-link", entry.name)
        if not m:
            continue
        num = int(m.group(1))
        etc = readlink_or_none(entry / "etc")
        if not etc:
            continue
        try:
            boot = json.loads((entry / "boot.json").read_text())["org.nixos.bootspec.v1"]
            gens[num] = {
                "num": num,
                "etc": etc,
                "init": boot["init"],
                "kernel": boot["kernel"],
                "initrd": boot.get("initrd"),
                "params": boot.get("kernelParams", []),
            }
        except (OSError, KeyError, ValueError):
            continue
    return gens


def parse_snapshot_info(info_path):
    root = ET.parse(info_path).getroot()

    def text(tag):
        el = root.find(tag)
        return el.text.strip() if el is not None and el.text else ""

    return {
        "num": int(text("num")),
        "date": text("date"),
        "description": text("description"),
    }


def load_snapshots(args, gens):
    snapshots = []
    snapshots_dir = Path(args.snapshots_dir)
    kernels_dir = Path(args.limine_dir) / "kernels"
    for entry in sorted(snapshots_dir.iterdir(), key=lambda p: p.name):
        if not entry.is_dir() or not entry.name.isdigit():
            continue
        info = entry / "info.xml"
        if not info.is_file():
            continue
        try:
            meta = parse_snapshot_info(info)
        except (OSError, ET.ParseError, ValueError):
            continue
        snap_root = entry / "snapshot"
        etc_target = readlink_or_none(snap_root / "etc" / "static")
        if not etc_target:
            continue
        candidates = []
        for gen in gens.values():
            if gen["etc"] != etc_target:
                continue
            kernel = kernels_dir / dest_name(gen["kernel"])
            initrd = kernels_dir / dest_name(gen["initrd"]) if gen["initrd"] else None
            if kernel.is_file() and (initrd is None or initrd.is_file()):
                candidates.append(gen)
        if not candidates:
            continue
        meta["gen"] = max(candidates, key=lambda g: g["num"])
        snapshots.append(meta)
    return snapshots


def resolve_in_clone(path, clone_root):
    """Resolve symlinks as if clone_root were / (store paths stay global)."""
    path = Path(path)
    for _ in range(16):
        if not path.is_symlink():
            return path
        target = os.readlink(path)
        if target.startswith("/nix/store/"):
            path = Path(target)
        elif target.startswith("/"):
            path = clone_root / target.lstrip("/")
        else:
            path = path.parent / target
    return path


def patch_fstab(clone_root, clone_subvol):
    """Point the clone's /etc/fstab root line at its own writable subvolume."""
    fstab = clone_root / "etc" / "fstab"
    resolved = resolve_in_clone(fstab, clone_root)
    if not resolved.is_file():
        return
    try:
        content = resolved.read_text()
    except OSError:
        return
    out = []
    changed = False
    for line in content.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            out.append(line)
            continue
        fields = line.split()
        if len(fields) >= 4 and fields[1] == "/" and fields[2] == "btrfs":
            opts = fields[3].split(",")
            new_opts = []
            found = False
            for opt in opts:
                if opt.startswith("subvol="):
                    new_opts.append(f"subvol={clone_subvol}")
                    found = True
                else:
                    new_opts.append(opt)
            if not found:
                new_opts.append(f"subvol={clone_subvol}")
            fields[3] = ",".join(new_opts)
            out.append(" ".join(fields))
            changed = True
        else:
            out.append(line)
    if not changed:
        return
    new_content = "\n".join(out) + ("\n" if content.endswith("\n") else "")
    if not fstab.is_symlink() and fstab.exists():
        if new_content == content:
            return
    if fstab.is_symlink() or fstab.exists():
        fstab.unlink()
    fstab.write_text(new_content)
    os.chmod(fstab, 0o644)


def current_root_subvol():
    try:
        cmdline = Path("/proc/cmdline").read_text()
    except OSError:
        return None
    m = re.search(r"(?:^|\s)rootflags=([^\s]+)", cmdline)
    if not m:
        return None
    for opt in m.group(1).split(","):
        if opt.startswith("subvol="):
            return opt.split("=", 1)[1].lstrip("/")
    return None


def btrfs(*cmd):
    full = ["btrfs", *cmd]
    proc = subprocess.run(full, text=True, capture_output=True, env={**os.environ, "LC_ALL": "C"})
    if proc.returncode != 0:
        raise RuntimeError(f"{' '.join(full)} failed: {proc.stderr.strip()}")
    return proc


def clone_revision(path):
    """Identify a specific subvolume and its last modifying transaction."""
    result = btrfs("subvolume", "show", str(path))
    fields = dict(line.strip().split(":", 1) for line in result.stdout.splitlines() if ":" in line)
    uuid = fields.get("UUID", "").strip()
    generation = fields.get("Generation", "").strip()
    if not re.fullmatch(r"[0-9a-fA-F-]{36}", uuid) or not generation.isdigit():
        raise RuntimeError(f"Unable to identify clone revision for {path}")
    return f"{uuid} {generation}\n"


def prune_clones(top, wanted, current_subvol):
    candidates = []
    for child in top.iterdir():
        if not child.name.isdigit() or not child.is_dir() or child.is_symlink():
            continue
        if int(child.name) in wanted or current_subvol == f"{CLONE_SUBVOL}/{child.name}":
            continue
        baseline = top / f".{child.name}.revision"
        # Legacy clones may contain recovery work. Never infer a baseline.
        if baseline.is_file():
            candidates.append((child, baseline))
    if candidates:
        btrfs("filesystem", "sync", str(top))
    for child, baseline in candidates:
        if baseline.read_text() != clone_revision(child):
            continue
        btrfs("subvolume", "delete", str(child))
        baseline.unlink()


def manage_clones(args, snapshots):
    root_device = args.root_device
    mount_dir = Path(tempfile.mkdtemp(prefix="limine-snapper-", dir="/run"))
    mounted = False
    current_subvol = current_root_subvol()
    mappings = {}
    try:
        proc = subprocess.run(
            ["mount", "-t", "btrfs", "-o", "subvol=/", root_device, str(mount_dir)],
            text=True,
            capture_output=True,
        )
        if proc.returncode != 0:
            raise RuntimeError(f"mount {root_device} failed: {proc.stderr.strip()}")
        mounted = True
        top = mount_dir / CLONE_SUBVOL
        if not top.exists():
            btrfs("subvolume", "create", str(top))
        snapshot_subvol = args.snapshot_subvol.strip("/")
        prune_clones(top, {s["num"] for s in snapshots}, current_subvol)
        created = []
        for snap in snapshots:
            sid = snap["num"]
            clone = top / str(sid)
            source = mount_dir / snapshot_subvol / str(sid) / "snapshot"
            if not clone.exists():
                if not source.exists():
                    continue
                btrfs("subvolume", "snapshot", str(source), str(clone))
                created.append(clone)
            clone_subvol = f"{CLONE_SUBVOL}/{sid}"
            patch_fstab(clone, clone_subvol)
            mappings[sid] = clone_subvol
        if created:
            # Commit the fstab patch before recording the initial generation.
            btrfs("filesystem", "sync", str(top))
            for clone in created:
                (top / f".{clone.name}.revision").write_text(clone_revision(clone))
        return mappings
    finally:
        if mounted:
            subprocess.run(["umount", str(mount_dir)], capture_output=True, text=True)
        try:
            mount_dir.rmdir()
        except OSError:
            pass


def format_date(date_str):
    try:
        dt = (
            datetime.strptime(date_str, "%Y-%m-%d %H:%M:%S")
            .replace(tzinfo=timezone.utc)
            .astimezone()
        )
        return dt.strftime("%Y-%m-%d %H:%M")
    except ValueError:
        return date_str


def clean_text(text, limit=96):
    text = re.sub(r"[\x00-\x1f]+", " ", text).strip()
    return text[:limit]


def cmdline_for(gen, args, clone_subvol):
    params = [
        p
        for p in gen["params"]
        if not p.startswith(("root=", "rootflags=", "rootfstype="))
    ]
    parts = [
        f"init={gen['init']}",
        f"root={args.root_spec}",
        "rootfstype=btrfs",
        f"rootflags=subvol={clone_subvol}",
        "rw",
    ] + params
    return " ".join(parts)


@functools.lru_cache(maxsize=None)
def file_hash(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "blake2b").hexdigest()


def boot_uri(args, store_path):
    uri = "boot():/limine/kernels/" + dest_name(store_path)
    # Hash the store file, not the copy on the unprotected EFI partition.
    return f"{uri}#{file_hash(store_path)}" if args.secure_boot else uri


def render_entries(args, snapshots, mappings):
    lines = [
        "/+Snapshots",
        "comment: Bootable root snapshots from Snapper (writable COW clone)",
    ]
    count = 0
    for snap in sorted(snapshots, key=lambda s: (s["date"], s["num"]), reverse=True):
        sid = snap["num"]
        clone_subvol = mappings.get(sid)
        if not clone_subvol:
            continue
        gen = snap["gen"]
        kernel = Path(args.limine_dir) / "kernels" / dest_name(gen["kernel"])
        if not kernel.is_file():
            continue
        initrd = Path(args.limine_dir) / "kernels" / dest_name(gen["initrd"]) if gen["initrd"] else None
        if initrd is not None and not initrd.is_file():
            continue
        label = clean_text(
            f"Snapshot {sid} - {format_date(snap['date'])} ({snap['description'] or 'snapshot'})"
        )
        lines += [
            f"//{label}",
            f"comment: Snapper snapshot {sid}, NixOS generation {gen['num']}, subvol {clone_subvol}",
            "protocol: linux",
            "kernel_path: " + boot_uri(args, gen["kernel"]),
            "cmdline: " + cmdline_for(gen, args, clone_subvol),
        ]
        if initrd is not None:
            lines.append("module_path: " + boot_uri(args, gen["initrd"]))
        count += 1
    if count == 0:
        lines.append("comment: No bootable snapshots found")
    return "\n".join(lines)


def merge_block(text, block):
    if BEGIN in text and END in text:
        start = text.index(BEGIN)
        end = text.index(END, start)
        return text[:start] + BEGIN + "\n" + block + "\n" + END + text[end + len(END) :]
    if text and not text.endswith("\n"):
        text += "\n"
    return text + f"\n{BEGIN}\n{block}\n{END}\n"


def write_atomic(path, data):
    tmp = path.with_name(path.name + ".tmp")
    with open(tmp, "wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def update_config(path, block):
    path = Path(path)
    text = path.read_text()
    new = merge_block(text, block)
    if new == text:
        return False
    write_atomic(path, new.encode())
    return True


class SignedMenu:
    """The signed Limine binary and the one menu it accepts."""

    def __init__(self, args):
        self.efi = Path(args.efi_binary)
        self.menu = self.efi.with_name("limine.conf")
        self.installer_menu = Path(args.limine_config)
        self.pristine = Path(args.pristine_efi)
        self.keys = Path(args.sbctl_dir) / "keys"
        self.base = Path(args.state_dir) / "base.conf"

    def accepts(self, data, efi=None):
        """Whether the binary is signed by us and embeds the hash of data."""
        efi = efi or self.efi
        if not efi.is_file() or hashlib.blake2b(data).hexdigest().encode() not in efi.read_bytes():
            return False
        cert = str(self.keys / "db/db.pem")
        result = subprocess.run(["sbverify", "--cert", cert, str(efi)], capture_output=True)
        return result.returncode == 0

    def bootable(self):
        live = self.menu if self.menu.is_file() else self.installer_menu
        return live.is_file() and self.accepts(live.read_bytes())

    def capture(self):
        """Adopt the menu the NixOS installer has just written."""
        data = self.installer_menu.read_bytes()
        self.base.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        write_atomic(self.base, data)
        # The installer signed its own menu, so the previous one must go now:
        # that pair boots even if the rest of the sync fails.
        if self.accepts(data):
            self.menu.unlink(missing_ok=True)

    def publish(self, text):
        data = text.encode()
        if self.menu.is_file() and self.menu.read_bytes() == data and self.accepts(data):
            return False
        new = self.efi.with_name(self.efi.name + ".new")
        try:
            shutil.copyfile(self.pristine, new)
            for command in (
                ["limine", "enroll-config", str(new), hashlib.blake2b(data).hexdigest()],
                ["sbctl", "sign", str(new)],
            ):
                proc = subprocess.run(command, text=True, capture_output=True)
                if proc.returncode != 0:
                    raise RuntimeError(f"{' '.join(command[:2])} failed: {(proc.stderr or proc.stdout).strip()}")
            if not self.accepts(data, new):
                raise RuntimeError("the newly signed Limine binary did not verify")
            with open(new, "rb+") as f:
                os.fsync(f.fileno())
            # Both files are ready; only two renames separate old from new.
            write_atomic(self.menu, data)
            os.replace(new, self.efi)
        finally:
            new.unlink(missing_ok=True)
            os.sync()
        return True


def sync_signed(args):
    signed = SignedMenu(args)
    if not args.installed and not (signed.keys.is_dir() and signed.base.is_file()):
        # `nh os switch` activates before it installs the bootloader, so this
        # runs once before there are keys. The old menu still boots.
        print("waiting for the signed bootloader to be installed")
        return 0
    try:
        if not signed.keys.is_dir():
            raise RuntimeError(f"no Secure Boot keys in {signed.keys}")
        if args.installed:
            signed.capture()
        elif (current_root_subvol() or "").startswith(CLONE_SUBVOL):
            # A booted snapshot holds an outdated copy of the menu.
            print("running from a snapshot; leaving the boot menu alone")
            return 0
        snapshots = load_snapshots(args, load_generations(args.profiles_dir))
        mappings = manage_clones(args, snapshots)
        block = render_entries(args, snapshots, mappings)
        signed.publish(merge_block(signed.base.read_text(), block))
        return 0
    except (OSError, RuntimeError) as error:
        print(f"limine-snapper-sync: {error}", file=sys.stderr)
        return 1 if signed.bootable() else UNBOOTABLE


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--limine-config", default="/boot/limine/limine.conf")
    parser.add_argument("--limine-dir", default="/boot/limine")
    parser.add_argument("--snapshots-dir", default="/.snapshots")
    parser.add_argument("--profiles-dir", default="/nix/var/nix/profiles")
    parser.add_argument("--root-spec", required=True)
    parser.add_argument("--root-device", required=True)
    parser.add_argument("--snapshot-subvol", default="@snapshots")
    parser.add_argument("--lock-file", default="/run/limine-snapper-sync.lock")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--secure-boot", action="store_true")
    parser.add_argument("--installed", action="store_true",
                        help="the NixOS installer has just written the menu")
    parser.add_argument("--efi-binary", default="/boot/efi/limine/BOOTX64.EFI")
    parser.add_argument("--pristine-efi")
    parser.add_argument("--sbctl-dir", default="/var/lib/sbctl")
    parser.add_argument("--state-dir", default="/var/lib/limine-snapper-sync")
    args = parser.parse_args(argv)

    if args.dry_run:
        snapshots = load_snapshots(args, load_generations(args.profiles_dir))
        mappings = {s["num"]: f"{CLONE_SUBVOL}/{s['num']}" for s in snapshots}
        print(render_entries(args, snapshots, mappings))
        return 0

    lock_path = Path(args.lock_file)
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with open(lock_path, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        config_path = Path(args.limine_config)
        if not config_path.exists():
            print(f"limine config not found: {config_path}", file=sys.stderr)
            return 1
        if args.secure_boot:
            return sync_signed(args)
        snapshots = load_snapshots(args, load_generations(args.profiles_dir))
        mappings = manage_clones(args, snapshots)
        update_config(config_path, render_entries(args, snapshots, mappings))
    return 0


if __name__ == "__main__":
    sys.exit(main())
