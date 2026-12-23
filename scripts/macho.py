"""Minimal Mach-O 64-bit reader / LC_LOAD_DYLIB injector (little endian, arm64).

Used by dump_il2cpp.py and build_ipa.py. Pure Python standard library.
"""

import struct
from dataclasses import dataclass, field

MH_MAGIC_64 = 0xFEEDFACF
MH_CIGAM_64 = 0xCFFAEDFE
FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
FAT_MAGIC_64 = 0xCAFEBABF
FAT_CIGAM_64 = 0xBFBAFECA

CPU_TYPE_ARM64 = 0x0100000C
CPU_SUBTYPE_MASK = 0x00FFFFFF
CPU_SUBTYPE_ARM64E = 2

LC_SEGMENT_64 = 0x19
LC_SYMTAB = 0x2
LC_LOAD_DYLIB = 0xC
LC_CODE_SIGNATURE = 0x1D

N_STAB = 0xE0
N_TYPE = 0x0E
N_UNDF = 0x0

HEADER_64 = struct.Struct("<IiiIIIII")           # 32 bytes
SEGMENT_64 = struct.Struct("<II16sQQQQIIII")     # 72 bytes
SECTION_64 = struct.Struct("<16s16sQQIIIIIIII")  # 80 bytes
SYMTAB = struct.Struct("<IIII")                  # 16 bytes (after cmd/cmdsize)
NLIST_64 = struct.Struct("<IBBHQ")               # 16 bytes
DYLIB_COMMAND = struct.Struct("<IIIIII")         # 24 bytes
LINKEDIT_DATA = struct.Struct("<II")             # 8 bytes


class MachOError(Exception):
    pass


@dataclass
class LoadCommand:
    cmd: int
    cmdsize: int
    raw: bytes


@dataclass
class Symbol:
    name: str
    value: int
    type: int
    sect: int


@dataclass
class MachOSlice:
    data: bytearray
    offset: int
    size: int
    ncmds: int = 0
    sizeofcmds: int = 0
    commands: list = field(default_factory=list)
    segments: dict = field(default_factory=dict)
    symtab: dict = field(default_factory=dict)
    text_vmaddr: int = 0
    text_fileoff: int = 0
    first_section_off: int = 0

    def parse(self):
        if self.size < HEADER_64.size:
            raise MachOError("slice too small for mach_header_64")
        magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = \
            HEADER_64.unpack_from(self.data, self.offset)
        if magic != MH_MAGIC_64:
            raise MachOError(f"expected MH_MAGIC_64, got 0x{magic:08x}")
        self.ncmds = ncmds
        self.sizeofcmds = sizeofcmds
        self.commands = []
        self.segments = {}
        self.symtab = {}

        pos = self.offset + HEADER_64.size
        end = pos + sizeofcmds
        if end > self.offset + self.size:
            raise MachOError("load commands exceed slice size")

        for _ in range(ncmds):
            if pos + 8 > end:
                raise MachOError("truncated load command header")
            cmd, cmdsize = struct.unpack_from("<II", self.data, pos)
            if cmdsize < 8 or pos + cmdsize > end:
                raise MachOError(f"invalid load command size {cmdsize} for cmd 0x{cmd:x}")
            raw = bytes(self.data[pos:pos + cmdsize])
            self.commands.append(LoadCommand(cmd, cmdsize, raw))

            if cmd == LC_SEGMENT_64 and cmdsize >= SEGMENT_64.size:
                (_, _, seg_raw, vmaddr, vmsize, fileoff, filesize, maxprot, initprot,
                 nsects, flags_) = SEGMENT_64.unpack_from(raw, 0)
                segname = seg_raw.rstrip(b"\0").decode("ascii", "replace")
                sections = []
                sec_pos = SEGMENT_64.size
                for s in range(nsects):
                    if sec_pos + SECTION_64.size > cmdsize:
                        raise MachOError("truncated section_64")
                    sect = SECTION_64.unpack_from(raw, sec_pos)
                    sectname = sect[0].rstrip(b"\0").decode("ascii", "replace")
                    sections.append({"name": sectname, "offset": sect[4], "size": sect[3],
                                     "addr": sect[2]})
                    sec_pos += SECTION_64.size
                self.segments[segname] = {
                    "vmaddr": vmaddr, "vmsize": vmsize, "fileoff": fileoff,
                    "filesize": filesize, "maxprot": maxprot, "initprot": initprot,
                    "sections": sections,
                }
            elif cmd == LC_SYMTAB and cmdsize >= 24:
                symoff, nsyms, stroff, strsize = SYMTAB.unpack_from(raw, 8)
                self.symtab = {"symoff": symoff, "nsyms": nsyms,
                               "stroff": stroff, "strsize": strsize}
            pos += cmdsize

        text = self.segments.get("__TEXT")
        if text:
            self.text_vmaddr = text["vmaddr"]
            self.text_fileoff = text["fileoff"]
            offs = [s["offset"] for s in text["sections"]
                    if s["offset"] > HEADER_64.size + sizeofcmds]
            self.first_section_off = min(offs) if offs else max(
                0x4000, HEADER_64.size + sizeofcmds + 4096)
        else:
            self.first_section_off = max(0x4000, HEADER_64.size + sizeofcmds + 4096)
        return self

    def iter_symbols(self):
        if not self.symtab:
            return
        symoff = self.symtab["symoff"]
        nsyms = self.symtab["nsyms"]
        stroff = self.symtab["stroff"]
        strsize = self.symtab["strsize"]
        sym_file = symoff
        str_file = stroff
        if sym_file < 0 or str_file < 0:
            return
        if sym_file + nsyms * NLIST_64.size > self.size:
            return
        if str_file + strsize > self.size:
            return
        strtab = bytes(self.data[self.offset + str_file:self.offset + str_file + strsize])
        for i in range(nsyms):
            n_strx, n_type, n_sect, n_desc, n_value = \
                NLIST_64.unpack_from(self.data, self.offset + sym_file + i * NLIST_64.size)
            if (n_type & N_STAB) or (n_type & N_TYPE) == N_UNDF:
                continue
            if n_strx >= strsize:
                continue
            name = strtab[n_strx:strtab.find(b"\0", n_strx)].decode("ascii", "replace")
            yield Symbol(name=name, value=n_value, type=n_type, sect=n_sect)

    def find_symbol(self, name):
        if not name.startswith("_"):
            name = "_" + name
        for sym in self.iter_symbols():
            if sym.name == name:
                return sym
        return None

    def inject_dylib(self, dylib_path):
        """Append an LC_LOAD_DYLIB, strip LC_CODE_SIGNATURE (caller must re-sign)."""
        if not dylib_path.startswith("@"):
            raise MachOError("dylib_path must start with @executable_path/, @rpath/ or @loader_path/")
        path_bytes = dylib_path.encode("utf-8") + b"\0"
        cmdsize = (DYLIB_COMMAND.size + len(path_bytes) + 7) & ~7
        load_cmd = DYLIB_COMMAND.pack(LC_LOAD_DYLIB, cmdsize, DYLIB_COMMAND.size,
                                      0, 0x10000, 0x10000) + path_bytes
        load_cmd += b"\0" * (cmdsize - len(load_cmd))

        kept = [lc.raw for lc in self.commands if lc.cmd != LC_CODE_SIGNATURE]
        new_sizeofcmds = sum(len(c) for c in kept) + len(load_cmd)
        if HEADER_64.size + new_sizeofcmds > self.first_section_off:
            raise MachOError(
                f"no room for LC_LOAD_DYLIB: need 0x{HEADER_64.size + new_sizeofcmds:x}, "
                f"available 0x{self.first_section_off:x}"
            )

        magic, cputype, cpusubtype, filetype, _, _, flags, reserved = \
            HEADER_64.unpack_from(self.data, self.offset)

        blob = b"".join(kept) + load_cmd
        blob += b"\0" * (self.sizeofcmds - len(blob)) if len(blob) < self.sizeofcmds else b""
        lc_start = self.offset + HEADER_64.size
        self.data[lc_start:lc_start + len(blob)] = blob

        HEADER_64.pack_into(self.data, self.offset, magic, cputype, cpusubtype,
                            filetype, len(kept) + 1, new_sizeofcmds, flags, reserved)
        self.parse()
        return True


