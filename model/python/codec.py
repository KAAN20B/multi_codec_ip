"""ROI destekli baseline JPEG encoder/decoder (4:4:4, 8 bit, Huffman, standart tablolar).

Dosya bicimi = standart JFIF iskeleti + bir ek APP15 ('ROIJ') segmenti:
  * ROI maskesi YOKSA dosya standart bir JPEG'dir (PIL/tarayici acar).
  * ROI maskesi VARSA APP15 icinde maske (8x8 blok basina 1 bit, RLE) ve iki kalite
    (q_roi, q_bg) tasinir. Standart bir decoder maskeyi bilmedigi icin ROI bloklarini
    yanlis olcekler; bu yuzden ROI dosyalarini bu modulun decode()'u acar.
    (Ayni durum, JPEG2000'in ROI'si veya MPEG'in DQUANT'inda da 'ek bilgi' ihtiyacidir.)
"""
import struct
import numpy as np

from .color import rgb_to_ycbcr, rgb_to_ycbcr_fixed, ycbcr_to_rgb
from .dct import dct2_fixed, dct2_float, idct2_float
from .quant import ZIGZAG, INV_ZIGZAG, make_tables, quantize, dequantize
from .huffman import (STD, BitWriter, BitReader, Table, decode_symbol, size_cat,
                      put_value, get_value)
from . import saliency as _sal

ROI_MAGIC = b"ROIJ"
ROI_VERSION = 1

# ----------------------------------------------------------------- yardimcilar
def _pad_to_8(a):
    h, w = a.shape[:2]
    ph, pw = (-h) % 8, (-w) % 8
    if ph or pw:
        a = np.pad(a, ((0, ph), (0, pw)) + ((0, 0),) * (a.ndim - 2), mode="edge")
    return a

