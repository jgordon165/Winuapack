"""Writes Windows shortcuts (.lnk) that work wherever the package is unzipped.
The format is Microsoft's MS-SHLLINK.

Windows won't open a shortcut that has only a relative path: it wants a full
one to start from, in an item ID list. So that names a place that doesn't
exist, and Windows goes on to the relative path. (Tried on Windows Server
2022: with a LinkInfo block too, it stops at the full path instead.)"""
import struct

HAS_ID_LIST, HAS_NAME, HAS_RELATIVE_PATH, IS_UNICODE = 0x01, 0x04, 0x08, 0x80
NOWHERE = ["C:\\", "Winuapack (relative)"]


def id_list(parts):
    items = [b"\x1f\x50" + bytes.fromhex("e04fd020ea3a6910a2d808002b30309d"),   # My Computer
             b"\x2f" + parts[0].encode().ljust(22, b"\0")]                      # the drive
    for i, name in enumerate(parts[1:], 2):
        last = i == len(parts)
        item = struct.pack("<HIIH", 0x32 if last else 0x31, 0, 0, 0x20 if last else 0x10) + name.encode("ascii") + b"\0"
        items.append(item + b"\0" * (len(item) % 2))
    data = b"".join(struct.pack("<H", len(i) + 2) + i for i in items) + b"\0\0"
    return struct.pack("<H", len(data)) + data


def shortcut(target, name):
    """The bytes of a shortcut to `target` ("SkiFree.exe"), beside it."""
    header = struct.pack("<I16sII", 0x4C, bytes.fromhex("0114020000000000C000000000000046"),
                         HAS_ID_LIST | HAS_NAME | HAS_RELATIVE_PATH | IS_UNICODE, 0x20)
    header += bytes(24)                                      # the target's times: not known
    header += struct.pack("<IiIHHII", 0, 0, 1, 0, 0, 0, 0)     # size, icon, show normally, no hot key

    def text(s):
        return struct.pack("<H", len(s)) + s.encode("utf-16-le")
    return header + id_list(NOWHERE + [target]) + text(name) + text(".\\" + target) + bytes(4)
