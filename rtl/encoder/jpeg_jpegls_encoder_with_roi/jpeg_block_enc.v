// Bir 8x8 bilesen blogu icin: quantization (carpma ile bolme, tablo ROI'ye gore) -> zigzag ->
// DC fark / AC run-size -> Huffman. Cikti (kod,uzunluk) kelimeleri bit paketleyiciye gider.
// Python karsiligi: codec.encode icindeki quantize + entropi dongusu.
//   q = floor((2|c| + Q) / (2Q)) = ((2|c|+Q) * recip) >> 24,  recip = ceil(2^24 / (2Q))   (tum Q=1..255 icin kesin)
`timescale 1ns/1ps
module jpeg_block_enc (
  input  wire        clk,
  input  wire        rst,
  // quantization tablosu yazma portu: addr = {roi, chroma, raster_pos}
  input  wire        cfg_we,
  input  wire [7:0]  cfg_addr,
  input  wire [7:0]  cfg_q,
  input  wire [23:0] cfg_recip,
  input  wire        sof,            // DC tahmincilerini sifirla
  input  wire        start,
  input  wire [1:0]  comp,           // 0=Y 1=Cb 2=Cr
  input  wire        roi,
  output reg         busy,
  output reg         done,
  output reg  [5:0]  coef_addr,      // DCT sonucu okuma (raster), 1 cevrim gecikmeli
  input  wire signed [15:0] coef_data,
  output wire        pk_valid,
  output wire [31:0] pk_data,
  output wire [5:0]  pk_len,
  input  wire        pk_ready
);
  `include "gen/zigzag.vh"
  `include "gen/huff.vh"

  localparam S_IDLE = 4'd0, S_ADDR = 4'd1, S_RD = 4'd2, S_QUANT = 4'd3, S_SYM = 4'd4,
             S_NEXT = 4'd5, S_EMIT = 4'd6, S_DONE = 4'd7;

  reg [31:0] qt_mem [0:255];
  reg [31:0] qt_rd;
  reg [3:0]  st, ret;
  reg [5:0]  k, run;
  reg signed [15:0] pred0, pred1, pred2;
  reg [1:0]  comp_r;
  reg        roi_r;
  reg signed [15:0] qv_r;
  reg [31:0] ew_data;
  reg [5:0]  ew_len;
  wire       tbl = (comp_r != 2'd0);

  assign pk_valid = (st == S_EMIT);
  assign pk_data  = ew_data;
  assign pk_len   = ew_len;

  function [3:0] cat;                 // buyukluk kategorisi (bit sayisi)
    input [12:0] v;
    integer i;
    begin
      cat = 0;
      for (i = 0; i < 13; i = i + 1) if (v[i]) cat = i + 1;
    end
  endfunction

  // temsili (blocking) ara degiskenler
  reg [15:0] a_t;
  reg [16:0] n_t;
  reg [40:0] prod_t;
  integer    qv_t, diff_t, vb_t, mag_t;
  reg [3:0]  s_t;
  reg [20:0] hw_t;
  reg [7:0]  sym_t;
  reg signed [15:0] pred_t;

  always @(posedge clk) begin
    if (cfg_we) qt_mem[cfg_addr] <= {cfg_recip, cfg_q};
    if (rst) begin
      st <= S_IDLE; busy <= 0; done <= 0; k <= 0; run <= 0; coef_addr <= 0;
      pred0 <= 0; pred1 <= 0; pred2 <= 0;
    end else begin
      done <= 0;
      if (sof) begin pred0 <= 0; pred1 <= 0; pred2 <= 0; end
      case (st)
        S_IDLE: if (start) begin
          comp_r <= comp; roi_r <= roi; k <= 0; run <= 0; busy <= 1; st <= S_ADDR;
        end
        S_ADDR: begin
          coef_addr <= zz_pos(k);
          qt_rd     <= qt_mem[{roi_r, tbl, zz_pos(k)}];
          st <= S_RD;
        end
        S_RD: st <= S_QUANT;                       // DCT ve tablo okumasi tamamlanir
        S_QUANT: begin
          a_t    = coef_data[15] ? (16'd0 - coef_data) : coef_data;
          n_t    = {a_t, 1'b0} + qt_rd[7:0];
          prod_t = n_t * qt_rd[31:8];
          mag_t  = prod_t >> 24;
          qv_t   = coef_data[15] ? -mag_t : mag_t;
          if (k == 0) begin
            pred_t = (comp_r == 2'd0) ? pred0 : (comp_r == 2'd1) ? pred1 : pred2;
            diff_t = qv_t - pred_t;
            if (comp_r == 2'd0) pred0 <= qv_t; else if (comp_r == 2'd1) pred1 <= qv_t; else pred2 <= qv_t;
            mag_t  = diff_t < 0 ? -diff_t : diff_t;
            s_t    = cat(mag_t[12:0]);
            vb_t   = (diff_t < 0 ? diff_t + (1 << s_t) - 1 : diff_t) & ((1 << s_t) - 1);
            hw_t   = dc_huff(tbl, s_t);
            ew_data <= ({16'd0, hw_t[15:0]} << s_t) | vb_t;
            ew_len  <= hw_t[20:16] + s_t;
            ret <= S_NEXT; st <= S_EMIT;
          end else if (qv_t == 0) begin
            run <= run + 1; st <= S_NEXT;
          end else begin
            qv_r <= qv_t; st <= S_SYM;
          end
        end
        S_SYM: begin
          if (run > 15) begin                       // ZRL
            hw_t = ac_huff(tbl, 8'hF0);
            ew_data <= {16'd0, hw_t[15:0]}; ew_len <= hw_t[20:16];
            run <= run - 16; ret <= S_SYM; st <= S_EMIT;
          end else begin
            mag_t = qv_r < 0 ? -qv_r : qv_r;
            s_t   = cat(mag_t[12:0]);
            vb_t  = (qv_r < 0 ? qv_r + (1 << s_t) - 1 : qv_r) & ((1 << s_t) - 1);
            sym_t = {run[3:0], s_t};
            hw_t  = ac_huff(tbl, sym_t);
            ew_data <= ({16'd0, hw_t[15:0]} << s_t) | vb_t;
            ew_len  <= hw_t[20:16] + s_t;
            run <= 0; ret <= S_NEXT; st <= S_EMIT;
          end
        end
        S_NEXT: begin
          if (k == 6'd63) begin
            if (run != 0) begin                     // EOB
              hw_t = ac_huff(tbl, 8'h00);
              ew_data <= {16'd0, hw_t[15:0]}; ew_len <= hw_t[20:16];
              ret <= S_DONE; st <= S_EMIT;
            end else st <= S_DONE;
          end else begin k <= k + 1; st <= S_ADDR; end
        end
        S_EMIT: if (pk_ready) st <= ret;
        S_DONE: begin busy <= 0; done <= 1; st <= S_IDLE; end
        default: st <= S_IDLE;
      endcase
    end
  end
endmodule
