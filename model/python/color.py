"""RGB <-> YCbCr (JFIF, tam aralik). Girdi/cikti uint8."""
import numpy as np

def rgb_to_ycbcr(rgb):
    x = rgb.astype(np.float64)
    r, g, b = x[..., 0], x[..., 1], x[..., 2]
    y = 0.299 * r + 0.587 * g + 0.114 * b
    cb = -0.168736 * r - 0.331264 * g + 0.5 * b + 128.0
    cr = 0.5 * r - 0.418688 * g - 0.081312 * b + 128.0
    return np.stack([y, cb, cr], axis=-1)

def ycbcr_to_rgb(ycc):
    y, cb, cr = ycc[..., 0], ycc[..., 1] - 128.0, ycc[..., 2] - 128.0
    r = y + 1.402 * cr
    g = y - 0.344136 * cb - 0.714136 * cr
    b = y + 1.772 * cb
    return np.clip(np.rint(np.stack([r, g, b], axis=-1)), 0, 255).astype(np.uint8)

# --- Sabit noktali (RTL ile birebir) surum: libjpeg katsayilari, 16 bit kesir ---
FIX_Y = (19595, 38470, 7471)             # 0.299, 0.587, 0.114
FIX_CB = (-11059, -21709, 32768)         # -0.168736, -0.331264, 0.5
FIX_CR = (32768, -27439, -5329)          # 0.5, -0.418688, -0.081312

def rgb_to_ycbcr_fixed(rgb):
    """uint8 RGB -> int64 YCbCr (0..255). Y: +32768 yuvarlama; Cb/Cr: +128<<16 ve +32767 (libjpeg)."""
    x = rgb.astype(np.int64)
    r, g, b = x[..., 0], x[..., 1], x[..., 2]
    y = (FIX_Y[0] * r + FIX_Y[1] * g + FIX_Y[2] * b + 32768) >> 16
    cb = (FIX_CB[0] * r + FIX_CB[1] * g + FIX_CB[2] * b + (128 << 16) + 32767) >> 16
    cr = (FIX_CR[0] * r + FIX_CR[1] * g + FIX_CR[2] * b + (128 << 16) + 32767) >> 16
    return np.stack([y, cb, cr], axis=-1)
