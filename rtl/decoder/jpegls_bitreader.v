`timescale 1ns/1ps
// JPEG-LS (T.87) bit okuyucu: 0xFF baytindan sonraki baytin yalnizca alt 7 biti okunur.
module jpegls_bitreader (
  input  wire        clk,
  input  wire        rst,
  input  wire        clear,
  input  wire        in_valid,
  input  wire [7:0]  in_byte,
  output wire        in_ready,
  output wire [15:0] peek_bits,
  output wire [5:0]  bit_count,
  input  wire        consume_en,
  input  wire [4:0]  consume_len
);
  reg [31:0] bit_buf;
  reg [5:0]  bit_cnt;
  reg        ff_flag;

  assign in_ready  = (bit_cnt <= 6'd24);
  assign peek_bits = bit_buf[31:16];
  assign bit_count = bit_cnt;

  reg [4:0]  drop;
  reg [31:0] buf_d;
  reg [5:0]  cnt_d;
  reg [5:0]  sh_amt;
  reg [31:0] add_val;
  reg [5:0]  add_len;

  always @(*) begin
    drop  = consume_en ? consume_len : 5'd0;
    buf_d = bit_buf << drop;
    cnt_d = bit_cnt - {1'b0, drop};

    if (ff_flag) begin
      add_len = 6'd7;
      sh_amt  = 6'd25 - cnt_d;
      add_val = {25'd0, in_byte[6:0]} << sh_amt[4:0];
    end else begin
      add_len = 6'd8;
      sh_amt  = 6'd24 - cnt_d;
      add_val = {24'd0, in_byte} << sh_amt[4:0];
    end
  end

  always @(posedge clk) begin
    if (rst || clear) begin
      bit_buf <= 32'd0;
      bit_cnt <= 6'd0;
      ff_flag <= 1'b0;
    end else begin
      if (in_valid && in_ready) begin
        bit_buf <= buf_d | add_val;
        bit_cnt <= cnt_d + add_len;
        ff_flag <= (in_byte == 8'hFF);
      end else begin
        bit_buf <= buf_d;
        bit_cnt <= cnt_d;
      end
    end
  end
endmodule