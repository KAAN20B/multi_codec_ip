"""JPEG-LS (ITU-T T.87, LOCO-I) encoder/decoder: kayipsiz ve near-lossless, 8 bit.

* ROI'siz dosya standart JPEG-LS'dir (CharLS ile capraz dogrulandi).
* ROI modu (uzanti): ROI bloklarinda NEAR=near_roi (genelde 0 = kayipsiz), digerlerinde near_bg.
  Her NEAR degeri icin ayri baglam/istatistik kumesi tutulur; tek bir tarama (scan) icinde
  piksel piksel degisir. Run modu bolge sinirinda satir sonu gibi biter. Maske APP15 'ROIL'
  segmentinde tasinir; bu dosyayi standart decoder acamaz, decode_ls() acar.
Renkli goruntuler bilesen basina ayri tarama (ILV=0) olarak kodlanir.
"""
import re, struct
import numpy as np

from .codec import mask_to_rle, rle_to_mask, _seg
from . import saliency as _sal

J = [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15]
RESET = 64
ROIL_MAGIC = b"ROIL"

# ------------------------------------------------------------------ bit G/C (0xFF sonrasi 7 bit)
class LSBitWriter:
    def __init__(self):
        self.out = bytearray(); self.acc = 0; self.n = 0; self.ff = False
    def put(self, value, length):
        if length == 0: return
        self.acc = (self.acc << length) | (value & ((1 << length) - 1)); self.n += length
        while True:
            avail = 7 if self.ff else 8
            if self.n < avail: break
            self.n -= avail
            byte = (self.acc >> self.n) & ((1 << avail) - 1)
            self.out.append(byte); self.ff = byte == 0xFF
            self.acc &= (1 << self.n) - 1
    def flush(self):
        if self.n:
            avail = 7 if self.ff else 8
            byte = (self.acc << (avail - self.n)) & ((1 << avail) - 1)
            self.out.append(byte); self.ff = byte == 0xFF; self.n = 0; self.acc = 0
        if self.ff: self.out.append(0x00)
        return bytes(self.out)

class LSBitReader:
    def __init__(self, data):
        self.d = data; self.pos = 0; self.acc = 0; self.n = 0; self.ff = False
    def _fill(self):
        if self.pos >= len(self.d): raise ValueError("veri bitti")
        b = self.d[self.pos]; self.pos += 1
        if self.ff: nb, v = 7, b & 0x7F
        else: nb, v = 8, b
        self.ff = b == 0xFF
        self.acc = (self.acc << nb) | v; self.n += nb
    def bit(self):
        if self.n == 0: self._fill()
        self.n -= 1
        v = (self.acc >> self.n) & 1
        self.acc &= (1 << self.n) - 1
        return v
    def get(self, length):
        if length == 0: return 0
        while self.n < length: self._fill()
        self.n -= length
        v = (self.acc >> self.n) & ((1 << length) - 1)
        self.acc &= (1 << self.n) - 1
        return v

# ------------------------------------------------------------------ durum (baglam) kumesi
def _clamp(i, j, maxval):
    return j if (i > maxval or i < j) else i

