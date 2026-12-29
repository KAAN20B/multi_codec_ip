`timescale 1ns/1ps
// Cift kodekli ust decoder modulu (roi_codec_top.v simetrigi, Verilog-2001):
//   codec_sel = 0 -> ROI destekli Baseline JPEG Decoder (4:4:4 RGB veya Gri)
//   codec_sel = 1 -> ROI destekli JPEG-LS Decoder (kayipsiz / near-lossless)
module roi_decoder_top #(
  parameter MAXW  = 512,
  parameter MASKN = 4096
) (
  input  wire        clk,
  input  wire        rst,
  input  wire        codec_sel,
  input  wire        sof,
  // ---- Ortak giris (sikistirilmis tarama baytlari)
  input  wire        in_valid,
  input  wire [7:0]  in_byte,
  output wire        in_ready,
  // ---- Ortak goruntu boyutu ve 8x8 ROI maskesi yazma portu
  input  wire [15:0] cfg_w,
  input  wire [15:0] cfg_h,
  input  wire        cfg_roi_en,
  input  wire        mask_we,
  input  wire [11:0] mask_addr,
  input  wire        mask_data,
  // ---- JPEG
  input  wire        j_cfg_gray,
  input  wire        j_cfg_we,
  input  wire [7:0]  j_cfg_addr,
  input  wire [7:0]  j_cfg_q,
  output wire        j_pix_valid,
  input  wire        j_pix_ready,
  output wire [7:0]  j_pix_r,
  output wire [7:0]  j_pix_g,
  output wire [7:0]  j_pix_b,
  output wire [15:0] j_pix_x,
  output wire [15:0] j_pix_y,
  output wire        j_pix_in_bounds,
  output wire        j_err,
  // ---- JPEG-LS
  input  wire [7:0]  l_cfg_near_roi,
  input  wire [7:0]  l_cfg_near_bg,
  output wire        l_pix_valid,
  input  wire        l_pix_ready,
  output wire [7:0]  l_pix_data,
  // ---- Ortak durum cikislari
  output wire        done,
  output wire        busy
);
  wire j_in_ready, l_in_ready;
  wire j_done, l_done, j_busy, l_busy;

  jpeg_roi_dec #(.MASKN(MASKN)) u_jpeg_dec (
    .clk           (clk),
    .rst           (rst),
    .sof           (sof && !codec_sel),
    .cfg_w         (cfg_w),
    .cfg_h         (cfg_h),
    .cfg_gray      (j_cfg_gray),
    .cfg_roi_en    (cfg_roi_en),
    .cfg_we        (j_cfg_we),
    .cfg_addr      (j_cfg_addr),
    .cfg_q         (j_cfg_q),
    .mask_we       (mask_we),
    .mask_addr     (mask_addr),
    .mask_data     (mask_data),
    .in_valid      (in_valid && !codec_sel),
    .in_byte       (in_byte),
    .in_ready      (j_in_ready),
    .pix_valid     (j_pix_valid),
    .pix_ready     (j_pix_ready),
    .pix_r         (j_pix_r),
    .pix_g         (j_pix_g),
    .pix_b         (j_pix_b),
    .pix_x         (j_pix_x),
    .pix_y         (j_pix_y),
    .pix_in_bounds (j_pix_in_bounds),
    .done          (j_done),
    .busy          (j_busy),
    .err           (j_err)
  );

  jpegls_dec #(.MAXW(MAXW), .MASKN(MASKN)) u_ls_dec (
    .clk          (clk),
    .rst          (rst),
    .cfg_w        (cfg_w),
    .cfg_h        (cfg_h),
    .cfg_near_roi (l_cfg_near_roi),
    .cfg_near_bg  (l_cfg_near_bg),
    .cfg_roi_en   (cfg_roi_en),
    .mask_we      (mask_we),
    .mask_addr    (mask_addr),
    .mask_data    (mask_data),
    .start        (sof && codec_sel),
    .in_valid     (in_valid && codec_sel),
    .in_byte      (in_byte),
    .in_ready     (l_in_ready),
    .pix_valid    (l_pix_valid),
    .pix_ready    (l_pix_ready),
    .pix_data     (l_pix_data),
    .done         (l_done),
    .busy         (l_busy)
  );

  assign in_ready = codec_sel ? l_in_ready : j_in_ready;
  assign done     = codec_sel ? l_done     : j_done;
  assign busy     = codec_sel ? l_busy     : j_busy;
endmodule