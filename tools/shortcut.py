"""Writes Windows shortcuts (.lnk) that keep working wherever the package is
unzipped: they hold the target's path relative to the shortcut and no full
path. The format is Microsoft's MS-SHLLINK."""
import struct

HAS_NAME, HAS_RELATIVE_PATH, HAS_ICON, IS_UNICODE = 0x04, 0x08, 0x40, 0x80


def shortcut(relative, name="", icon="", icon_index=0):
    """The bytes of a shortcut to `relative` (".\\\\SkiFree.exe")."""
    flags = HAS_RELATIVE_PATH | IS_UNICODE | (HAS_NAME if name else 0) | (HAS_ICON if icon else 0)
    header = struct.pack("<I16sII", 0x4C, bytes.fromhex("0114020000000000C000000000000046"), flags, 0x20)
    header += bytes(24)                                             # the target's times: not known
    header += struct.pack("<IiIHHII", 0, icon_index, 1, 0, 0, 0, 0)   # size, icon, show normally, no hot key

    def text(s):
        return struct.pack("<H", len(s)) + s.encode("utf-16-le")
    return header + (text(name) if name else b"") + text(relative) + (text(icon) if icon else b"") + bytes(4)