class State:
    def __init__(self, maxval, near):
        self.maxval, self.near = maxval, near
        self.range = (maxval + 2 * near) // (2 * near + 1) + 1
        self.qbpp = (self.range - 1).bit_length()
        bpp = max(2, maxval.bit_length())
        self.limit = 2 * (bpp + max(8, bpp))
        f = (min(maxval, 4095) + 128) // 256
        self.t1 = _clamp(f * 1 + 2 + 3 * near, near + 1, maxval)
        self.t2 = _clamp(f * 4 + 3 + 5 * near, self.t1, maxval)
        self.t3 = _clamp(f * 17 + 4 + 7 * near, self.t2, maxval)
        a0 = max(2, (self.range + 32) // 64)
        self.A = [a0] * 365; self.B = [0] * 365; self.C = [0] * 365; self.N = [1] * 365
        self.A2 = [a0, a0]; self.N2 = [1, 1]; self.Nn = [0, 0]
        self.ri = 0
        self.off = maxval
        self.qlut = [self._q(d) for d in range(-maxval, maxval + 1)]
        self.step = 2 * near + 1

    def _q(self, d):
        n, t1, t2, t3 = self.near, self.t1, self.t2, self.t3
        if d <= -t3: return -4
        if d <= -t2: return -3
        if d <= -t1: return -2
        if d < -n: return -1
        if d <= n: return 0
        if d < t1: return 1
        if d < t2: return 2
        if d < t3: return 3
        return 4

def _golomb_put(bw, M, k, limit, qbpp):
    q = M >> k
    if q < limit - qbpp - 1:
        bw.put(1, q + 1); bw.put(M & ((1 << k) - 1), k)
    else:
        bw.put(1, limit - qbpp); bw.put((M - 1) & ((1 << qbpp) - 1), qbpp)

def _golomb_get(br, k, limit, qbpp):
    q = 0
    while br.bit() == 0: q += 1
    if q < limit - qbpp - 1:
        return (q << k) + br.get(k)
    return br.get(qbpp) + 1

def _context(st, a, b, c, d):
    q1, q2, q3 = st.qlut[d - b + st.off], st.qlut[b - c + st.off], st.qlut[c - a + st.off]
    if q1 < 0 or (q1 == 0 and (q2 < 0 or (q2 == 0 and q3 < 0))):
        return -1, -q1 * 81 - q2 * 9 - q3
    return 1, q1 * 81 + q2 * 9 + q3

def _predict(st, a, b, c, sign, q):
    if c >= max(a, b): px = min(a, b)
    elif c <= min(a, b): px = max(a, b)
    else: px = a + b - c
    px += sign * st.C[q]
    return 0 if px < 0 else (st.maxval if px > st.maxval else px)

def _update(st, q, err):
    A, B, N = st.A, st.B, st.N
    B[q] += err * st.step; A[q] += abs(err)
    if N[q] == RESET:
        A[q] >>= 1; B[q] >>= 1; N[q] >>= 1
    N[q] += 1
    if B[q] <= -N[q]:
        if st.C[q] > -128: st.C[q] -= 1
        B[q] += N[q]
        if B[q] <= -N[q]: B[q] = -N[q] + 1
    elif B[q] > 0:
        if st.C[q] < 127: st.C[q] += 1
        B[q] -= N[q]
        if B[q] > 0: B[q] = 0

def _k_of(N, A):
    k = 0
    while (N << k) < A: k += 1
    return k

# ------------------------------------------------------------------ duzenli mod
def _enc_regular(st, bw, a, b, c, d, ix):
    near, step = st.near, st.step
    sign, q = _context(st, a, b, c, d)
    px = _predict(st, a, b, c, sign, q)
    err = ix - px
    if sign < 0: err = -err
    if near:
        err = (err + near) // step if err > 0 else -((near - err) // step)
    rx = px + sign * err * step
    rx = 0 if rx < 0 else (st.maxval if rx > st.maxval else rx)
    if err < 0: err += st.range
    if err >= (st.range + 1) // 2: err -= st.range
    k = _k_of(st.N[q], st.A[q])
    if near == 0 and k == 0 and 2 * st.B[q] <= -st.N[q]:
        M = 2 * err + 1 if err >= 0 else -2 * (err + 1)
    else:
        M = 2 * err if err >= 0 else -2 * err - 1
    _golomb_put(bw, M, k, st.limit, st.qbpp)
    _update(st, q, err)
    return rx

def _dec_regular(st, br, a, b, c, d):
    near, step = st.near, st.step
    sign, q = _context(st, a, b, c, d)
    px = _predict(st, a, b, c, sign, q)
    k = _k_of(st.N[q], st.A[q])
    M = _golomb_get(br, k, st.limit, st.qbpp)
    if near == 0 and k == 0 and 2 * st.B[q] <= -st.N[q]:
        err = (M - 1) // 2 if M & 1 else -(M // 2) - 1
    else:
        err = M // 2 if not M & 1 else -((M + 1) // 2)
    _update(st, q, err)
    rx = px + sign * err * step
    if rx < -near: rx += st.range * step
    elif rx > st.maxval + near: rx -= st.range * step
    return 0 if rx < 0 else (st.maxval if rx > st.maxval else rx)

# ------------------------------------------------------------------ run interruption
def _enc_ri(st, bw, a, b, ix):
    near, step = st.near, st.step
    rit = 1 if abs(a - b) <= near else 0
    px = a if rit else b
    err = ix - px
    sign = -1 if (rit == 0 and a > b) else 1
    if sign < 0: err = -err
    if near:
        err = (err + near) // step if err > 0 else -((near - err) // step)
    rx = px + sign * err * step
    rx = 0 if rx < 0 else (st.maxval if rx > st.maxval else rx)
    if err < 0: err += st.range
    if err >= (st.range + 1) // 2: err -= st.range
    N, Nn = st.N2[rit], st.Nn[rit]
    temp = st.A2[rit] + ((N >> 1) if rit else 0)
    k = _k_of(N, temp)
    if k == 0 and err > 0 and 2 * Nn < N: mp = 1
    elif err < 0 and 2 * Nn >= N: mp = 1
    elif err < 0 and k != 0: mp = 1
    else: mp = 0
    EM = 2 * abs(err) - rit - mp
    _golomb_put(bw, EM, k, st.limit - J[st.ri] - 1, st.qbpp)
    _update_ri(st, rit, err, EM)
    return rx

def _update_ri(st, rit, err, EM):
    if err < 0: st.Nn[rit] += 1
    st.A2[rit] += (EM + 1 - rit) >> 1
    if st.N2[rit] == RESET:
        st.A2[rit] >>= 1; st.N2[rit] >>= 1; st.Nn[rit] >>= 1
    st.N2[rit] += 1

def _dec_ri(st, br, a, b):
    near, step = st.near, st.step
    rit = 1 if abs(a - b) <= near else 0
    px = a if rit else b
    sign = -1 if (rit == 0 and a > b) else 1
    N, Nn = st.N2[rit], st.Nn[rit]
    temp = st.A2[rit] + ((N >> 1) if rit else 0)
    k = _k_of(N, temp)
    EM = _golomb_get(br, k, st.limit - J[st.ri] - 1, st.qbpp)
    mp = (EM + rit) & 1
    m = (EM + rit + mp) // 2
    neg_when_map0 = (k == 0 and 2 * Nn < N)
    if mp: err = m if neg_when_map0 else -m
    else:  err = -m if neg_when_map0 else m
    _update_ri(st, rit, err, EM)
    rx = px + sign * err * step
    if rx < -near: rx += st.range * step
    elif rx > st.maxval + near: rx -= st.range * step
    return 0 if rx < 0 else (st.maxval if rx > st.maxval else rx)

# ------------------------------------------------------------------ plan (bir bilesen)
def _near_layout(H, W, mask, near_roi, near_bg):
    """Her satir icin piksel NEAR listesi ve 'segment sonu' listesi."""
    rows, ends = [], []
    for y in range(H):
        if mask is None:
            nr = [near_bg] * W
        else:
            m = mask[y // 8]
            nr = [near_roi if m[x // 8] else near_bg for x in range(W)]
        se = [0] * W; last = W - 1
        for x in range(W - 1, -1, -1):
            if x < W - 1 and nr[x] != nr[x + 1]: last = x
            se[x] = last
        rows.append(nr); ends.append(se)
    return rows, ends

def _encode_plane(plane, mask, near_roi, near_bg, maxval=255):
    H, W = plane.shape
    nrows, erows = _near_layout(H, W, mask, near_roi, near_bg)
    states = {n: State(maxval, n) for n in {near_roi, near_bg}}
    bw = LSBitWriter(); rec = np.zeros((H, W), dtype=np.int64)
    prev = [0] * (W + 2); src = plane.tolist()
    for y in range(H):
        cur = [0] * (W + 2); cur[0] = prev[1]
        row, nr, se = src[y], nrows[y], erows[y]
        x = 0
        while x < W:
            i = x + 1
            a, b, c, d = cur[i - 1], prev[i], prev[i - 1], prev[i + 1]
            st = states[nr[x]]; n = st.near
            if abs(d - b) <= n and abs(b - c) <= n and abs(c - a) <= n:
                end = se[x]; cnt = 0
                while x + cnt <= end and abs(row[x + cnt] - a) <= n:
                    cur[i + cnt] = a; cnt += 1
                eol = x + cnt > end
                xi = x + cnt                              # run'i kesen pikselin 0-tabanli konumu
                while cnt >= (1 << J[st.ri]):
                    bw.put(1, 1); cnt -= 1 << J[st.ri]
                    if st.ri < 31: st.ri += 1
                if eol:
                    if cnt > 0: bw.put(1, 1)
                    x = end + 1; continue
                bw.put(0, 1); bw.put(cnt, J[st.ri])
                ii = xi + 1
                cur[ii] = _enc_ri(st, bw, cur[ii - 1], prev[ii], row[xi])
                if st.ri > 0: st.ri -= 1
                x = xi + 1
            else:
                cur[i] = _enc_regular(st, bw, a, b, c, d, row[x]); x += 1
        cur[W + 1] = cur[W]
        rec[y] = cur[1:W + 1]; prev = cur
    return bw.flush(), rec

def _decode_plane(data, H, W, mask, near_roi, near_bg, maxval=255):
    nrows, erows = _near_layout(H, W, mask, near_roi, near_bg)
    states = {n: State(maxval, n) for n in {near_roi, near_bg}}
    br = LSBitReader(data); out = np.zeros((H, W), dtype=np.int64)
    prev = [0] * (W + 2)
    for y in range(H):
        cur = [0] * (W + 2); cur[0] = prev[1]
        nr, se = nrows[y], erows[y]
        x = 0
        while x < W:
            i = x + 1
            a, b, c, d = cur[i - 1], prev[i], prev[i - 1], prev[i + 1]
            st = states[nr[x]]; n = st.near
            if abs(d - b) <= n and abs(b - c) <= n and abs(c - a) <= n:
                end = se[x]; remaining = end - x + 1; idx = 0; eol = False
                while True:
                    if br.bit() == 0: break
                    cnt = min(1 << J[st.ri], remaining - idx); idx += cnt
                    if cnt == (1 << J[st.ri]) and st.ri < 31: st.ri += 1
                    if idx == remaining: eol = True; break
                if not eol: idx += br.get(J[st.ri])
                for t in range(idx): cur[i + t] = a
                if eol: x = end + 1; continue
                xi = x + idx; ii = xi + 1
                cur[ii] = _dec_ri(st, br, cur[ii - 1], prev[ii])
                if st.ri > 0: st.ri -= 1
                x = xi + 1
            else:
                cur[i] = _dec_regular(st, br, a, b, c, d); x += 1
        cur[W + 1] = cur[W]
        out[y] = cur[1:W + 1]; prev = cur
    return out

# ------------------------------------------------------------------ dosya
def encode_ls(img, near=0, roi_mask=None, near_roi=0, near_bg=None):
    """near: tek NEAR (ROI yoksa). ROI varsa ROI bloklari near_roi, digerleri near_bg (vars. near)."""
    img = np.asarray(img); gray = img.ndim == 2
    H, W = img.shape[:2]; nc = 1 if gray else img.shape[2]
    use_roi = roi_mask is not None
    near_bg = near if near_bg is None else near_bg
    if not use_roi: near_roi = near_bg = near
    if use_roi:
        roi_mask = np.asarray(roi_mask, bool)
        assert roi_mask.shape == (-(-H // 8), -(-W // 8)), "maske boyutu uyusmuyor"
    out = bytearray(b"\xFF\xD8")
    if use_roi:
        out += _seg(0xEF, ROIL_MAGIC + bytes([1, near_roi, near_bg]) + mask_to_rle(roi_mask))
    comps = b"".join(bytes([c + 1, 0x11, 0]) for c in range(nc))
    out += _seg(0xF7, struct.pack(">BHHB", 8, H, W, nc) + comps)
    for c in range(nc):
        plane = img if gray else img[..., c]
        scan, _ = _encode_plane(plane.astype(np.int64), roi_mask if use_roi else None, near_roi, near_bg)
        out += _seg(0xDA, bytes([1, c + 1, 0, near_bg, 0, 0])) + scan
    out += b"\xFF\xD9"
    return bytes(out)

def decode_ls(data, return_mask=False):
    assert data[:2] == b"\xFF\xD8"
    i = 2; roi = None; H = W = nc = 0; planes = []; scans = []
    while i < len(data):
        assert data[i] == 0xFF
        m = data[i + 1]
        if m == 0xD9: break
        L = struct.unpack(">H", data[i + 2:i + 4])[0]; seg = data[i + 4:i + 2 + L]
        if m == 0xF7:
            P, H, W, nc = struct.unpack(">BHHB", seg[:6]); assert P == 8
        elif m == 0xEF and seg[:4] == ROIL_MAGIC:
            roi = (seg[5], seg[6], seg[7:])
        elif m == 0xF8:
            raise ValueError("LSE (ozel parametre) desteklenmiyor")
        elif m == 0xDA:
            ns = seg[0]; near = seg[1 + 2 * ns]; ilv = seg[2 + 2 * ns]
            if ilv != 0 or ns != 1: raise ValueError("sadece ILV=0 (bilesen basina tarama) desteklenir")
            start = i + 2 + L
            nxt = re.compile(rb"\xff[\x80-\xff]").search(data, start)
            end = nxt.start() if nxt else len(data)
            scans.append((near, data[start:end])); i = end; continue
        i += 2 + L
    mask = None; near_roi = near_bg = None
    if roi is not None:
        near_roi, near_bg, rle = roi
        mask = rle_to_mask(rle, (-(-H // 8), -(-W // 8)))
    for near, payload in scans:
        nr, nb = (near_roi, near_bg) if roi else (near, near)
        planes.append(_decode_plane(payload, H, W, mask, nr, nb))
    img = np.stack(planes, axis=-1).astype(np.uint8) if nc > 1 else planes[0].astype(np.uint8)
    return (img, mask) if return_mask else img

def encode_ls_auto(img, near_roi=0, near_bg=3, fraction=0.25, method="sr", margin=1):
    img = np.asarray(img)
    fn = _sal.roi_mask_spectral_residual if method == "sr" else _sal.roi_mask_block_energy
    mask, score = fn(img, fraction=fraction, margin=margin)
    return encode_ls(img, roi_mask=mask, near_roi=near_roi, near_bg=near_bg), mask, score
