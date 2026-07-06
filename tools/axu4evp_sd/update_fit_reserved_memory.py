#!/usr/bin/env python3
import argparse
import binascii
import hashlib
import struct

FDT_MAGIC = 0xD00DFEED
FDT_BEGIN_NODE = 1
FDT_END_NODE = 2
FDT_PROP = 3
FDT_NOP = 4
FDT_END = 9


def align4(value):
    return (value + 3) & ~3


def cstring(data, offset):
    end = data.index(b"\0", offset)
    return data[offset:end].decode("ascii")


class Node:
    def __init__(self, name):
        self.name = name
        self.props = []
        self.children = []

    def prop(self, name):
        for prop_name, value in self.props:
            if prop_name == name:
                return value
        return None

    def set_prop(self, name, value):
        for idx, (prop_name, _) in enumerate(self.props):
            if prop_name == name:
                self.props[idx] = (name, value)
                return
        self.props.append((name, value))

    def remove_children_named(self, name):
        self.children = [child for child in self.children if child.name != name]

    def child_base(self, base):
        for child in self.children:
            if child.name.split("@", 1)[0] == base:
                return child
        return None

    def walk(self, path=""):
        here = "/" if path == "" and self.name == "" else path + "/" + self.name
        yield here, self
        for child in self.children:
            yield from child.walk("" if here == "/" else here)


class Fdt:
    def __init__(self, data):
        self.data = data
        header = struct.unpack_from(">10I", data, 0)
        if header[0] != FDT_MAGIC:
            raise ValueError("not an FDT blob")
        (
            _magic,
            self.totalsize,
            self.off_dt_struct,
            self.off_dt_strings,
            self.off_mem_rsvmap,
            self.version,
            self.last_comp_version,
            self.boot_cpuid_phys,
            self.size_dt_strings,
            self.size_dt_struct,
        ) = header
        self.reserve_entries = self._parse_reserve_entries()
        self.root = self._parse_tree()

    def _parse_reserve_entries(self):
        entries = []
        offset = self.off_mem_rsvmap
        while True:
            address, size = struct.unpack_from(">QQ", self.data, offset)
            offset += 16
            entries.append((address, size))
            if address == 0 and size == 0:
                return entries

    def _parse_tree(self):
        strings = self.data[self.off_dt_strings:self.off_dt_strings + self.size_dt_strings]
        offset = self.off_dt_struct
        stack = []
        root = None
        end = self.off_dt_struct + self.size_dt_struct
        while offset < end:
            token = struct.unpack_from(">I", self.data, offset)[0]
            offset += 4
            if token == FDT_BEGIN_NODE:
                name_end = self.data.index(b"\0", offset)
                name = self.data[offset:name_end].decode("ascii")
                offset = align4(name_end + 1)
                node = Node(name)
                if stack:
                    stack[-1].children.append(node)
                else:
                    root = node
                stack.append(node)
            elif token == FDT_END_NODE:
                stack.pop()
            elif token == FDT_PROP:
                length, nameoff = struct.unpack_from(">II", self.data, offset)
                offset += 8
                value = self.data[offset:offset + length]
                offset = align4(offset + length)
                stack[-1].props.append((cstring(strings, nameoff), value))
            elif token == FDT_NOP:
                continue
            elif token == FDT_END:
                break
            else:
                raise ValueError("unknown FDT token %d at 0x%x" % (token, offset - 4))
        if root is None:
            raise ValueError("FDT has no root node")
        return root

    def to_bytes(self):
        names = {}
        string_table = bytearray()

        def name_offset(name):
            if name not in names:
                names[name] = len(string_table)
                string_table.extend(name.encode("ascii") + b"\0")
            return names[name]

        struct_block = bytearray()

        def emit_node(node):
            struct_block.extend(struct.pack(">I", FDT_BEGIN_NODE))
            struct_block.extend(node.name.encode("ascii") + b"\0")
            struct_block.extend(b"\0" * (align4(len(struct_block)) - len(struct_block)))
            for name, value in node.props:
                struct_block.extend(struct.pack(">III", FDT_PROP, len(value), name_offset(name)))
                struct_block.extend(value)
                struct_block.extend(b"\0" * (align4(len(struct_block)) - len(struct_block)))
            for child in node.children:
                emit_node(child)
            struct_block.extend(struct.pack(">I", FDT_END_NODE))

        emit_node(self.root)
        struct_block.extend(struct.pack(">I", FDT_END))
        struct_block.extend(b"\0" * (align4(len(struct_block)) - len(struct_block)))

        reserve = bytearray()
        for address, size in self.reserve_entries:
            reserve.extend(struct.pack(">QQ", address, size))
        if not self.reserve_entries or self.reserve_entries[-1] != (0, 0):
            reserve.extend(struct.pack(">QQ", 0, 0))

        off_mem_rsvmap = 40
        off_dt_struct = align4(off_mem_rsvmap + len(reserve))
        off_dt_strings = align4(off_dt_struct + len(struct_block))
        totalsize = off_dt_strings + len(string_table)
        header = struct.pack(
            ">10I",
            FDT_MAGIC,
            totalsize,
            off_dt_struct,
            off_dt_strings,
            off_mem_rsvmap,
            max(self.version, 17),
            self.last_comp_version,
            self.boot_cpuid_phys,
            len(string_table),
            len(struct_block),
        )
        blob = bytearray(header)
        blob.extend(reserve)
        blob.extend(b"\0" * (off_dt_struct - len(blob)))
        blob.extend(struct_block)
        blob.extend(b"\0" * (off_dt_strings - len(blob)))
        blob.extend(string_table)
        return bytes(blob)


