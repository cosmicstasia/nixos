"""Print the names of the certificates the firmware used to verify this boot.

The TPM event log also records the full list of enrolled keys, so only its
EV_EFI_VARIABLE_AUTHORITY events count.
"""

import re
import struct
import sys

AUTHORITY = 0x800000E0
DIGEST_SIZES = {0x04: 20, 0x0B: 32, 0x0C: 48, 0x0D: 64, 0x12: 32}
# X.509 commonName: OID 2.5.4.3, a string type, a short length, the text.
COMMON_NAME = re.compile(rb"\x06\x03\x55\x04\x03[\x0c\x13\x14\x16](.)", re.DOTALL)


def events(log):
    # The first event has the old fixed layout and describes the rest.
    offset = 32 + struct.unpack_from("<I", log, 28)[0]
    while offset + 12 <= len(log):
        _pcr, kind, digests = struct.unpack_from("<III", log, offset)
        offset += 12
        for _ in range(digests):
            offset += 2 + DIGEST_SIZES[struct.unpack_from("<H", log, offset)[0]]
        size = struct.unpack_from("<I", log, offset)[0]
        yield kind, log[offset + 4 : offset + 4 + size]
        offset += 4 + size


def subject(event):
    """Subject name in a UEFI_VARIABLE_DATA event holding one certificate."""
    name_length, data_length = struct.unpack_from("<QQ", event, 16)
    start = 32 + name_length * 2
    names = [
        event[m.end() : m.end() + m.group(1)[0]]
        for m in COMMON_NAME.finditer(event, start, start + data_length)
    ]
    # Issuer comes first, then the subject.
    return names[1 if len(names) > 1 else 0].decode("utf-8", "replace") if names else "unnamed entry"


def authorities(log):
    found = []
    for kind, data in events(log):
        if kind == AUTHORITY and len(data) >= 32:
            name = subject(data)
            if name not in found:
                found.append(name)
    return found


if __name__ == "__main__":
    with open(sys.argv[1], "rb") as f:
        print("\n".join(authorities(f.read())))
