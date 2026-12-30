import numpy as np
from PIL import Image


def calc_psnr(a, b, mask=None):
    d = (a.astype(np.float64) - b.astype(np.float64)) ** 2
    if mask is not None:
        d = d[mask]
    mse = d.mean()
    return float("inf") if mse == 0 else 10.0 * np.log10(255.0 ** 2 / mse)


orig = np.asarray(Image.open("orig_256.png").convert("RGB"))
H, W = orig.shape[:2]
hb, wb = (H + 7) // 8, (W + 7) // 8
with open("roi_mask.hex") as f:
    bmask = np.array([int(line.strip()) for line in f], dtype=bool).reshape(hb, wb)
pmask = np.kron(bmask.astype(np.uint8), np.ones((8, 8), dtype=np.uint8))[:H, :W].astype(bool)

# 1) ROI-JPEG dogrulamasi
hw_jpeg = np.asarray(Image.open("hw_roi_jpeg.ppm").convert("RGB"))
Image.fromarray(hw_jpeg).save("hw_roi_jpeg.png")
ref_jpeg = np.asarray(Image.open("ref_roi_jpeg.png").convert("RGB"))

diff_j = np.abs(hw_jpeg.astype(np.int64) - ref_jpeg.astype(np.int64))
print("=== 1) ROI-JPEG (q_roi=92, q_bg=20) ===")
print(f"  Donanim vs Python Ref : Max fark = {diff_j.max()}, PSNR = {calc_psnr(hw_jpeg, ref_jpeg):.2f} dB")
print(f"  Donanim vs Orijinal   : ROI PSNR = {calc_psnr(hw_jpeg, orig, pmask):.2f} dB | BG PSNR = {calc_psnr(hw_jpeg, orig, ~pmask):.2f} dB")

# 2) ROI-JPEG-LS dogrulamasi (R kanali, near_roi=0, near_bg=4)
hw_ls = np.asarray(Image.open("hw_roi_ls.pgm").convert("L"))
Image.fromarray(hw_ls, mode="L").save("hw_roi_ls.png")
ref_ls = np.asarray(Image.open("ref_roi_ls.png").convert("L"))

diff_ls_ref = np.abs(hw_ls.astype(np.int64) - ref_ls.astype(np.int64))
diff_ls_ori = np.abs(hw_ls.astype(np.int64) - orig[..., 0].astype(np.int64))
print("\n=== 2) ROI-JPEG-LS (near_roi=0, near_bg=4) ===")
print(f"  Donanim vs Python Ref : Max fark = {diff_ls_ref.max()} (0 ise tam bit-exact)")
print(f"  Donanim vs Orijinal   : ROI Max hata = {diff_ls_ori[pmask].max()} (kayipsiz=0) | BG Max hata = {diff_ls_ori[~pmask].max()} (<= 4)")
print(f"  Donanim vs Orijinal   : ROI PSNR = {calc_psnr(hw_ls, orig[..., 0], pmask):.2f} dB | BG PSNR = {calc_psnr(hw_ls, orig[..., 0], ~pmask):.2f} dB")