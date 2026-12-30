import sys
import numpy as np
from PIL import Image

# --- Standart JPEG Tablolari (T.81 Annex K, tables.py ile birebir) ---
ZIGZAG = np.array([
    0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5,
    12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
])

QT_LUMA_ZZ = [
    16, 11, 12, 14, 12, 10, 16, 14, 13, 14, 18, 17, 16, 19, 24, 40,
    26, 24, 22, 22, 24, 49, 35, 37, 29, 40, 58, 51, 61, 60, 57, 51,
    56, 55, 64, 72, 92, 78, 64, 68, 87, 69, 55, 56, 80, 109, 81, 87,
    95, 98, 103, 104, 103, 62, 77, 113, 121, 112, 100, 120, 92, 101, 103, 99,
]

QT_CHROMA_ZZ = [
    17, 18, 18, 24, 21, 24, 47, 26, 26, 47, 99, 66, 56, 66, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
]

DC_LUMA_BITS   = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0]
DC_LUMA_VALS   = list(range(12))
DC_CHROMA_BITS = [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0]
DC_CHROMA_VALS = list(range(12))
AC_LUMA_BITS   = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125]
AC_LUMA_VALS   = [
    1, 2, 3, 0, 4, 17, 5, 18, 33, 49, 65, 6, 19, 81, 97, 7,
    34, 113, 20, 50, 129, 145, 161, 8, 35, 66, 177, 193, 21, 82, 209, 240,
    36, 51, 98, 114, 130, 9, 10, 22, 23, 24, 25, 26, 37, 38, 39, 40,
    41, 42, 52, 53, 54, 55, 56, 57, 58, 67, 68, 69, 70, 71, 72, 73,
    74, 83, 84, 85, 86, 87, 88, 89, 90, 99, 100, 101, 102, 103, 104, 105,
    106, 115, 116, 117, 118, 119, 120, 121, 122, 131, 132, 133, 134, 135, 136, 137,
    138, 146, 147, 148, 149, 150, 151, 152, 153, 154, 162, 163, 164, 165, 166, 167,
    168, 169, 170, 178, 179, 180, 181, 182, 183, 184, 185, 186, 194, 195, 196, 197,
    198, 199, 200, 201, 202, 210, 211, 212, 213, 214, 215, 216, 217, 218, 225, 226,
    227, 228, 229, 230, 231, 232, 233, 234, 241, 242, 243, 244, 245, 246, 247, 248,
    249, 250,
]
AC_CHROMA_BITS = [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 119]
AC_CHROMA_VALS = [
    0, 1, 2, 3, 17, 4, 5, 33, 49, 6, 18, 65, 81, 7, 97, 113,
    19, 34, 50, 129, 8, 20, 66, 145, 161, 177, 193, 9, 35, 51, 82, 240,
    21, 98, 114, 209, 10, 22, 36, 52, 225, 37, 241, 23, 24, 25, 26, 38,
    39, 40, 41, 42, 53, 54, 55, 56, 57, 58, 67, 68, 69, 70, 71, 72,
    73, 74, 83, 84, 85, 86, 87, 88, 89, 90, 99, 100, 101, 102, 103, 104,
    105, 106, 115, 116, 117, 118, 119, 120, 121, 122, 130, 131, 132, 133, 134, 135,
    136, 137, 138, 146, 147, 148, 149, 150, 151, 152, 153, 154, 162, 163, 164, 165,
    166, 167, 168, 169, 170, 178, 179, 180, 181, 182, 183, 184, 185, 186, 194, 195,
    196, 197, 198, 199, 200, 201, 202, 210, 211, 212, 213, 214, 215, 216, 217, 218,
    226, 227, 228, 229, 230, 231, 232, 233, 234, 242, 243, 244, 245, 246, 247, 248,
    249, 250,
]

# --- DCT / Renk / Kuantalama (roi_codec ile birebir) ---
_k = np.arange(8)[:, None]; _n = np.arange(8)[None, :]
C = np.cos((2 * _n + 1) * _k * np.pi / 16.0) * np.sqrt(2.0 / 8.0)
C[0, :] = np.sqrt(1.0 / 8.0)
CQ = np.rint(C * (1 << 14)).astype(np.int64)


