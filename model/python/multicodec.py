"""Tek giris noktasi: codec secimi + akisin turune gore otomatik cozme."""
import numpy as np
from . import codec as _jpeg, jpegls as _ls

CODECS = ("jpeg", "jpegls")

def compress(img, codec="jpeg", roi_mask=None, **kw):
    """jpeg  : quality, q_roi, q_bg      | jpegls: near, near_roi, near_bg"""
    if codec == "jpeg":   return _jpeg.encode(img, roi_mask=roi_mask, **kw)
    if codec == "jpegls": return _ls.encode_ls(img, roi_mask=roi_mask, **kw)
    raise ValueError(f"bilinmeyen codec: {codec} (secenekler: {CODECS})")

def detect(data):
    """SOF isaretcisine gore codec turu."""
    i = 2
    while i + 4 <= len(data) and data[i] == 0xFF:
        m = data[i + 1]
        if m == 0xC0: return "jpeg"
        if m == 0xF7: return "jpegls"
        if m == 0xDA: break
        i += 2 + int.from_bytes(data[i + 2:i + 4], "big")
    raise ValueError("taninmayan akis")

def decompress(data, return_mask=False):
    return (_jpeg.decode if detect(data) == "jpeg" else _ls.decode_ls)(data, return_mask=return_mask)
