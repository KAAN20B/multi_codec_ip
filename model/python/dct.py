"""8x8 DCT. Iki surum:
  * float  : referans (ortonormal DCT-II)
  * fixed  : tamsayi, FPGA'ya birebir tasinabilir (katsayilar 14 bit, 2 gecis)
Bloklar (N, 8, 8) seklindedir, girdi seviye-kaydirilmis (x-128) degerlerdir."""
import numpy as np

def _dct_matrix():
    k = np.arange(8)[:, None]; n = np.arange(8)[None, :]
    c = np.cos((2 * n + 1) * k * np.pi / 16.0) * np.sqrt(2.0 / 8.0)
    c[0, :] = np.sqrt(1.0 / 8.0)
    return c

C = _dct_matrix()

# --- Sabit noktali parametreler (RTL ile ayni olmali) ---
COEF_BITS = 14          # C katsayilari 2^14 ile olceklenir
MID_SHIFT = 7           # ara sonuc 7 kesirli bit tutar
CQ = np.rint(C * (1 << COEF_BITS)).astype(np.int64)

def dct2_float(blocks):
    return C @ blocks @ C.T

def idct2_float(coefs):
    return C.T @ coefs @ C

def dct2_fixed(blocks_int):
    """Girdi: int blok (N,8,8) araligi [-128,127]. Cikti: int katsayi (yuvarlanmis)."""
    x = blocks_int.astype(np.int64)
    # 1. gecis (satirlar): t = x @ CQ.T  -> olcek 2^14, sonra 2^7'ye indir (yuvarlayarak)
    t = x @ CQ.T
    t = (t + (1 << (COEF_BITS - MID_SHIFT - 1))) >> (COEF_BITS - MID_SHIFT)
    # 2. gecis (sutunlar): olcek 2^(7+14)=2^21 -> yuvarlayarak tamsayiya indir
    f = CQ @ t
    sh = MID_SHIFT + COEF_BITS
    return (f + (1 << (sh - 1))) >> sh
