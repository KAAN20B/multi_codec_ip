"""Quantization tablolari, kalite olcekleme ve (ROI'ye gore) blok bazli quantization."""
import numpy as np
from .tables import QT_LUMA_ZZ, QT_CHROMA_ZZ

ZIGZAG = np.array([
    0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5,
    12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63])
INV_ZIGZAG = np.argsort(ZIGZAG)

def _unzig(zz):
    t = np.zeros(64, dtype=np.int64); t[ZIGZAG] = zz
    return t

BASE_LUMA = _unzig(QT_LUMA_ZZ)       # satir-ana (raster) sirada
BASE_CHROMA = _unzig(QT_CHROMA_ZZ)

def scale_table(base, quality):
    """libjpeg ile ayni kalite -> olcek kurali (1..100)."""
    quality = int(np.clip(quality, 1, 100))
    s = 5000 // quality if quality < 50 else 200 - 2 * quality
    return np.clip((base * s + 50) // 100, 1, 255).astype(np.int64)

def make_tables(quality):
    """(luma, chroma) tablolari, raster sirada, 64'luk vektor."""
    return scale_table(BASE_LUMA, quality), scale_table(BASE_CHROMA, quality)

def quantize(coefs, qtab):
    """coefs (N,64) raster, qtab (N,64) veya (64,). Yari-yukari (sifirdan uzaga) yuvarlama:
    donanimda isaret+buyukluk uzerinde (|x|*recip + 0.5) seklinde kolay."""
    a = np.abs(coefs)
    q = (2 * a + qtab) // (2 * qtab)          # floor(a/q + 0.5), tamsayi
    return (np.sign(coefs) * q).astype(np.int64)

def dequantize(qcoefs, qtab):
    return qcoefs * qtab
