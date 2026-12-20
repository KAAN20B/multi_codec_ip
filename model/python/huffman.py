"""Huffman kod tablolari (standart), bit yazici/okuyucu (0xFF byte stuffing dahil)."""
from . import tables as T

def build_codes(bits, vals):
    """JPEG Annex C: BITS/HUFFVAL -> {sembol: (kod, uzunluk)}"""
    codes, code, k = {}, 0, 0
    for length in range(1, 17):
        for _ in range(bits[length - 1]):
            codes[vals[k]] = (code, length)
            code += 1; k += 1
        code <<= 1
    return codes

class Table:
    def __init__(self, bits, vals):
        self.bits, self.vals = list(bits), list(vals)
        self.enc = build_codes(bits, vals)
        self.dec = {(l, c): s for s, (c, l) in self.enc.items()}

STD = {
    ("dc", 0): Table(T.DC_LUMA_BITS, T.DC_LUMA_VALS),
    ("ac", 0): Table(T.AC_LUMA_BITS, T.AC_LUMA_VALS),
    ("dc", 1): Table(T.DC_CHROMA_BITS, T.DC_CHROMA_VALS),
    ("ac", 1): Table(T.AC_CHROMA_BITS, T.AC_CHROMA_VALS),
}

class BitWriter:
    def __init__(self):
        self.out = bytearray(); self.acc = 0; self.n = 0
    def put(self, value, length):
        if length == 0: return
        self.acc = (self.acc << length) | (value & ((1 << length) - 1)); self.n += length
        while self.n >= 8:
            self.n -= 8
            byte = (self.acc >> self.n) & 0xFF
            self.out.append(byte)
            if byte == 0xFF: self.out.append(0x00)      # byte stuffing
        self.acc &= (1 << self.n) - 1
    def flush(self):
        if self.n:
            self.put((1 << (8 - self.n)) - 1, 8 - self.n)   # 1'lerle doldur
        return bytes(self.out)

class BitReader:
    def __init__(self, data):
        self.d = data; self.pos = 0; self.acc = 0; self.n = 0
    def _fill(self):
        b = self.d[self.pos]; self.pos += 1
        if b == 0xFF:
            nxt = self.d[self.pos]
            if nxt == 0x00: self.pos += 1
            else: raise ValueError("beklenmeyen marker (veri bitti mi?)")
        self.acc = (self.acc << 8) | b; self.n += 8
    def get(self, length):
        if length == 0: return 0
        while self.n < length: self._fill()
        self.n -= length
        v = (self.acc >> self.n) & ((1 << length) - 1)
        self.acc &= (1 << self.n) - 1
        return v
    def bit(self): return self.get(1)

def decode_symbol(br, table):
    code = 0
    for length in range(1, 17):
        code = (code << 1) | br.bit()
        s = table.dec.get((length, code))
        if s is not None: return s
    raise ValueError("gecersiz Huffman kodu")

def size_cat(v):
    return abs(int(v)).bit_length()

def put_value(bw, v, s):
    """v degerini s bit buyukluk kategorisiyle yaz (negatifler 1'in tumleyeni)."""
    if s == 0: return
    bw.put(v if v >= 0 else v + (1 << s) - 1, s)

def get_value(br, s):
    if s == 0: return 0
    v = br.get(s)
    return v if v >= (1 << (s - 1)) else v - (1 << s) + 1
