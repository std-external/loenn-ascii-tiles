"""Minimal Celeste .bin (map binary) reader/writer in pure Python.

Format mirrors Lönn's mapcoder.lua:
  header  : length-prefixed string "CELESTE MAP"
  package : length-prefixed string
  lookup  : uint16 count + count length-prefixed strings
  element : uint16 name_idx, uint8 attr_count,
            attr_count * (uint16 key_idx, uint8 type, value),
            uint16 child_count, child_count * element

type: 0=bool(1B) 1=byte(1B) 2=int16 3=int32 4=float32
      5=stringLookup(uint16, 0-based) 6=string(varint len + bytes)
      7=RLE(int16 byte_count, then (count,byte) pairs)
"""
import struct


class Value:
    __slots__ = ("type", "value")

    def __init__(self, type_, value):
        self.type = type_
        self.value = value

    def __repr__(self):
        return f"Value({self.type},{self.value!r})"


class Element:
    __slots__ = ("name", "attrs", "children")

    def __init__(self, name, attrs=None, children=None):
        self.name = name
        self.attrs = attrs if attrs is not None else {}
        self.children = children if children is not None else []

    def get(self, key, default=None):
        v = self.attrs.get(key)
        return default if v is None else v.value

    def __repr__(self):
        return f"<{self.name} attrs={len(self.attrs)} children={len(self.children)}>"


class Reader:
    def __init__(self, data):
        self.d = data
        self.p = 0

    def u8(self):
        v = self.d[self.p]
        self.p += 1
        return v

    def i8(self):
        v = struct.unpack_from("b", self.d, self.p)[0]
        self.p += 1
        return v

    def u16(self):
        v = struct.unpack_from("<H", self.d, self.p)[0]
        self.p += 2
        return v

    def i16(self):
        v = struct.unpack_from("<h", self.d, self.p)[0]
        self.p += 2
        return v

    def i32(self):
        v = struct.unpack_from("<i", self.d, self.p)[0]
        self.p += 4
        return v

    def f32(self):
        v = struct.unpack_from("<f", self.d, self.p)[0]
        self.p += 4
        return v

    def varint(self):
        res = 0
        mult = 1
        while True:
            b = self.u8()
            res += (b & 0x7F) * mult
            if b < 128:
                return res
            mult *= 128

    def string(self):
        n = self.varint()
        s = self.d[self.p:self.p + n]
        self.p += n
        return s.decode("utf-8")

    def rle(self):
        n = self.u16()
        end = self.p + n
        out = []
        while self.p < end:
            cnt = self.u8()
            ch = self.u8()
            out.append(chr(ch) * cnt)
        return "".join(out)


class Writer:
    def __init__(self):
        self.b = bytearray()

    def u8(self, v):
        self.b += struct.pack("<B", v & 0xFF)

    def i16(self, v):
        self.b += struct.pack("<h", v)

    def u16(self, v):
        self.b += struct.pack("<H", v & 0xFFFF)

    def i32(self, v):
        self.b += struct.pack("<i", v)

    def f32(self, v):
        self.b += struct.pack("<f", v)

    def varint(self, n):
        while n > 127:
            self.u8((n & 0x7F) | 0x80)
            n >>= 7
        self.u8(n)

    def string(self, s):
        b = s.encode("utf-8")
        self.varint(len(b))
        self.b += b

    def rle(self, s):
        payload = encode_rle(s)
        self.u16(len(payload))
        self.b += payload


def encode_rle(s):
    b = s.encode("latin-1")
    out = bytearray()
    i = 0
    n = len(b)
    while i < n:
        ch = b[i]
        cnt = 1
        i += 1
        while i < n and b[i] == ch and cnt < 255:
            cnt += 1
            i += 1
        out.append(cnt)
        out.append(ch)
    return bytes(out)


INT_RANGES = {
    "byte": (0, 255),
    "int16": (-32768, 32767),
    "int32": (-2147483648, 2147483647),
}


