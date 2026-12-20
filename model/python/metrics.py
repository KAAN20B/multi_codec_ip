import numpy as np

def mask_to_pixels(block_mask, shape, block=8):
    m = np.kron(block_mask.astype(np.uint8), np.ones((block, block), dtype=np.uint8)).astype(bool)
    return m[:shape[0], :shape[1]]

def psnr(a, b, mask=None):
    d = (a.astype(np.float64) - b.astype(np.float64)) ** 2
    if mask is not None:
        if d.ndim == 3: mask = mask[..., None] & np.ones(d.shape, bool)
        d = d[mask]
        if d.size == 0: return float("nan")
    mse = d.mean()
    return float("inf") if mse == 0 else 10 * np.log10(255.0 ** 2 / mse)

def roi_psnr(a, b, block_mask):
    """(ROI PSNR, arka plan PSNR)"""
    pm = mask_to_pixels(block_mask, a.shape[:2])
    return psnr(a, b, pm), psnr(a, b, ~pm)
