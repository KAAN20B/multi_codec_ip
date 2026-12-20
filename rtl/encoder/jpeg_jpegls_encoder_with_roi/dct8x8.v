// 8x8 DCT-II, tamsayi, Python dct2_fixed ile BIREBIR (roi_codec/dct.py)
//   1. gecis (satirlar):  t[i][k] = (sum_n x[i][n]*C[k][n] + 2^6) >>> 7
//   2. gecis (sutunlar):  f[k][j] = (sum_i C[k][i]*t[i][j] + 2^20) >>> 21
// Her cevrimde 1 cikis ornegi (8 carpici paralel): blok basina 128 cevrim.
// Yukleme: idle iken wr_en ile 64 ornek (raster, isaretli 9 bit: x-128). start ile baslat, done darbesi bekle,
// sonra rd_addr ile oku (1 cevrim gecikme).
`timescale 1ns/1ps
module dct8x8 (
  input  wire              clk,
  input  wire              rst,
  input  wire              wr_en,
  input  wire [5:0]        wr_addr,
  input  wire signed [8:0] wr_data,
  input  wire              start,
  output reg               busy,
  output reg               done,
  input  wire [5:0]        rd_addr,
  output reg signed [15:0] rd_data
);
  `include "gen/dct_coef.vh"

  reg signed [8:0]  x [0:63];
  reg signed [16:0] t [0:63];
  reg signed [15:0] f [0:63];
  reg [1:0] st;
  reg [5:0] cnt;
  wire [2:0] hi = cnt[5:3];
  wire [2:0] lo = cnt[2:0];
  integer n;
  reg signed [39:0] acc;

  always @(posedge clk) begin
    if (rst) begin
      st <= 0; cnt <= 0; busy <= 0; done <= 0;
    end else begin
      done <= 0;
      case (st)
        2'd0: if (start) begin st <= 1; cnt <= 0; busy <= 1; end
        2'd1: begin                                  // satir gecisi
          acc = 0;
          for (n = 0; n < 8; n = n + 1)
            acc = acc + x[{hi, n[2:0]}] * dct_cq(lo, n[2:0]);
          t[cnt] <= (acc + 40'sd64) >>> 7;
          cnt <= cnt + 1;
          if (cnt == 6'd63) st <= 2;
        end
        2'd2: begin                                  // sutun gecisi
          acc = 0;
          for (n = 0; n < 8; n = n + 1)
            acc = acc + dct_cq(hi, n[2:0]) * t[{n[2:0], lo}];
          f[cnt] <= (acc + 40'sd1048576) >>> 21;
          cnt <= cnt + 1;
          if (cnt == 6'd63) begin st <= 0; busy <= 0; done <= 1; end
        end
        default: st <= 0;
      endcase
    end
    if (wr_en) x[wr_addr] <= wr_data;
    rd_data <= f[rd_addr];
  end
endmodule
