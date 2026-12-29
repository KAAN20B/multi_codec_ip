`timescale 1ns/1ps
// ROI destekli 4:4:4 (ve gri ton) Baseline JPEG Decoder (Verilog-2001).
module jpeg_roi_dec #(
  parameter MASKN = 4096
) (
  input  wire        clk,
  input  wire        rst,
  input  wire        sof,
  input  wire [15:0] cfg_w,
  input  wire [15:0] cfg_h,
  input  wire        cfg_gray,
  input  wire        cfg_roi_en,
  input  wire        cfg_we,
  input  wire [7:0]  cfg_addr,         // {roi, chroma, raster_pos}
  input  wire [7:0]  cfg_q,
  input  wire        mask_we,
  input  wire [11:0] mask_addr,
  input  wire        mask_data,
  input  wire        in_valid,
  input  wire [7:0]  in_byte,
  output wire        in_ready,
  output wire        pix_valid,
  input  wire        pix_ready,
  output wire [7:0]  pix_r,
  output wire [7:0]  pix_g,
  output wire [7:0]  pix_b,
  output wire [15:0] pix_x,
  output wire [15:0] pix_y,
  output wire        pix_in_bounds,
  output reg         done,
  output wire        busy,
  output wire        err
);
  `include "roi_dec_tables.vh"

  localparam S_IDLE       = 4'd0,
             S_BLK_START  = 4'd1,
             S_DC_HUFF    = 4'd2,
             S_DC_AMP     = 4'd3,
             S_AC_HUFF    = 4'd4,
             S_AC_ZFILL   = 4'd5,
             S_AC_AMP     = 4'd6,
             S_IDCT_START = 4'd7,
             S_IDCT_WAIT  = 4'd8,
             S_COPY_INIT  = 4'd9,
             S_COPY_RUN   = 4'd10,
             S_EMIT_PIX   = 4'd11,
             S_ERR        = 4'd12;

  reg [3:0]  st;
  reg [7:0]  qt_mem   [0:255];
  reg        mask_mem [0:MASKN-1];

  reg [15:0] W, H, wb, hb;
  reg [15:0] bx, by, blk_idx;
  reg        gray_r, roi_en_r, roi_flag;
  reg [1:0]  comp;

  reg signed [15:0] pred0, pred1, pred2;
  reg [6:0]  k, zero_rem, copy_cnt;
  reg        eob_flag;
  reg [3:0]  pending_cat;
  reg [5:0]  pc;
  reg [7:0]  ybuf  [0:63];
  reg [7:0]  cbbuf [0:63];
  reg [7:0]  crbuf [0:63];

  // Bit okuyucu
  wire [15:0] br_peek;
  wire [5:0]  br_cnt;
  reg         br_consume;
  reg  [4:0]  br_len;
  wire        br_err;

  jpeg_bitreader u_br (
    .clk         (clk),
    .rst         (rst),
    .clear       (sof && (st == S_IDLE)),
    .in_valid    (in_valid && (st != S_IDLE) && (st != S_ERR)),
    .in_byte     (in_byte),
    .in_ready    (in_ready),
    .peek_bits   (br_peek),
    .bit_count   (br_cnt),
    .consume_en  (br_consume),
    .consume_len (br_len),
    .err_marker  (br_err)
  );

  // IDCT
  reg                idct_wr_en;
  reg  [5:0]         idct_wr_addr;
  reg  signed [15:0] idct_wr_data;
  wire               idct_busy, idct_done;
  wire [5:0]         idct_rd_addr = copy_cnt[5:0];
  wire [7:0]         idct_rd_data;

  idct8x8 u_idct (
    .clk     (clk),
    .rst     (rst),
    .wr_en   (idct_wr_en),
    .wr_addr (idct_wr_addr),
    .wr_data (idct_wr_data),
    .start   (st == S_IDCT_START),
    .busy    (idct_busy),
    .done    (idct_done),
    .rd_addr (idct_rd_addr),
    .rd_data (idct_rd_data)
  );

  // Paralel 16-bit Kanonik Huffman Esleyici
  wire tbl        = (comp != 2'd0);
  wire is_ac_mode = (st == S_AC_HUFF);

  reg        huff_match;
  reg [4:0]  huff_len;
  reg [7:0]  huff_idx;
  reg [7:0]  huff_sym;

  integer    w;
  reg [15:0] pref_t, mn_t, mx_t;
  reg [7:0]  fst_t;
  reg        vld_t;
  reg [40:0] hinfo_t;

  always @(*) begin
    huff_match = 1'b0;
    huff_len   = 5'd0;
    huff_idx   = 8'd0;

    for (w = 0; w < 16; w = w + 1) begin
      pref_t  = br_peek >> (15 - w);
      hinfo_t = huff_range_info(is_ac_mode, tbl, w[3:0]);
      vld_t   = hinfo_t[40];
      mn_t    = hinfo_t[39:24];
      mx_t    = hinfo_t[23:8];
      fst_t   = hinfo_t[7:0];

      if (!huff_match && vld_t && (br_cnt >= (6'd1 + w[5:0])) &&
          (pref_t >= mn_t) && (pref_t <= mx_t)) begin
        huff_match = 1'b1;
        huff_len   = 5'd1 + w[4:0];
        huff_idx   = fst_t + (pref_t[7:0] - mn_t[7:0]);
      end
    end

    if (!is_ac_mode)
      huff_sym = {4'd0, huff_idx[3:0]};
    else
      huff_sym = tbl ? ac1_sym(huff_idx) : ac0_sym(huff_idx);
  end

  // Isaretli JPEG genlik cozumu
  function signed [15:0] decode_amp;
    input [15:0] peek;
    input [3:0]  cat;
    reg [15:0] raw_u;
    reg signed [15:0] thresh;
    begin
      if (cat == 4'd0) begin
        decode_amp = 16'sd0;
      end else begin
        raw_u  = peek >> (5'd16 - {1'b0, cat});
        thresh = (16'sd1 << cat) - 16'sd1;
        decode_amp = peek[15] ? $signed(raw_u) : ($signed(raw_u) - thresh);
      end
    end
  endfunction

  // Ters kuantalama ve IDCT yazma yolu
  wire [5:0] cur_raster = dec_zz_pos(k[5:0]);
  wire [7:0] cur_q      = qt_mem[{roi_flag, tbl, cur_raster}];
  wire signed [15:0] cur_pred = (comp == 2'd0) ? pred0 : (comp == 2'd1) ? pred1 : pred2;

  reg signed [15:0] amp_val;
  reg signed [15:0] dc_new;
  reg signed [24:0] dq_prod;

  always @(*) begin
    amp_val = decode_amp(br_peek, pending_cat);
    dc_new  = cur_pred + amp_val;

    br_consume   = 1'b0;
    br_len       = 5'd0;
    idct_wr_en   = 1'b0;
    idct_wr_addr = cur_raster;
    idct_wr_data = 16'sd0;
    dq_prod      = 25'sd0;

    if ((st == S_DC_HUFF || st == S_AC_HUFF) && huff_match) begin
      br_consume = 1'b1;
      br_len     = huff_len;
    end else if (st == S_DC_AMP && (pending_cat == 4'd0 || br_cnt >= {2'b00, pending_cat})) begin
      if (pending_cat != 4'd0) begin
        br_consume = 1'b1;
        br_len     = {1'b0, pending_cat};
      end
      dq_prod      = dc_new * $signed({1'b0, cur_q});
      idct_wr_en   = 1'b1;
      idct_wr_data = dq_prod[15:0];
    end else if (st == S_AC_AMP && (br_cnt >= {2'b00, pending_cat})) begin
      br_consume   = 1'b1;
      br_len       = {1'b0, pending_cat};
      dq_prod      = amp_val * $signed({1'b0, cur_q});
      idct_wr_en   = 1'b1;
      idct_wr_data = dq_prod[15:0];
    end else if (st == S_AC_ZFILL) begin
      idct_wr_en   = 1'b1;
      idct_wr_data = 16'sd0;
    end
  end

  // Sabit Noktali (Q16) YCbCr -> RGB Donusumu
  wire [7:0] y_cur  = ybuf[pc];
  wire [7:0] cb_cur = cbbuf[pc];
  wire [7:0] cr_cur = crbuf[pc];

  function [7:0] clamp_u8;
    input signed [26:0] v;
    begin
      if (v < 27'sd0)        clamp_u8 = 8'd0;
      else if (v > 27'sd255) clamp_u8 = 8'd255;
      else                   clamp_u8 = v[7:0];
    end
  endfunction

  reg signed [26:0] y_q16, cb_s, cr_s, r_q16, g_q16, b_q16;
  reg [7:0]         r_c, g_c, b_c;

  always @(*) begin
    y_q16 = $signed({3'd0, y_cur, 16'd0});
    cb_s  = $signed({19'd0, cb_cur}) - 27'sd128;
    cr_s  = $signed({19'd0, cr_cur}) - 27'sd128;

    r_q16 = (y_q16 + (27'sd91881  * cr_s) + 27'sd32768) >>> 16;
    g_q16 = (y_q16 - (27'sd22553  * cb_s) - (27'sd46802 * cr_s) + 27'sd32768) >>> 16;
    b_q16 = (y_q16 + (27'sd116130 * cb_s) + 27'sd32768) >>> 16;

    r_c = gray_r ? y_cur : clamp_u8(r_q16);
    g_c = gray_r ? y_cur : clamp_u8(g_q16);
    b_c = gray_r ? y_cur : clamp_u8(b_q16);
  end

  assign pix_valid     = (st == S_EMIT_PIX);
  assign pix_r         = r_c;
  assign pix_g         = g_c;
  assign pix_b         = b_c;
  assign pix_x         = {bx[12:0], pc[2:0]};
  assign pix_y         = {by[12:0], pc[5:3]};
  assign pix_in_bounds = (pix_x < W) && (pix_y < H);
  assign busy          = (st != S_IDLE);
  assign err           = (st == S_ERR);

  reg [3:0] rlen_t, acat_t;
  reg [5:0] dst_idx_t;

  // Ana Durum Makinesi
  always @(posedge clk) begin
    if (cfg_we)  qt_mem[cfg_addr]    <= cfg_q;
    if (mask_we) mask_mem[mask_addr] <= mask_data;

    if (rst) begin
      st          <= S_IDLE;
      W           <= 16'd0;
      H           <= 16'd0;
      wb          <= 16'd0;
      hb          <= 16'd0;
      bx          <= 16'd0;
      by          <= 16'd0;
      blk_idx     <= 16'd0;
      gray_r      <= 1'b0;
      roi_en_r    <= 1'b0;
      roi_flag    <= 1'b0;
      comp        <= 2'd0;
      pred0       <= 16'sd0;
      pred1       <= 16'sd0;
      pred2       <= 16'sd0;
      k           <= 7'd0;
      zero_rem    <= 7'd0;
      eob_flag    <= 1'b0;
      pending_cat <= 4'd0;
      copy_cnt    <= 7'd0;
      pc          <= 6'd0;
      done        <= 1'b0;
    end else begin
      done <= 1'b0;
      case (st)
        S_IDLE: begin
          if (sof) begin
            W        <= cfg_w;
            H        <= cfg_h;
            wb       <= (cfg_w + 16'd7) >> 3;
            hb       <= (cfg_h + 16'd7) >> 3;
            bx       <= 16'd0;
            by       <= 16'd0;
            blk_idx  <= 16'd0;
            gray_r   <= cfg_gray;
            roi_en_r <= cfg_roi_en;
            comp     <= 2'd0;
            pred0    <= 16'sd0;
            pred1    <= 16'sd0;
            pred2    <= 16'sd0;
            st       <= S_BLK_START;
          end
        end

        S_BLK_START: begin
          roi_flag <= roi_en_r ? mask_mem[blk_idx[11:0]] : 1'b0;
          comp     <= 2'd0;
          k        <= 7'd0;
          st       <= S_DC_HUFF;
        end

        S_DC_HUFF: begin
          if (huff_match) begin
            if (huff_sym > 8'd11) begin
              st <= S_ERR;
            end else begin
              pending_cat <= huff_sym[3:0];
              st          <= S_DC_AMP;
            end
          end else if (br_cnt >= 6'd16 || br_err) begin
            st <= S_ERR;
          end
        end

        S_DC_AMP: begin
          if (pending_cat == 4'd0 || br_cnt >= {2'b00, pending_cat}) begin
            if (comp == 2'd0)      pred0 <= dc_new;
            else if (comp == 2'd1) pred1 <= dc_new;
            else                   pred2 <= dc_new;
            k  <= 7'd1;
            st <= S_AC_HUFF;
          end else if (br_err) begin
            st <= S_ERR;
          end
        end

        S_AC_HUFF: begin
          if (huff_match) begin
            if (huff_sym == 8'h00) begin
              zero_rem    <= 7'd64 - k;
              eob_flag    <= 1'b1;
              pending_cat <= 4'd0;
              st          <= S_AC_ZFILL;
            end else if (huff_sym == 8'hF0) begin
              if (k > 7'd48) begin
                st <= S_ERR;
              end else begin
                zero_rem    <= 7'd16;
                eob_flag    <= 1'b0;
                pending_cat <= 4'd0;
                st          <= S_AC_ZFILL;
              end
            end else begin
              rlen_t = huff_sym[7:4];
              acat_t = huff_sym[3:0];
              if (acat_t == 4'd0 || acat_t > 4'd10 || (k + {3'd0, rlen_t} > 7'd63)) begin
                st <= S_ERR;
              end else begin
                pending_cat <= acat_t;
                eob_flag    <= 1'b0;
                if (rlen_t == 4'd0) begin
                  st <= S_AC_AMP;
                end else begin
                  zero_rem <= {3'd0, rlen_t};
                  st       <= S_AC_ZFILL;
                end
              end
            end
          end else if (br_cnt >= 6'd16 || br_err) begin
            st <= S_ERR;
          end
        end

        S_AC_ZFILL: begin
          k        <= k + 7'd1;
          zero_rem <= zero_rem - 7'd1;
          if (zero_rem == 7'd1) begin
            if (eob_flag || k == 7'd63)
              st <= S_IDCT_START;
            else if (pending_cat != 4'd0)
              st <= S_AC_AMP;
            else
              st <= S_AC_HUFF;
          end
        end

        S_AC_AMP: begin
          if (br_cnt >= {2'b00, pending_cat}) begin
            if (k == 7'd63) begin
              st <= S_IDCT_START;
            end else begin
              k  <= k + 7'd1;
              st <= S_AC_HUFF;
            end
          end else if (br_err) begin
            st <= S_ERR;
          end
        end

        S_IDCT_START: st <= S_IDCT_WAIT;

        S_IDCT_WAIT: begin
          if (idct_done) begin
            copy_cnt <= 7'd0;
            st       <= S_COPY_INIT;
          end
        end

        S_COPY_INIT: begin
          copy_cnt <= 7'd1;
          st       <= S_COPY_RUN;
        end

        S_COPY_RUN: begin
          dst_idx_t = copy_cnt[5:0] - 6'd1;
          if (comp == 2'd0)      ybuf[dst_idx_t]  <= idct_rd_data;
          else if (comp == 2'd1) cbbuf[dst_idx_t] <= idct_rd_data;
          else                   crbuf[dst_idx_t] <= idct_rd_data;

          if (copy_cnt == 7'd64) begin
            if (gray_r || comp == 2'd2) begin
              pc <= 6'd0;
              st <= S_EMIT_PIX;
            end else begin
              comp <= comp + 2'd1;
              k    <= 7'd0;
              st   <= S_DC_HUFF;
            end
          end else begin
            copy_cnt <= copy_cnt + 7'd1;
          end
        end

        S_EMIT_PIX: begin
          if (pix_ready) begin
            if (pc == 6'd63) begin
              if (bx + 16'd1 == wb && by + 16'd1 == hb) begin
                done <= 1'b1;
                st   <= S_IDLE;
              end else begin
                blk_idx <= blk_idx + 16'd1;
                if (bx + 16'd1 == wb) begin
                  bx <= 16'd0;
                  by <= by + 16'd1;
                end else begin
                  bx <= bx + 16'd1;
                end
                st <= S_BLK_START;
              end
            end else begin
              pc <= pc + 6'd1;
            end
          end
        end

        S_ERR: begin
          if (sof) st <= S_IDLE;
        end

        default: st <= S_IDLE;
      endcase
    end
  end
endmodule