def _to_blocks(plane):
    h, w = plane.shape
    return plane.reshape(h // 8, 8, w // 8, 8).swapaxes(1, 2).reshape(-1, 8, 8)

def _from_blocks(blocks, h, w):
    return blocks.reshape(h // 8, w // 8, 8, 8).swapaxes(1, 2).reshape(h, w)

def _varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F; n >>= 7
        if n: out.append(b | 0x80)
        else: out.append(b); return bytes(out)

def mask_to_rle(mask):
    flat = np.asarray(mask, dtype=bool).ravel()
    runs, cur, cnt = [], False, 0
    for v in flat:
        if bool(v) == cur: cnt += 1
        else: runs.append(cnt); cur = bool(v); cnt = 1
    runs.append(cnt)
    return b"".join(_varint(r) for r in runs)

def rle_to_mask(data, shape):
    flat, cur, i, n = [], False, 0, len(data)
    while i < n:
        v = shift = 0
        while True:
            b = data[i]; i += 1
            v |= (b & 0x7F) << shift; shift += 7
            if not b & 0x80: break
        flat.extend([cur] * v); cur = not cur
    return np.array(flat, dtype=bool).reshape(shape)

def _seg(marker, payload):
    return struct.pack(">BBH", 0xFF, marker, len(payload) + 2) + payload

# ------------------------------------------------------------------- encoder
def encode(img, quality=75, roi_mask=None, q_roi=90, q_bg=None, dct="fixed", color="float"):
    """img: (H,W,3) veya (H,W) uint8. roi_mask: (ceil(H/8), ceil(W/8)) bool veya None.
    ROI yoksa tek kalite `quality`. ROI varsa ROI bloklari q_roi, digerleri q_bg (varsayilan quality)."""
    img = np.asarray(img)
    gray = img.ndim == 2
    H, W = img.shape[:2]
    pad = _pad_to_8(img)
    Hp, Wp = pad.shape[:2]
    hb, wb = Hp // 8, Wp // 8

    use_roi = roi_mask is not None
    if use_roi:
        roi_mask = np.asarray(roi_mask, dtype=bool)
        assert roi_mask.shape == (hb, wb), f"maske {roi_mask.shape}, beklenen {(hb, wb)}"
        q_bg = quality if q_bg is None else q_bg
    else:
        q_bg = quality
    tab_bg = make_tables(q_bg)
    tab_roi = make_tables(q_roi) if use_roi else tab_bg

    if gray: planes = [pad.astype(np.float64)]
    else:
        ycc = rgb_to_ycbcr_fixed(pad) if color == "fixed" else rgb_to_ycbcr(pad)   # "fixed" = RTL ile ayni
        planes = list(np.moveaxis(ycc, -1, 0))
    nc = len(planes)
    flat_mask = roi_mask.ravel() if use_roi else np.zeros(hb * wb, bool)

    comp_q = []                                  # her bilesen icin (N,64) zigzag sirali quantize katsayi
    for c, pl in enumerate(planes):
        ints = np.rint(pl).astype(np.int64) - 128
        blk = _to_blocks(ints)
        co = dct2_fixed(blk) if dct == "fixed" else np.rint(dct2_float(blk.astype(float))).astype(np.int64)
        co = co.reshape(-1, 64)
        t = 0 if c == 0 else 1
        qtab = np.where(flat_mask[:, None], tab_roi[t][None, :], tab_bg[t][None, :])
        comp_q.append(quantize(co, qtab)[:, ZIGZAG])

    bw = BitWriter()
    pred = [0] * nc
    lists = [q.tolist() for q in comp_q]
    for i in range(hb * wb):
        for c in range(nc):
            blk = lists[c][i]
            tid = 0 if c == 0 else 1
            dct_t, act_t = STD[("dc", tid)].enc, STD[("ac", tid)].enc
            diff = blk[0] - pred[c]; pred[c] = blk[0]
            s = size_cat(diff)
            code, ln = dct_t[s]; bw.put(code, ln); put_value(bw, diff, s)
            run = 0
            for k in range(1, 64):
                v = blk[k]
                if v == 0:
                    run += 1; continue
                while run > 15:
                    code, ln = act_t[0xF0]; bw.put(code, ln); run -= 16
                s = size_cat(v)
                code, ln = act_t[(run << 4) | s]; bw.put(code, ln); put_value(bw, v, s)
                run = 0
            if run:
                code, ln = act_t[0x00]; bw.put(code, ln)
    scan = bw.flush()

    # ---- dosya iskeleti
    out = bytearray(b"\xFF\xD8")
    out += _seg(0xE0, b"JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00")
    if use_roi:
        out += _seg(0xEF, ROI_MAGIC + bytes([ROI_VERSION, q_roi, q_bg]) + mask_to_rle(roi_mask))
    out += _seg(0xDB, b"\x00" + bytes(tab_bg[0][ZIGZAG].astype(np.uint8)))
    if not gray:
        out += _seg(0xDB, b"\x01" + bytes(tab_bg[1][ZIGZAG].astype(np.uint8)))
    comps = b"".join(bytes([c + 1, 0x11, 0 if c == 0 else 1]) for c in range(nc))
    out += _seg(0xC0, struct.pack(">BHHB", 8, H, W, nc) + comps)
    for (cls, tid), tb in [((0, 0), STD[("dc", 0)]), ((1, 0), STD[("ac", 0)]),
                           ((0, 1), STD[("dc", 1)]), ((1, 1), STD[("ac", 1)])]:
        if gray and tid == 1: continue
        out += _seg(0xC4, bytes([(cls << 4) | tid]) + bytes(tb.bits) + bytes(tb.vals))
    sos = bytes([nc]) + b"".join(bytes([c + 1, 0x00 if c == 0 else 0x11]) for c in range(nc)) + b"\x00\x3F\x00"
    out += _seg(0xDA, sos) + scan + b"\xFF\xD9"
    return bytes(out)

def encode_auto(img, q_roi=90, q_bg=30, fraction=0.25, method="sr", margin=1, **kw):
    """Saliency ile ROI bul + kodla. Doner: (bayt, blok_maskesi, saliency/skor)."""
    img = np.asarray(img)
    fn = _sal.roi_mask_spectral_residual if method == "sr" else _sal.roi_mask_block_energy
    # maske, goruntunun 8'e tamamlanmis boyutuna gore uretilir
    mask, score = fn(img, fraction=fraction, margin=margin)
    return encode(img, roi_mask=mask, q_roi=q_roi, q_bg=q_bg, **kw), mask, score

# ------------------------------------------------------------------- decoder
def decode(data, return_mask=False):
    assert data[:2] == b"\xFF\xD8", "JPEG degil"
    i = 2
    qt, huff = {}, {}
    comps, H, W = [], 0, 0
    roi = None
    scan_start = None
    while i < len(data):
        assert data[i] == 0xFF
        m = data[i + 1]
        if m == 0xD9: break
        L = struct.unpack(">H", data[i + 2:i + 4])[0]
        seg = data[i + 4:i + 2 + L]
        if m == 0xDB:
            p = 0
            while p < len(seg):
                pq, tq = seg[p] >> 4, seg[p] & 15; p += 1
                assert pq == 0, "16 bit quantization desteklenmiyor"
                z = np.array(list(seg[p:p + 64]), dtype=np.int64); p += 64
                t = np.zeros(64, dtype=np.int64); t[ZIGZAG] = z
                qt[tq] = t
        elif m == 0xC0:
            prec, H, W, nc = struct.unpack(">BHHB", seg[:6])
            comps = [(seg[6 + 3 * k], seg[7 + 3 * k], seg[8 + 3 * k]) for k in range(nc)]
            for _, hv, _ in comps: assert hv == 0x11, "sadece 4:4:4 desteklenir"
        elif m in (0xC1, 0xC2, 0xC3) or 0xC5 <= m <= 0xCF and m not in (0xC8, 0xCC):
            raise ValueError("sadece baseline (SOF0) desteklenir")
        elif m == 0xC4:
            p = 0
            while p < len(seg):
                tc, th = seg[p] >> 4, seg[p] & 15; p += 1
                bits = list(seg[p:p + 16]); p += 16
                n = sum(bits); vals = list(seg[p:p + n]); p += n
                huff[(tc, th)] = Table(bits, vals)
        elif m == 0xDD:
            raise ValueError("restart interval desteklenmiyor")
        elif m == 0xEF and seg[:4] == ROI_MAGIC:
            roi = (seg[5], seg[6], seg[7:])
        elif m == 0xDA:
            ns = seg[0]
            sel = {seg[1 + 2 * k]: seg[2 + 2 * k] for k in range(ns)}
            scan_start = i + 2 + L
            break
        i += 2 + L

    nc = len(comps)
    hb, wb = -(-H // 8), -(-W // 8)
    mask = None
    tabs = {t: qt[t] for t in qt}
    roi_tabs = tabs
    if roi is not None:
        q_roi, q_bg, rle = roi
        mask = rle_to_mask(rle, (hb, wb))
        lu, ch = make_tables(q_roi)
        roi_tabs = {0: lu, 1: ch}
    flat_mask = mask.ravel() if mask is not None else np.zeros(hb * wb, bool)

    br = BitReader(data[scan_start:])
    pred = [0] * nc
    out = [np.zeros((hb * wb, 64), dtype=np.int64) for _ in range(nc)]
    for i in range(hb * wb):
        for c in range(nc):
            dc_t = huff[(0, sel[comps[c][0]] >> 4)]
            ac_t = huff[(1, sel[comps[c][0]] & 15)]
            s = decode_symbol(br, dc_t)
            pred[c] += get_value(br, s)
            blk = out[c][i]; blk[0] = pred[c]
            k = 1
            while k < 64:
                rs = decode_symbol(br, ac_t)
                r, s = rs >> 4, rs & 15
                if s == 0:
                    if r == 15: k += 16; continue
                    break                                   # EOB
                k += r
                blk[k] = get_value(br, s); k += 1

    planes = []
    for c in range(nc):
        tq = comps[c][2]
        qb = np.where(flat_mask[:, None], roi_tabs[tq][None, :], tabs[tq][None, :])
        zz = out[c]
        raster = np.zeros_like(zz); raster[:, ZIGZAG] = zz
        co = dequantize(raster, qb).reshape(-1, 8, 8).astype(np.float64)
        px = idct2_float(co) + 128.0
        planes.append(_from_blocks(px, hb * 8, wb * 8)[:H, :W])
    if nc == 1:
        img = np.clip(np.rint(planes[0]), 0, 255).astype(np.uint8)
    else:
        img = ycbcr_to_rgb(np.stack(planes, axis=-1))
    return (img, mask) if return_mask else img