def prop_string(value):
    return value.split(b"\0", 1)[0].decode("ascii")


def cells(*values):
    return b"".join(struct.pack(">I", value) for value in values)


def ensure_reserved_memory(dtb):
    fdt = Fdt(dtb)
    root = fdt.root
    reserved = root.child_base("reserved-memory")
    if reserved is None:
        reserved = Node("reserved-memory")
        root.children.insert(0, reserved)
    reserved.set_prop("#address-cells", cells(2))
    reserved.set_prop("#size-cells", cells(2))
    reserved.set_prop("ranges", b"")
    reserved.remove_children_named("buffer@70000000")

    node = Node("buffer@70000000")
    node.set_prop("no-map", b"")
    node.set_prop("reg", cells(0x0, 0x70000000, 0x0, 0x00100000))
    reserved.children.append(node)
    return fdt.to_bytes()


def hash_data(algo, data):
    algo = algo.split(",", 1)[0]
    if algo in ("sha1", "sha256", "md5"):
        return hashlib.new(algo, data).digest()
    if algo == "crc32":
        return struct.pack(">I", binascii.crc32(data) & 0xFFFFFFFF)
    raise ValueError("unsupported FIT hash algo %s" % algo)


def update_fit(input_path, output_path):
    fit = Fdt(open(input_path, "rb").read())
    modified = []
    for path, node in fit.root.walk():
        type_value = node.prop("type")
        data = node.prop("data")
        if not type_value or not data:
            continue
        if prop_string(type_value) != "flat_dt" or data[:4] != struct.pack(">I", FDT_MAGIC):
            continue
        new_dtb = ensure_reserved_memory(data)
        node.set_prop("data", new_dtb)
        node.set_prop("data-size", cells(len(new_dtb)))
        for child in node.children:
            algo_value = child.prop("algo")
            if algo_value is None or child.prop("value") is None:
                continue
            algo = prop_string(algo_value)
            child.set_prop("value", hash_data(algo, new_dtb))
        modified.append((path, len(data), len(new_dtb)))
    if not modified:
        raise SystemExit("no flat_dt image found in FIT")
    with open(output_path, "wb") as out_file:
        out_file.write(fit.to_bytes())
    for path, old_len, new_len in modified:
        print("%s: DTB %d -> %d bytes" % (path, old_len, new_len))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("input")
    parser.add_argument("output")
    args = parser.parse_args()
    update_fit(args.input, args.output)


if __name__ == "__main__":
    main()
