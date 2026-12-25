import json
import struct
import subprocess
import sys
from urllib.parse import urlsplit

XDG_OPEN = "@XDG_OPEN@"


def read_message():
    raw_length = sys.stdin.buffer.read(4)
    if len(raw_length) != 4:
        return None
    length = struct.unpack("<I", raw_length)[0]
    if length > 1048576:
        return None
    data = sys.stdin.buffer.read(length)
    if len(data) != length:
        return None
    try:
        return json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None


def write_message(message):
    data = json.dumps(message).encode("utf-8")
    sys.stdout.buffer.write(struct.pack("<I", len(data)))
    sys.stdout.buffer.write(data)
    sys.stdout.buffer.flush()


def main():
    message = read_message()
    if not isinstance(message, dict):
        write_message({"ok": False, "error": "invalid request"})
        return

    url = message.get("url")
    if not isinstance(url, str) or len(url) > 8192:
        write_message({"ok": False, "error": "invalid URL"})
        return
    if any(ord(ch) < 0x20 or ch.isspace() for ch in url):
        write_message({"ok": False, "error": "invalid URL"})
        return

    try:
        parsed = urlsplit(url)
    except ValueError:
        write_message({"ok": False, "error": "invalid URL"})
        return
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        write_message({"ok": False, "error": "unsupported URL"})
        return

    try:
        subprocess.Popen(
            [XDG_OPEN, url],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
            close_fds=True,
        )
    except OSError as error:
        write_message({"ok": False, "error": str(error)})
        return

    write_message({"ok": True})


if __name__ == "__main__":
    main()
