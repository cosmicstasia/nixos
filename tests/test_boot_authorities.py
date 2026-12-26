import importlib.util
import struct
import unittest
from pathlib import Path

script = Path(__file__).resolve().parents[1] / "pkgs/eac/boot_authorities.py"
spec = importlib.util.spec_from_file_location("boot_authorities", script)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def certificate(issuer, subject):
    return b"".join(
        b"\x06\x03\x55\x04\x03\x0c" + bytes([len(name)]) + name.encode()
        for name in (issuer, subject)
    )


def event(kind, data):
    digests = struct.pack("<H", 4) + bytes(20) + struct.pack("<H", 11) + bytes(32)
    return struct.pack("<III", 7, kind, 2) + digests + struct.pack("<I", len(data)) + data


def variable(data):
    name = "db".encode("utf-16-le")
    return bytes(16) + struct.pack("<QQ", 2, len(data)) + name + data


class BootAuthorityTests(unittest.TestCase):
    def test_only_keys_that_verified_the_boot_count(self):
        header = bytes(28) + struct.pack("<I", 5) + b"Spec\0"
        ca = certificate("CachyOS EAC CA", "CachyOS EAC CA")
        log = (
            header
            # Every enrolled key is measured, including the unused one.
            + event(0x80000001, variable(certificate("Database Key", "Database Key") + ca))
            + event(0x800000E0, variable(certificate("Microsoft Root", "Microsoft UEFI CA")))
            + event(0x800000E0, variable(ca))
            + event(0x800000E0, variable(ca))
        )
        self.assertEqual(module.authorities(log), ["Microsoft UEFI CA", "CachyOS EAC CA"])


if __name__ == "__main__":
    unittest.main()