def dct2_fixed(blocks_int):
    x = blocks_int.astype(np.int64)
    t = (x @ CQ.T + 64) >> 7
    return (CQ @ t + (1 << 20)) >> 21


def idct2_float(coefs):
    return C.T @ coefs @ C


def rgb_to_ycbcr_fixed(rgb):
    x = rgb.astype(np.int64)
    r, g, b = x[..., 0], x[..., 1], x[..., 2]
    y  = (19595 * r + 38470 * g + 7471 * b + 32768) >> 16
    cb = (-11059 * r - 21709 * g + 32768 * b + (128 << 16) + 32767) >> 16
    cr = (32768 * r - 27439 * g - 5329 * b + (128 << 16) + 32767) >> 16
    return np.stack([y, cb, cr], axis=-1)


def ycbcr_to_rgb(ycc):
    y, cb, cr = ycc[..., 0], ycc[..., 1] - 128.0, ycc[..., 2] - 128.0
    r = y + 1.402 * cr
    g = y - 0.344136 * cb - 0.714136 * cr
    b = y + 1.772 * cb
    return np.clip(np.rint(np.stack([r, g, b], axis=-1)), 0, 255).astype(np.uint8)


def make_tables(quality):
    q = int(np.clip(quality, 1, 100))
    s = 5000 // q if q < 50 else 200 - 2 * q
    out = []
    for zz in (QT_LUMA_ZZ, QT_CHROMA_ZZ):
        base = np.zeros(64, dtype=np.int64)
        base[ZIGZAG] = zz
        out.append(np.clip((base * s + 50) // 100, 1, 255).astype(np.int64))
    return out[0], out[1]


def build_huff_enc(bits, vals):
    codes, code, k = {}, 0, 0
    for length in range(1, 17):
        for _ in range(bits[length - 1]):
            codes[vals[k]] = (code, length)
            code += 1; k += 1
        code <<= 1
    return codes


STD_ENC = {
    ("dc", 0): build_huff_enc(DC_LUMA_BITS, DC_LUMA_VALS),
    ("ac", 0): build_huff_enc(AC_LUMA_BITS, AC_LUMA_VALS),
    ("dc", 1): build_huff_enc(DC_CHROMA_BITS, DC_CHROMA_VALS),
    ("ac", 1): build_huff_enc(AC_CHROMA_BITS, AC_CHROMA_VALS),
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
            if byte == 0xFF: self.out.append(0x00)
        self.acc &= (1 << self.n) - 1
    def flush(self):
        if self.n:
            self.put((1 << (8 - self.n)) - 1, 8 - self.n)
        return bytes(self.out)


def encode_roi_jpeg_scan(img, mask, q_roi=92, q_bg=20):
    H, W = img.shape[:2]
    ph, pw = (-H) % 8, (-W) % 8
    pad = np.pad(img, ((0, ph), (0, pw), (0, 0)), mode="edge") if (ph or pw) else img
    Hp, Wp = pad.shape[:2]
    hb, wb = Hp // 8, Wp // 8
    tab_bg = make_tables(q_bg)
    tab_roi = make_tables(q_roi)
    ycc = rgb_to_ycbcr_fixed(pad)
    flat_mask = mask.ravel()

    comp_q, ref_planes = [], []
    for c in range(3):
        ints = ycc[..., c] - 128
        blk = ints.reshape(hb, 8, wb, 8).swapaxes(1, 2).reshape(-1, 8, 8)
        co = dct2_fixed(blk).reshape(-1, 64)
        t = 0 if c == 0 else 1
        qtab = np.where(flat_mask[:, None], tab_roi[t][None, :], tab_bg[t][None, :])
        a = np.abs(co)
        q = (np.sign(co) * ((2 * a + qtab) // (2 * qtab))).astype(np.int64)
        comp_q.append(q[:, ZIGZAG])

        # Yazilim altın model cozumlemesi (codec.decode ile birebir)
        deq = (q * qtab).reshape(-1, 8, 8).astype(np.float64)
        px = idct2_float(deq) + 128.0
        pl = px.reshape(hb, wb, 8, 8).swapaxes(1, 2).reshape(Hp, Wp)[:H, :W]
        ref_planes.append(pl)

    bw = BitWriter()
    pred = [0, 0, 0]
    lists = [q.tolist() for q in comp_q]
    for i in range(hb * wb):
        for c in range(3):
            blk = lists[c][i]
            tid = 0 if c == 0 else 1
            dct_t, act_t = STD_ENC[("dc", tid)], STD_ENC[("ac", tid)]
            diff = blk[0] - pred[c]; pred[c] = blk[0]
            s = abs(int(diff)).bit_length()
            code, ln = dct_t[s]; bw.put(code, ln)
            if s: bw.put(diff if diff >= 0 else diff + (1 << s) - 1, s)
            run = 0
            for k in range(1, 64):
                v = blk[k]
                if v == 0:
                    run += 1; continue
                while run > 15:
                    code, ln = act_t[0xF0]; bw.put(code, ln); run -= 16
                s = abs(int(v)).bit_length()
                code, ln = act_t[(run << 4) | s]; bw.put(code, ln)
                bw.put(v if v >= 0 else v + (1 << s) - 1, s)
                run = 0
            if run:
                code, ln = act_t[0x00]; bw.put(code, ln)

    qt_256 = np.concatenate([tab_bg[0], tab_bg[1], tab_roi[0], tab_roi[1]])
    ref_rgb = ycbcr_to_rgb(np.stack(ref_planes, axis=-1))
    return bw.flush(), qt_256, ref_rgb


# --- JPEG-LS + ROI (jpegls.py ile birebir) ---
J = [0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15]
RESET = 64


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
            self.out.append(byte); self.ff = (byte == 0xFF)
            self.acc &= (1 << self.n) - 1
    def flush(self):
        if self.n:
            avail = 7 if self.ff else 8
            byte = (self.acc << (avail - self.n)) & ((1 << avail) - 1)
            self.out.append(byte); self.ff = (byte == 0xFF); self.n = 0; self.acc = 0
        if self.ff: self.out.append(0x00)
        return bytes(self.out)


class LSState:
    def __init__(self, near, maxval=255):
        self.maxval, self.near = maxval, near
        self.step = 2 * near + 1
        self.range = (maxval + 2 * near) // self.step + 1
        self.qbpp = (self.range - 1).bit_length()
        self.limit = 32
        clamp = lambda i, j, m: j if (i > m or i < j) else i
        self.t1 = clamp(3 + 3 * near, near + 1, maxval)
        self.t2 = clamp(7 + 5 * near, self.t1, maxval)
        self.t3 = clamp(21 + 7 * near, self.t2, maxval)
        a0 = max(2, (self.range + 32) // 64)
        self.A = [a0] * 365; self.B = [0] * 365; self.C = [0] * 365; self.N = [1] * 365
        self.A2 = [a0, a0]; self.N2 = [1, 1]; self.Nn = [0, 0]
        self.ri = 0
        self.off = maxval
        self.qlut = [self._q(d) for d in range(-maxval, maxval + 1)]
    def _q(self, d):
        n, t1, t2, t3 = self.near, self.t1, self.t2, self.t3
        if d <= -t3: return -4
        if d <= -t2: return -3
        if d <= -t1: return -2
        if d < -n:   return -1
        if d <= n:   return 0
        if d < t1:   return 1
        if d < t2:   return 2
        if d < t3:   return 3
        return 4


def _golomb_put(bw, M, k, limit, qbpp):
    q = M >> k
    if q < limit - qbpp - 1:
        bw.put(1, q + 1); bw.put(M & ((1 << k) - 1), k)
    else:
        bw.put(1, limit - qbpp); bw.put((M - 1) & ((1 << qbpp) - 1), qbpp)


def _k_of(N, A):
    k = 0
    while (N << k) < A: k += 1
    return k


def encode_ls_plane(plane, mask, near_roi, near_bg):
    H, W = plane.shape
    nrows, erows = [], []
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
        nrows.append(nr); erows.append(se)

    states = {n: LSState(n) for n in {near_roi, near_bg}}
    bw = LSBitWriter()
    rec = np.zeros((H, W), dtype=np.uint8)
    prev = [0] * (W + 2)
    src = plane.astype(np.int64).tolist()

    for y in range(H):
        cur = [0] * (W + 2); cur[0] = prev[1]
        row, nr, se = src[y], nrows[y], erows[y]
        x = 0
        while x < W:
            i = x + 1
            a, b, c, d = cur[i - 1], prev[i], prev[i - 1], prev[i + 1]
            st = states[nr[x]]; n = st.near; step = st.step
            if abs(d - b) <= n and abs(b - c) <= n and abs(c - a) <= n:
                end = se[x]; cnt = 0
                while x + cnt <= end and abs(row[x + cnt] - a) <= n:
                    cur[i + cnt] = a; cnt += 1
                eol = x + cnt > end
                xi = x + cnt
                while cnt >= (1 << J[st.ri]):
                    bw.put(1, 1); cnt -= 1 << J[st.ri]
                    if st.ri < 31: st.ri += 1
                if eol:
                    if cnt > 0: bw.put(1, 1)
                    x = end + 1; continue
                bw.put(0, 1); bw.put(cnt, J[st.ri])
                ii = xi + 1
                aa, bb, ix = cur[ii - 1], prev[ii], row[xi]
                rit = 1 if abs(aa - bb) <= n else 0
                px = aa if rit else bb
                sgn = -1 if (rit == 0 and aa > bb) else 1
                err = ix - px
                if sgn < 0: err = -err
                if n: err = (err + n) // step if err > 0 else -((n - err) // step)
                rx = max(0, min(255, px + sgn * err * step))
                if err < 0: err += st.range
                if err >= (st.range + 1) // 2: err -= st.range
                N, Nn = st.N2[rit], st.Nn[rit]
                k = _k_of(N, st.A2[rit] + ((N >> 1) if rit else 0))
                if k == 0 and err > 0 and 2 * Nn < N: mp = 1
                elif err < 0 and 2 * Nn >= N: mp = 1
                elif err < 0 and k != 0: mp = 1
                else: mp = 0
                EM = 2 * abs(err) - rit - mp
                _golomb_put(bw, EM, k, st.limit - J[st.ri] - 1, st.qbpp)
                if err < 0: st.Nn[rit] += 1
                st.A2[rit] += (EM + 1 - rit) >> 1
                if st.N2[rit] == RESET:
                    st.A2[rit] >>= 1; st.N2[rit] >>= 1; st.Nn[rit] >>= 1
                st.N2[rit] += 1
                cur[ii] = rx
                if st.ri > 0: st.ri -= 1
                x = xi + 1
            else:
                q1, q2, q3 = st.qlut[d - b + st.off], st.qlut[b - c + st.off], st.qlut[c - a + st.off]
                if q1 < 0 or (q1 == 0 and (q2 < 0 or (q2 == 0 and q3 < 0))):
                    sgn, q = -1, -q1 * 81 - q2 * 9 - q3
                else:
                    sgn, q = 1, q1 * 81 + q2 * 9 + q3
                if c >= max(a, b): px = min(a, b)
                elif c <= min(a, b): px = max(a, b)
                else: px = a + b - c
                px = max(0, min(255, px + sgn * st.C[q]))
                err = row[x] - px
                if sgn < 0: err = -err
                if n: err = (err + n) // step if err > 0 else -((n - err) // step)
                rx = max(0, min(255, px + sgn * err * step))
                if err < 0: err += st.range
                if err >= (st.range + 1) // 2: err -= st.range
                k = _k_of(st.N[q], st.A[q])
                if n == 0 and k == 0 and 2 * st.B[q] <= -st.N[q]:
                    M = 2 * err + 1 if err >= 0 else -2 * (err + 1)
                else:
                    M = 2 * err if err >= 0 else -2 * err - 1
                _golomb_put(bw, M, k, st.limit, st.qbpp)
                st.B[q] += err * step; st.A[q] += abs(err)
                if st.N[q] == RESET:
                    st.A[q] >>= 1; st.B[q] >>= 1; st.N[q] >>= 1
                st.N[q] += 1
                if st.B[q] <= -st.N[q]:
                    if st.C[q] > -128: st.C[q] -= 1
                    st.B[q] += st.N[q]
                    if st.B[q] <= -st.N[q]: st.B[q] = -st.N[q] + 1
                elif st.B[q] > 0:
                    if st.C[q] < 127: st.C[q] += 1
                    st.B[q] -= st.N[q]
                    if st.B[q] > 0: st.B[q] = 0
                cur[i] = rx; x += 1
        cur[W + 1] = cur[W]
        rec[y] = cur[1:W + 1]; prev = cur
    return bw.flush(), rec


def main():
    in_path = sys.argv[1] if len(sys.argv) >= 2 else "benbuyum.jpg"
    max_dim = int(sys.argv[2]) if len(sys.argv) >= 3 else 256

    im = Image.open(in_path).convert("RGB")
    if max_dim > 0 and max(im.size) > max_dim:
        im.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)
    img = np.asarray(im, dtype=np.uint8)
    H, W = img.shape[:2]
    hb, wb = (H + 7) // 8, (W + 7) // 8
    im.save("orig_256.png")

    # RTL ic dedektoruyle ayni blok varyansi uzerinden %30 ROI maskesi sec
    y_plane = rgb_to_ycbcr_fixed(img)[..., 0] - 128
    y_pad = np.pad(y_plane, ((0, hb * 8 - H), (0, wb * 8 - W)), mode="edge")
    yb = y_pad.reshape(hb, 8, wb, 8)
    scores = 64 * (yb * yb).sum(axis=(1, 3)) - (yb.sum(axis=(1, 3)) ** 2)
    thr = np.quantile(scores, 0.70)
    mask = scores >= thr

    # Maskeyi gorsellestir (VS Code'da ROI bloklarini gormek icin)
    vis = img.copy()
    pm = np.kron(mask.astype(np.uint8), np.ones((8, 8), dtype=np.uint8))[:H, :W].astype(bool)
    vis[~pm] = (vis[~pm] * 0.35).astype(np.uint8)
    Image.fromarray(vis).save("roi_mask_vis.png")

    # 1) ROI-JPEG (q_roi=92, q_bg=20)
    jpeg_scan, qt_256, ref_jpeg = encode_roi_jpeg_scan(img, mask, q_roi=92, q_bg=20)
    Image.fromarray(ref_jpeg).save("ref_roi_jpeg.png")

    # 2) JPEG-LS Kayipsiz (G kanali, near=0)
    ls0_scan, ls0_rec = encode_ls_plane(img[..., 1], None, 0, 0)
    assert np.array_equal(ls0_rec, img[..., 1]), "Kayipsiz JPEG-LS referans hatasi!"

    # 3) ROI-JPEG-LS Near-Lossless (R kanali, near_roi=0, near_bg=4)
    lsr_scan, lsr_rec = encode_ls_plane(img[..., 0], mask, 0, 4)
    Image.fromarray(lsr_rec, mode="L").save("ref_roi_ls.png")

    # Hex dosyalarini yaz
    with open("roi_meta.hex", "w") as f:
        for v in [W, H, mask.size, len(jpeg_scan), len(ls0_scan), len(lsr_scan), 0, 4]:
            f.write(f"{v:08x}\n")
    with open("roi_qt.hex", "w") as f:
        f.writelines(f"{int(v):02x}\n" for v in qt_256)
    with open("roi_mask.hex", "w") as f:
        f.writelines(f"{int(v)}\n" for v in mask.ravel())
    with open("roi_jpeg_scan.hex", "w") as f:
        f.writelines(f"{b:02x}\n" for b in jpeg_scan)
    with open("ls0_scan.hex", "w") as f:
        f.writelines(f"{b:02x}\n" for b in ls0_scan)
    with open("ls0_ref.hex", "w") as f:
        f.writelines(f"{int(v):02x}\n" for v in ls0_rec.ravel())
    with open("lsr_scan.hex", "w") as f:
        f.writelines(f"{b:02x}\n" for b in lsr_scan)
    with open("lsr_ref.hex", "w") as f:
        f.writelines(f"{int(v):02x}\n" for v in lsr_rec.ravel())

    print(f"[OK] Hazirlandi: {W}x{H} ({wb}x{hb} blok, ROI={mask.sum()}/{mask.size} blok)")
    print(f"     ROI-JPEG scan    : {len(jpeg_scan)} bayt (q_roi=92, q_bg=20)")
    print(f"     JPEG-LS kayipsiz : {len(ls0_scan)} bayt (near=0)")
    print(f"     ROI-JPEG-LS scan : {len(lsr_scan)} bayt (near_roi=0, near_bg=4)")


if __name__ == "__main__":
    main()