// JPEG bit paketleyici: (deger, uzunluk) kelimelerini bayt akisina cevirir, 0xFF sonrasi 0x00 ekler.
// flush: kalan bitleri 1'lerle bayt siniri'na tamamlar (Python BitWriter.flush ile ayni).
// in_ready yalnizca IDLE iken 1'dir (baytlar bosaltilirken yeni kelime alinmaz).
`timescale 1ns/1ps
module jpeg_bitpacker (
  input  wire        clk,
  input  wire        rst,
  input  wire        in_valid,
  input  wire [31:0] in_data,      // alt in_len bit gecerli
  input  wire [5:0]  in_len,
  output wire        in_ready,
  input  wire        flush,        // IDLE iken darbe
  output reg         out_valid,
  output reg  [7:0]  out_byte,
  output reg         flush_done
);
  reg [63:0] acc;
  reg [6:0]  nbits;
  reg        stuff, flushing, draining, flush_req;
  reg [7:0]  byte_t;
  reg [2:0]  pad_t;

  assign in_ready = !draining;

  always @(posedge clk) begin
    if (rst) begin
      acc <= 0; nbits <= 0; stuff <= 0; flushing <= 0; draining <= 0; flush_req <= 0;
      out_valid <= 0; out_byte <= 0; flush_done <= 0;
    end else begin
      out_valid <= 0; flush_done <= 0;
      if (flush) flush_req <= 1;                  // flush darbesi mesgulken gelirse kaybolmasin
      if (!draining) begin
        if (in_valid) begin
          acc <= (acc << in_len) | {32'd0, in_data};
          nbits <= nbits + in_len;
          draining <= 1;
        end else if (flush || flush_req) begin
          flush_req <= 0;
          pad_t = (3'd0 - nbits[2:0]);
          acc <= (acc << pad_t) | ((64'd1 << pad_t) - 64'd1);
          nbits <= nbits + pad_t;
          flushing <= 1; draining <= 1;
        end
      end else begin
        if (stuff) begin
          out_valid <= 1; out_byte <= 8'h00; stuff <= 0;
        end else if (nbits >= 8) begin
          byte_t = (acc >> (nbits - 8)) & 64'hFF;
          out_valid <= 1; out_byte <= byte_t;
          nbits <= nbits - 8;
          if (byte_t == 8'hFF) stuff <= 1;
        end else begin
          draining <= 0;
          if (flushing) begin flush_done <= 1; flushing <= 0; end
        end
      end
    end
  end
endmodule
