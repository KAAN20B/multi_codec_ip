"""ROI tespiti.
  1) Spectral Residual saliency (Hou & Zhang, CVPR 2007)  <- ana yontem
  2) Blok enerjisi (varyans) tabanli ucuz yontem            <- karsilastirma

Hepsi 8x8 BLOK maskesi uretir (H/8, W/8) bool - kodlayici bu maskeyi kullanir."""
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

BLOCK = 8

def _gray(img):
    if img.ndim == 2: return img.astype(np.float64)
    return 0.299 * img[..., 0] + 0.587 * img[..., 1] + 0.114 * img[..., 2]

def spectral_residual(img, size=96, pad=16, avg=3, sigma=2.0):
    """Saliency haritasi, goruntuyle ayni boyutta, [0,1].
    Goruntu size x size'a kucultulur, kenarlara `pad` piksel AYNA dolgusu eklenir
    (FFT periyodik varsaydigi icin kenarda sahte tepki uretir), (size+2*pad)^2 FFT alinir.
    Varsayilan: 96+2*16 = 128 -> 128x128 FFT (ikinin kuvveti, donanima uygun)."""
    g = _gray(img)
    h, w = g.shape
    small = np.asarray(Image.fromarray(g.astype(np.float32), mode="F")
                       .resize((size, size), Image.BILINEAR), dtype=np.float64)
    small = np.pad(small, pad, mode="reflect")
    F = np.fft.fft2(small)
    log_amp = np.log(np.abs(F) + 1e-8)
    phase = np.angle(F)
    residual = log_amp - ndi.uniform_filter(log_amp, size=avg, mode="wrap")
    s = np.abs(np.fft.ifft2(np.exp(residual + 1j * phase))) ** 2
    s = ndi.gaussian_filter(s, sigma=sigma, mode="nearest")
    s = s[pad:pad + size, pad:pad + size]
    s = (s - s.min()) / (s.max() - s.min() + 1e-12)
    big = Image.fromarray(s.astype(np.float32), mode="F").resize((w, h), Image.BICUBIC)
    return np.clip(np.asarray(big, dtype=np.float64), 0, 1)

def block_mean(m, block=BLOCK):
    h, w = m.shape
    hb, wb = -(-h // block), -(-w // block)
    pad = np.pad(m, ((0, hb * block - h), (0, wb * block - w)), mode="edge")
    return pad.reshape(hb, block, wb, block).mean(axis=(1, 3))

def _build(score, f, margin, min_blocks):
    thr = np.quantile(score, 1.0 - f)
    mask = score >= thr
    mask = ndi.binary_closing(mask, structure=np.ones((3, 3)), border_value=0)
    mask = ndi.binary_fill_holes(mask)
    lab, n = ndi.label(mask)
    if n:
        sizes = ndi.sum(mask, lab, index=np.arange(1, n + 1))
        keep = np.isin(lab, 1 + np.flatnonzero(sizes >= min_blocks))
        if keep.any(): mask = keep           # hepsi silinirse oldugu gibi birak
    if margin > 0:
        mask = ndi.binary_dilation(mask, structure=np.ones((3, 3)), iterations=margin)
    return mask

def _select(score, fraction, margin, min_blocks):
    """ROI alani <= `fraction` (bant genisligi butcesi) olacak en buyuk maske:
    temizlik + kenar payi alani buyuttugu icin esik, bisection ile ayarlanir."""
    lo, hi, best = 0.0, fraction, None
    for _ in range(12):
        mid = (lo + hi) / 2
        m = _build(score, mid, margin, min_blocks)
        if m.mean() <= fraction: best, lo = m, mid
        else: hi = mid
    return best if best is not None else np.zeros(score.shape, bool)

def roi_mask_spectral_residual(img, fraction=0.25, margin=1, min_blocks=4, size=96, pad=16, smooth=2.0):
    """Ana yontem. fraction: ROI'ye ayrilacak en fazla blok orani (bant genisligi butcesi)."""
    sal = spectral_residual(img, size=size, pad=pad)
    score = block_mean(sal)
    if smooth > 0:                       # konturlarin ic bolgelerini de kapsa (blob ROI)
        score = ndi.gaussian_filter(score, sigma=smooth, mode='nearest')
    return _select(score, fraction, margin, min_blocks), sal

def roi_mask_block_energy(img, fraction=0.25, margin=1, min_blocks=4):
    """Karsilastirma: 8x8 blok varyansi (donanimda cok ucuz)."""
    g = _gray(img)
    h, w = g.shape
    hb, wb = -(-h // BLOCK), -(-w // BLOCK)
    pad = np.pad(g, ((0, hb * BLOCK - h), (0, wb * BLOCK - w)), mode="edge")
    blk = pad.reshape(hb, BLOCK, wb, BLOCK)
    var = blk.var(axis=(1, 3))
    score = np.log1p(var)
    return _select(score, fraction, margin, min_blocks), score


def block_variance_scores_fixed(img):
    """RTL'deki ROI dedektorunun golden modeli: blok basina 64*sum(y^2) - (sum y)^2, y = Y_fixed - 128.
    Doner: (hb, wb) int64 skor dizisi."""
    from .color import rgb_to_ycbcr_fixed
    img = np.asarray(img)
    y = (img.astype(np.int64) if img.ndim == 2 else rgb_to_ycbcr_fixed(img)[..., 0]) - 128
    h, w = y.shape
    hb, wb = -(-h // BLOCK), -(-w // BLOCK)
    y = np.pad(y, ((0, hb * BLOCK - h), (0, wb * BLOCK - w)), mode="edge")
    b = y.reshape(hb, BLOCK, wb, BLOCK)
    s1 = b.sum(axis=(1, 3)); s2 = (b * b).sum(axis=(1, 3))
    return 64 * s2 - s1 * s1

def roi_mask_variance_fixed(img, thr):
    """RTL ic dedektoru ile ayni ROI maskesi: skor >= thr."""
    return block_variance_scores_fixed(img) >= thr
