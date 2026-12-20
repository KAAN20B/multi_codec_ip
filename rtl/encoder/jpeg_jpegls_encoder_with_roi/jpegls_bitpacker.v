// JPEG-LS bit paketleyici: 0xFF'ten sonraki bayt yalnizca 7 bit tasir (MSB=0). Python LSBitWriter ile ayni.
// flush: son baytı 0'larla doldurur; son bayt 0xFF ise 0x00 ekler.
`timescale 1ns/1ps
module jpegls_bitpacker (
  input  wire        clk,
  input  wire        rst,
  input  wire        in_valid,
  input  wire [31:0] in_data,
  input  wire [5:0]  in_len,
  output wire        in_ready,
  input  wire        flush,
  output reg         out_valid,
  output reg  [7:0]  out_byte,
  output reg         flush_done
);
  reg [63:0] acc;
  reg [6:0]  nbits;
  reg        ff, flushing, draining, flush_req;
  reg [3:0]  avail_t;
  reg [7:0]  byte_t;
  assign in_ready = !draining;

  always @(posedge clk) begin
    if (rst) begin
      acc <= 0; nbits <= 0; ff <= 0; flushing <= 0; draining <= 0; flush_req <= 0;
      out_valid <= 0; out_byte <= 0; flush_done <= 0;
    end else begin
      out_valid <= 0; flush_done <= 0;
      if (flush) flush_req <= 1;                  // flush darbesi mesgulken gelirse kaybolmasin
      if (!draining) begin
        if (in_valid) begin
          acc <= (acc << in_len) | {32'd0, in_data};
          nbits <= nbits + in_len;
          draining <= 1;
        end else if (flush || flush_req) begin flushing <= 1; draining <= 1; flush_req <= 0; end
      end else begin
        avail_t = ff ? 4'd7 : 4'd8;
        if (nbits >= avail_t) begin
          byte_t = (acc >> (nbits - avail_t)) & ((64'd1 << avail_t) - 64'd1);
          out_valid <= 1; out_byte <= byte_t; nbits <= nbits - avail_t; ff <= (byte_t == 8'hFF);
        end else if (flushing && nbits != 0) begin
          byte_t = (acc << (avail_t - nbits)) & ((64'd1 << avail_t) - 64'd1);
          out_valid <= 1; out_byte <= byte_t; nbits <= 0; ff <= (byte_t == 8'hFF);
        end else if (flushing && ff) begin
          out_valid <= 1; out_byte <= 8'h00; ff <= 0;
        end else begin
          draining <= 0;
          if (flushing) begin flush_done <= 1; flushing <= 0; end
        end
      end
    end
  end
endmodule
