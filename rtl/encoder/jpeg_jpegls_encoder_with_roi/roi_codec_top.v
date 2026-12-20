// Cok-kodekli ust modul: codec_sel=0 -> ROI'li baseline JPEG, codec_sel=1 -> JPEG-LS (kayipsiz/near-lossless + ROI).
// Iki cekirdek de bulunur; secilmeyen cekirdegin giris gecerlilikleri kapatilir, cikis baytlari tek porta birlestirilir.
// Not: codec_sel yalnizca cekirdekler bostayken (busy=0) degistirilmelidir.
`timescale 1ns/1ps
module roi_codec_top #(
  parameter MAXW  = 512,
  parameter MASKN = 4096
) (
  input  wire        clk,
  input  wire        rst,
  input  wire        codec_sel,                 // 0: JPEG, 1: JPEG-LS
  input  wire        sof,                       // JPEG: kare basi / JPEG-LS: start
  input  wire        eoi,
  // ---- JPEG
  input  wire        j_cfg_we,
  input  wire [7:0]  j_cfg_addr,
  input  wire [7:0]  j_cfg_q,
  input  wire [23:0] j_cfg_recip,
  input  wire        j_cfg_roi_mode,
  input  wire [31:0] j_cfg_thr,
  input  wire        j_pix_valid,
  output wire        j_pix_ready,
  input  wire [7:0]  j_pix_r, j_pix_g, j_pix_b,
  input  wire        j_pix_roi,
  output wire        j_roi_out_valid,
  output wire        j_roi_out,
  // ---- JPEG-LS
  input  wire [15:0] l_cfg_w,
  input  wire [15:0] l_cfg_h,
  input  wire [7:0]  l_cfg_near_roi,
  input  wire [7:0]  l_cfg_near_bg,
  input  wire        l_cfg_roi_en,
  input  wire        l_mask_we,
  input  wire [11:0] l_mask_addr,
  input  wire        l_mask_data,
  input  wire        l_pix_valid,
  output wire        l_pix_ready,
  input  wire [7:0]  l_pix_data,
  // ---- ortak cikis
  output wire        out_valid,
  output wire [7:0]  out_byte,
  output wire        done,
  output wire        busy
);
  wire j_ov, l_ov, j_done, l_done, j_busy, l_busy;
  wire [7:0] j_ob, l_ob;

  jpeg_roi_enc u_jpeg (.clk(clk), .rst(rst), .sof(sof && !codec_sel), .cfg_we(j_cfg_we), .cfg_addr(j_cfg_addr),
    .cfg_q(j_cfg_q), .cfg_recip(j_cfg_recip), .cfg_roi_mode(j_cfg_roi_mode), .cfg_thr(j_cfg_thr),
    .pix_valid(j_pix_valid && !codec_sel), .pix_ready(j_pix_ready), .pix_r(j_pix_r), .pix_g(j_pix_g),
    .pix_b(j_pix_b), .pix_roi(j_pix_roi), .eoi(eoi && !codec_sel), .out_valid(j_ov), .out_byte(j_ob),
    .roi_out_valid(j_roi_out_valid), .roi_out(j_roi_out), .done(j_done), .busy(j_busy));

  jpegls_enc #(.MAXW(MAXW), .MASKN(MASKN)) u_ls (.clk(clk), .rst(rst), .cfg_w(l_cfg_w), .cfg_h(l_cfg_h),
    .cfg_near_roi(l_cfg_near_roi), .cfg_near_bg(l_cfg_near_bg), .cfg_roi_en(l_cfg_roi_en),
    .mask_we(l_mask_we), .mask_addr(l_mask_addr), .mask_data(l_mask_data), .start(sof && codec_sel),
    .pix_valid(l_pix_valid && codec_sel), .pix_ready(l_pix_ready), .pix_data(l_pix_data),
    .eoi(eoi && codec_sel), .out_valid(l_ov), .out_byte(l_ob), .done(l_done), .busy(l_busy));

  assign out_valid = codec_sel ? l_ov   : j_ov;
  assign out_byte  = codec_sel ? l_ob   : j_ob;
  assign done      = codec_sel ? l_done : j_done;
  assign busy      = codec_sel ? l_busy : j_busy;
endmodule