class MachOFile:
    """Represent a thin or universal (fat) Mach-O file and edit its arm64 slice."""

    def __init__(self, data):
        self.data = bytearray(data)
        self.fat = False
        self.fat_entries = []
        self.slice = self._select_slice()

    def _select_slice(self):
        magic = struct.unpack_from("<I", self.data, 0)[0]
        if magic in (FAT_MAGIC, FAT_CIGAM):
            self.fat = True
            _, nfat = struct.unpack_from(">II", self.data, 0)
            pos = 8
            entries = []
            for _ in range(nfat):
                cputype, cpusubtype, off, size, align = struct.unpack_from(">IIIII", self.data, pos)
                entries.append([cputype, cpusubtype, off, size, align, pos, False])
                pos += 20
            self.fat_entries = entries
        elif magic in (FAT_MAGIC_64, FAT_CIGAM_64):
            self.fat = True
            _, nfat = struct.unpack_from(">II", self.data, 0)
            pos = 8
            entries = []
            for _ in range(nfat):
                cputype, cpusubtype, off, size, align, _res = struct.unpack_from(">IIQQII", self.data, pos)
                entries.append([cputype, cpusubtype, off, size, align, pos, True])
                pos += 32
            self.fat_entries = entries
        else:
            return MachOSlice(self.data, 0, len(self.data)).parse()

        arm64 = [e for e in self.fat_entries if e[0] == CPU_TYPE_ARM64]
        if not arm64:
            raise MachOError("no arm64 slice found in fat binary")
        arm64.sort(key=lambda e: (e[1] & CPU_SUBTYPE_MASK) == CPU_SUBTYPE_ARM64E)
        chosen = arm64[0]
        return MachOSlice(self.data, chosen[2], chosen[3]).parse()

    @classmethod
    def from_path(cls, path):
        with open(path, "rb") as f:
            return cls(f.read())

    def write(self, path):
        with open(path, "wb") as f:
            f.write(self.data)

    def inject_dylib(self, dylib_path):
        return self.slice.inject_dylib(dylib_path)

    def find_symbol(self, name):
        return self.slice.find_symbol(name)

    def iter_symbols(self):
        return self.slice.iter_symbols()
