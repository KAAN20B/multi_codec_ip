// ROI destekli baseline JPEG encoder cekirdegi (4:4:4, 8 bit).
//   piksel (8x8 blok sirasi, blok icinde raster) -> RGB->YCbCr (sabit nokta) -> [blok varyans ROI dedektoru]
//   -> DCT -> ROI'ye gore quantization -> zigzag -> Huffman -> 0xFF stuffing -> bayt akisi
// Cikti = JPEG tarama (scan) verisi; baslik (JFIF/DQT/SOF/DHT/SOS + ROI maskesi APP15) yazilim tarafindan eklenir.
// ROI bayragi: cfg_roi_mode=0 -> disaridan (pix_roi, blogun ilk pikselinde ornekleme),
//              cfg_roi_mode=1 -> ic dedektor: score = 64*sum(y^2) - (sum y)^2 >= cfg_thr  (y = Y-128)
// roi_out/roi_out_valid: her blok icin kullanilan bayrak (yazilim maskeyi baslik icin toplar).
`timescale 1ns/1ps
module jpeg_roi_enc (
  input  wire        clk,
  input  wire        rst,
  input  wire        sof,                // kare basi: DC tahmincileri sifirla
  // yapilandirma
  input  wire        cfg_we,
  input  wire [7:0]  cfg_addr,
  input  wire [7:0]  cfg_q,
  input  wire [23:0] cfg_recip,
  input  wire        cfg_roi_mode,
  input  wire [31:0] cfg_thr,
  // piksel girisi
  input  wire        pix_valid,
  output wire        pix_ready,
  input  wire [7:0]  pix_r, pix_g, pix_b,
  input  wire        pix_roi,
  input  wire        eoi,                // son bloktan sonra: bit paketleyiciyi bosalt
  // cikis
  output wire        out_valid,
  output wire [7:0]  out_byte,
  output reg         roi_out_valid,
  output reg         roi_out,
  output reg         done,               // eoi sonrasi bosaltma bitti
  output wire        busy
);
  localparam S_LOAD = 4'd0, S_COPY = 4'd1, S_DSTART = 4'd2, S_DWAIT = 4'd3, S_ESTART = 4'd4,
             S_EWAIT = 4'd5, S_FLUSH = 4'd6, S_FWAIT = 4'd7, S_END = 4'd8;

  reg [3:0] st;
  reg [5:0] pc;                          // yukleme / kopya sayaci
  reg [1:0] comp;
  reg signed [8:0] ybuf [0:63];
  reg signed [8:0] cbbuf [0:63];
  reg signed [8:0] crbuf [0:63];
  reg signed [14:0] sum_y;
  reg [20:0]        sumsq_y;
  reg               roi_ext, roi_flag;
  reg               eoi_pend;

  assign pix_ready = (st == S_LOAD) && !eoi_pend;
  assign busy      = (st != S_LOAD);

  // ---------------- RGB -> YCbCr (libjpeg sabitleri, 16 bit kesir) - Python rgb_to_ycbcr_fixed ile ayni
  wire signed [33:0] r_s = {26'd0, pix_r}, g_s = {26'd0, pix_g}, b_s = {26'd0, pix_b};
  wire signed [33:0] y_full  = 34'sd19595 * r_s + 34'sd38470 * g_s + 34'sd7471 * b_s + 34'sd32768;
  wire signed [33:0] cb_full = -34'sd11059 * r_s - 34'sd21709 * g_s + 34'sd32768 * b_s + 34'sd8388608 + 34'sd32767;
  wire signed [33:0] cr_full = 34'sd32768 * r_s - 34'sd27439 * g_s - 34'sd5329 * b_s + 34'sd8388608 + 34'sd32767;
  wire signed [9:0]  y_v  = y_full  >>> 16;
  wire signed [9:0]  cb_v = cb_full >>> 16;
  wire signed [9:0]  cr_v = cr_full >>> 16;
  wire signed [8:0]  ys = y_v[8:0] - 9'sd128;    // seviye kaydirma (0..255 -> -128..127)
  // kare: ayri, ISARETLI carpim (isaretsiz sumsq_y ile ayni ifadede olursa negatif ys sifirla genisler -> yanlis)
  wire signed [17:0] ysq_s = ys * ys;
  wire        [17:0] ysq   = ysq_s[17:0];
  wire signed [8:0]  cbs = cb_v[8:0] - 9'sd128;
  wire signed [8:0]  crs = cr_v[8:0] - 9'sd128;

  // ---------------- alt moduller
  wire        dct_busy, dct_done;
  wire [5:0]  coef_addr;
  wire signed [15:0] coef_data;
  wire        dct_wr_en = (st == S_COPY);
  wire signed [8:0] dct_wr_data = (comp == 2'd0) ? ybuf[pc] : (comp == 2'd1) ? cbbuf[pc] : crbuf[pc];
  dct8x8 u_dct (.clk(clk), .rst(rst), .wr_en(dct_wr_en), .wr_addr(pc), .wr_data(dct_wr_data),
                .start(st == S_DSTART), .busy(dct_busy), .done(dct_done),
                .rd_addr(coef_addr), .rd_data(coef_data));

  wire        be_busy, be_done, pk_valid, pk_ready;
  wire [31:0] pk_data;
  wire [5:0]  pk_len;
  jpeg_block_enc u_be (.clk(clk), .rst(rst), .cfg_we(cfg_we), .cfg_addr(cfg_addr), .cfg_q(cfg_q),
                       .cfg_recip(cfg_recip), .sof(sof), .start(st == S_ESTART), .comp(comp), .roi(roi_flag),
                       .busy(be_busy), .done(be_done), .coef_addr(coef_addr), .coef_data(coef_data),
                       .pk_valid(pk_valid), .pk_data(pk_data), .pk_len(pk_len), .pk_ready(pk_ready));

  wire flush_done;
  jpeg_bitpacker u_pk (.clk(clk), .rst(rst), .in_valid(pk_valid), .in_data(pk_data), .in_len(pk_len),
                       .in_ready(pk_ready), .flush(st == S_FLUSH), .out_valid(out_valid), .out_byte(out_byte),
                       .flush_done(flush_done));

  // ---------------- ROI skoru
  wire signed [31:0] sum_sq_term = sum_y * sum_y;           // her zaman >= 0
  wire [31:0] score = {sumsq_y, 6'd0} - sum_sq_term;        // 64*sum(y^2) - (sum y)^2  (varyans * 64^2)
  wire        det_roi = (score >= cfg_thr);

  always @(posedge clk) begin
    if (rst) begin
      st <= S_LOAD; pc <= 0; comp <= 0; sum_y <= 0; sumsq_y <= 0; roi_ext <= 0; roi_flag <= 0;
      eoi_pend <= 0; roi_out_valid <= 0; roi_out <= 0; done <= 0;
    end else begin
      roi_out_valid <= 0; done <= 0;
      if (eoi) eoi_pend <= 1;
      case (st)
        S_LOAD: begin
          if (pix_valid && pix_ready) begin
            ybuf[pc] <= ys; cbbuf[pc] <= cbs; crbuf[pc] <= crs;
            if (pc == 0) begin
              roi_ext <= pix_roi;
              sum_y <= ys; sumsq_y <= {3'd0, ysq};
            end else begin
              sum_y <= sum_y + ys; sumsq_y <= sumsq_y + {3'd0, ysq};
            end
            pc <= pc + 1;
            if (pc == 6'd63) st <= S_COPY;          // bu cevrimde son piksel yazildi
          end else if (eoi_pend && pc == 0) st <= S_FLUSH;
        end
        S_COPY: begin
          if (pc == 0) begin
            // blok tamam: bayragi belirle (ilk giriste sabitlenir)
            roi_flag <= cfg_roi_mode ? det_roi : roi_ext;
          end
          pc <= pc + 1;
          if (pc == 6'd63) st <= S_DSTART;
        end
        S_DSTART: st <= S_DWAIT;
        S_DWAIT: if (dct_done) st <= S_ESTART;
        S_ESTART: st <= S_EWAIT;
        S_EWAIT: if (be_done) begin
          if (comp == 2'd2) begin
            comp <= 0; st <= S_LOAD; sum_y <= 0; sumsq_y <= 0;
            roi_out_valid <= 1; roi_out <= roi_flag;
          end else begin
            comp <= comp + 1; st <= S_COPY; pc <= 0;
          end
        end
        S_FLUSH: st <= S_FWAIT;
        S_FWAIT: if (flush_done) begin done <= 1; st <= S_END; end
        S_END: if (sof) begin st <= S_LOAD; eoi_pend <= 0; end
        default: st <= S_LOAD;
      endcase
    end
  end
endmodule
