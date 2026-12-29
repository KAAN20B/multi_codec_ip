`timescale 1ns/1ps
module jpeg_bitreader (
  input  wire        clk,
  input  wire        rst,
  input  wire        clear,
  input  wire        in_valid,
  input  wire [7:0]  in_byte,
  output wire        in_ready,
  output wire [15:0] peek_bits,
  output wire [5:0]  bit_count,
  input  wire        consume_en,
  input  wire [4:0]  consume_len,
  output reg         err_marker
);
  reg [31:0] bit_buf;
  reg [5:0]  bit_cnt;
  reg        ff_pend;

  assign in_ready  = (bit_cnt <= 6'd24) && !err_marker;
  assign peek_bits = bit_buf[31:16];
  assign bit_count = bit_cnt;

  reg        push_en;
  reg [7:0]  push_byte;
  reg        next_ff;
  reg        next_err;
  reg [4:0]  drop;
  reg [31:0] buf_d;
  reg [5:0]  cnt_d;
  reg [5:0]  sh_amt;

  always @(*) begin
    push_en   = 1'b0;
    push_byte = 8'd0;
    next_ff   = ff_pend;
    next_err  = err_marker;

    if (in_valid && in_ready) begin
      if (!ff_pend) begin
        if (in_byte == 8'hFF) begin
          next_ff = 1'b1;
        end else begin
          push_en   = 1'b1;
          push_byte = in_byte;
        end
      end else begin
        if (in_byte == 8'h00) begin
          next_ff   = 1'b0;
          push_en   = 1'b1;
          push_byte = 8'hFF;
        end else begin
          next_ff  = 1'b0;
          next_err = 1'b1;
        end
      end
    end

    drop   = consume_en ? consume_len : 5'd0;
    buf_d  = bit_buf << drop;
    cnt_d  = bit_cnt - {1'b0, drop};
    sh_amt = 6'd24 - cnt_d;
  end

  always @(posedge clk) begin
    if (rst || clear) begin
      bit_buf    <= 32'd0;
      bit_cnt    <= 6'd0;
      ff_pend    <= 1'b0;
      err_marker <= 1'b0;
    end else begin
      ff_pend    <= next_ff;
      err_marker <= next_err;
      if (push_en) begin
        bit_buf <= buf_d | ({24'd0, push_byte} << sh_amt[4:0]);
        bit_cnt <= cnt_d + 6'd8;
      end else begin
        bit_buf <= buf_d;
        bit_cnt <= cnt_d;
      end
    end
  end
endmodule