def decode_map(data, header="CELESTE MAP"):
    r = Reader(data)
    h = r.string()
    if h != header:
        raise ValueError(f"not a Celeste map file (header={h!r})")
    package = r.string()
    n = r.u16()
    lookup = [r.string() for _ in range(n)]

    def dec_value(t):
        if t == 0:
            return Value("bool", r.u8() != 0)
        if t == 1:
            return Value("byte", r.u8())
        if t == 2:
            return Value("int16", r.i16())
        if t == 3:
            return Value("int32", r.i32())
        if t == 4:
            return Value("float32", r.f32())
        if t == 5:
            return Value("string", lookup[r.u16()])
        if t == 6:
            return Value("string", r.string())
        if t == 7:
            return Value("string", r.rle())
        raise ValueError(f"unknown attr type {t}")

    def dec_element():
        name = lookup[r.u16()]
        el = Element(name)
        for _ in range(r.u8()):
            key = lookup[r.u16()]
            t = r.u8()
            el.attrs[key] = dec_value(t)
        for _ in range(r.u16()):
            el.children.append(dec_element())
        return el

    root = dec_element()
    if r.p != len(data):
        raise ValueError(f"trailing bytes: read {r.p}/{len(data)}")
    return package, root


def _collect_names(el, seen):
    """只把 名字/键/短字符串 放进 lookup 表；长字符串（地形网格）单独编码。"""
    seen.add(el.name)
    for k, v in el.attrs.items():
        seen.add(k)
        if v.type == "string" and len(v.value) < 64:
            seen.add(v.value)
    for c in el.children:
        _collect_names(c, seen)


def _rle_encode(s):
    """Celeste RunLengthEncoding.Encode 的等价实现（每段最多 255 个）。"""
    b = s.encode("latin-1")
    out = bytearray()
    i = 0
    n = len(b)
    while i < n:
        ch = b[i]
        cnt = 1
        i += 1
        while i < n and b[i] == ch and cnt < 255:
            cnt += 1
            i += 1
        out.append(cnt)
        out.append(ch)
    return bytes(out)


def encode_map(package, root, header="CELESTE MAP"):
    strings = set()
    _collect_names(root, strings)
    lookup = sorted(strings)          # deterministic order
    idx = {s: i for i, s in enumerate(lookup)}
    w = Writer()
    w.string(header)
    w.string(package)
    w.u16(len(lookup))
    for s in lookup:
        w.string(s)

    def enc_string(s):
        if s in idx:
            w.u8(5)
            w.u16(idx[s])
            return
        try:
            ascii_bytes = len(s) == len(s.encode("latin-1"))
        except UnicodeEncodeError:
            ascii_bytes = False
        if ascii_bytes and s:
            payload = _rle_encode(s)
            if len(payload) < len(s) and len(payload) <= 32767:
                w.u8(7)
                w.i16(len(payload))
                w.b += payload
                return
        w.u8(6)
        w.string(s)

    def enc_value(v):
        t = v.type
        if t == "bool":
            w.u8(0)
            w.u8(1 if v.value else 0)
        elif t == "byte":
            w.u8(1)
            w.u8(v.value)
        elif t == "int16":
            w.u8(2)
            w.i16(v.value)
        elif t == "int32":
            w.u8(3)
            w.i32(v.value)
        elif t == "float32":
            w.u8(4)
            w.f32(v.value)
        elif t == "string":
            enc_string(v.value)
        else:
            raise ValueError(t)

    def enc_element(el):
        w.u16(idx[el.name])
        w.u8(len(el.attrs))
        for k, v in el.attrs.items():
            w.u16(idx[k])
            enc_value(v)
        w.u16(len(el.children))
        for c in el.children:
            enc_element(c)

    enc_element(root)
    return bytes(w.b)


def S(v):
    return Value("string", v)


def I(v):
    if isinstance(v, bool):
        return Value("bool", v)
    if -32768 <= v <= 32767:
        return Value("int16", v)
    return Value("int32", v)


def B(v):
    return Value("byte", v)
