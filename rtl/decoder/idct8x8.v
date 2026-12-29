`timescale 1ns/1ps
// 8x8 IDCT-II (C^T * F * C + 128), dct8x8.v ile ayni Q14/Q7 sabit nokta olceklemesi.
// 8 paralel carpici -> blok basina 128 cevrim, okuma 1 cevrim gecikmeli.
module idct8x8 (
  input  wire               clk,
  input  wire               rst,
  input  wire               wr_en,
  input  wire [5:0]         wr_addr,
  input  wire signed [15:0] wr_data,
  input  wire               start,
  output reg                busy,
  output reg                done,
  input  wire [5:0]         rd_addr,
  output reg  [7:0]         rd_data
);
  `include "roi_dec_tables.vh"

  reg signed [15:0] f [0:63];
  reg signed [23:0] t [0:63];
  reg [7:0]         x [0:63];

  reg [1:0] st;
  reg [5:0] cnt;
  wire [2:0] hi = cnt[5:3];
  wire [2:0] lo = cnt[2:0];

  integer n;
  reg signed [15:0] f_t, c_t;
  reg signed [23:0] t_t;
  reg signed [43:0] acc, sh, pix;

  always @(posedge clk) begin
    if (rst) begin
      st   <= 2'd0;
      cnt  <= 6'd0;
      busy <= 1'b0;
      done <= 1'b0;
    end else begin
      done <= 1'b0;
      case (st)
        2'd0: begin
          if (start) begin
            st   <= 2'd1;
            cnt  <= 6'd0;
            busy <= 1'b1;
          end
        end

        2'd1: begin // 1. gecis: satirlar
          acc = 44'sd0;
          for (n = 0; n < 8; n = n + 1) begin
            f_t = f[{hi, n[2:0]}];
            c_t = dec_dct_cq(n[2:0], lo);
            acc = acc + (f_t * c_t);
          end
          sh     = (acc + 44'sd64) >>> 7;
          t[cnt] <= sh[23:0];
          cnt    <= cnt + 6'd1;
          if (cnt == 6'd63) st <= 2'd2;
        end

        2'd2: begin // 2. gecis: sutunlar + seviye kaydirma (+128) + doyurma
          acc = 44'sd0;
          for (n = 0; n < 8; n = n + 1) begin
            c_t = dec_dct_cq(n[2:0], hi);
            t_t = t[{n[2:0], lo}];
            acc = acc + (c_t * t_t);
          end
          pix = ((acc + 44'sd1048576) >>> 21) + 44'sd128;
          if (pix < 44'sd0)        x[cnt] <= 8'd0;
          else if (pix > 44'sd255) x[cnt] <= 8'd255;
          else                     x[cnt] <= pix[7:0];

          cnt <= cnt + 6'd1;
          if (cnt == 6'd63) begin
            st   <= 2'd0;
            busy <= 1'b0;
            done <= 1'b1;
          end
        end

        default: st <= 2'd0;
      endcase
    end

    if (wr_en) f[wr_addr] <= wr_data;
    rd_data <= x[rd_addr];
  end
endmodule