`timescale 1ns/1ps
module tb_dec_only;
  reg         clk = 1'b0;
  reg         rst;
  reg         codec_sel;
  reg         sof;
  reg         in_valid;
  reg  [7:0]  in_byte;
  wire        in_ready;

  reg  [15:0] cfg_w, cfg_h;
  reg         cfg_roi_en;
  reg         mask_we;
  reg  [11:0] mask_addr;
  reg         mask_data;

  reg         j_cfg_gray;
  reg         j_cfg_we;
  reg  [7:0]  j_cfg_addr;
  reg  [7:0]  j_cfg_q;
  wire        j_pix_valid;
  reg         j_pix_ready;
  wire [7:0]  j_pix_r, j_pix_g, j_pix_b;
  wire [15:0] j_pix_x, j_pix_y;
  wire        j_pix_in_bounds;
  wire        j_err;

  reg  [7:0]  l_cfg_near_roi, l_cfg_near_bg;
  wire        l_pix_valid;
  reg         l_pix_ready;
  wire [7:0]  l_pix_data;

  wire        done, busy;

  always #5 clk = ~clk; // 100 MHz

  roi_decoder_top #(
    .MAXW  (64),
    .MASKN (64)
  ) dut (
    .clk             (clk),
    .rst             (rst),
    .codec_sel       (codec_sel),
    .sof             (sof),
    .in_valid        (in_valid),
    .in_byte         (in_byte),
    .in_ready        (in_ready),
    .cfg_w           (cfg_w),
    .cfg_h           (cfg_h),
    .cfg_roi_en      (cfg_roi_en),
    .mask_we         (mask_we),
    .mask_addr       (mask_addr),
    .mask_data       (mask_data),
    .j_cfg_gray      (j_cfg_gray),
    .j_cfg_we        (j_cfg_we),
    .j_cfg_addr      (j_cfg_addr),
    .j_cfg_q         (j_cfg_q),
    .j_pix_valid     (j_pix_valid),
    .j_pix_ready     (j_pix_ready),
    .j_pix_r         (j_pix_r),
    .j_pix_g         (j_pix_g),
    .j_pix_b         (j_pix_b),
    .j_pix_x         (j_pix_x),
    .j_pix_y         (j_pix_y),
    .j_pix_in_bounds (j_pix_in_bounds),
    .j_err           (j_err),
    .l_cfg_near_roi  (l_cfg_near_roi),
    .l_cfg_near_bg   (l_cfg_near_bg),
    .l_pix_valid     (l_pix_valid),
    .l_pix_ready     (l_pix_ready),
    .l_pix_data      (l_pix_data),
    .done            (done),
    .busy            (busy)
  );

  reg [7:0] jpeg_vec [0:4];
  reg [7:0] ls_vec   [0:2];

  integer i, idx, pix_cnt, err_cnt, cyc;
  reg     take_byte, got_done;

  initial begin
    $dumpfile("wave_dec.fst");
    $dumpvars(0, tb_dec_only);

    // Test 1 vektoru: Y=+36, Cb=-16, Cr=+16 (Q=16 -> Y=200, Cb=96, Cr=160 -> R=245, G=188, B=143)
    jpeg_vec[0] = 8'hE9;
    jpeg_vec[1] = 8'h2B;
    jpeg_vec[2] = 8'hCF;
    jpeg_vec[3] = 8'h3D;
    jpeg_vec[4] = 8'h03;

    // Test 2 vektoru: 8x8 tum pikseller=0 (17 adet '1' biti -> 0xFF + 7-bit 0x7F + 0xC0)
    ls_vec[0] = 8'hFF;
    ls_vec[1] = 8'h7F;
    ls_vec[2] = 8'hC0;

    // Baslangic / Reset
    rst            = 1'b1;
    codec_sel      = 1'b0;
    sof            = 1'b0;
    in_valid       = 1'b0;
    in_byte        = 8'd0;
    cfg_w          = 16'd8;
    cfg_h          = 16'd8;
    cfg_roi_en     = 1'b1;
    mask_we        = 1'b0;
    mask_addr      = 12'd0;
    mask_data      = 1'b0;
    j_cfg_gray     = 1'b0;
    j_cfg_we       = 1'b0;
    j_cfg_addr     = 8'd0;
    j_cfg_q        = 8'd1;
    j_pix_ready    = 1'b1;
    l_cfg_near_roi = 8'd0;
    l_cfg_near_bg  = 8'd0;
    l_pix_ready    = 1'b1;

    repeat (4) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;

    // =========================================================================
    // TEST 1: ROI-JPEG (codec_sel = 0)
    // =========================================================================
    // Q tablolarini yukle: roi=0 -> Q=1, roi=1 -> Q=16
    for (i = 0; i < 256; i = i + 1) begin
      @(negedge clk);
      j_cfg_we   = 1'b1;
      j_cfg_addr = i[7:0];
      j_cfg_q    = i[7] ? 8'd16 : 8'd1;
      @(posedge clk);
    end
    @(negedge clk);
    j_cfg_we = 1'b0;

    // Blok 0 icin ROI maskesi = 1
    mask_we   = 1'b1;
    mask_addr = 12'd0;
    mask_data = 1'b1;
    @(posedge clk);
    @(negedge clk);
    mask_we = 1'b0;

    // Kareyi baslat
    sof = 1'b1;
    @(posedge clk);

    idx      = 0;
    pix_cnt  = 0;
    err_cnt  = 0;
    cyc      = 0;
    got_done = 1'b0;

    while (!got_done && !j_err && cyc < 5000) begin
      @(negedge clk);
      sof      = 1'b0;
      in_valid = (idx < 5);
      in_byte  = (idx < 5) ? jpeg_vec[idx] : 8'd0;
      #1;
      take_byte = in_valid && in_ready;

      if (j_pix_valid && j_pix_ready) begin
        if (j_pix_r !== 8'd245 || j_pix_g !== 8'd188 || j_pix_b !== 8'd143 || !j_pix_in_bounds) begin
          $display("[JPEG HATA] pix(%0d,%0d): R=%0d G=%0d B=%0d (beklenen 245,188,143)",
                   j_pix_x, j_pix_y, j_pix_r, j_pix_g, j_pix_b);
          err_cnt = err_cnt + 1;
        end
        pix_cnt = pix_cnt + 1;
      end

      @(posedge clk);
      #1;
      if (done) got_done = 1'b1;
      if (take_byte) idx = idx + 1;
      cyc = cyc + 1;
    end

    @(negedge clk);
    in_valid = 1'b0;

    if (j_err || !got_done || pix_cnt != 64 || err_cnt != 0) begin
      $display("[TEST 1 - ROI-JPEG] FAIL! done=%0d err=%0d pix=%0d mismatch=%0d cyc=%0d",
               got_done, j_err, pix_cnt, err_cnt, cyc);
      $finish;
    end else begin
      $display("[TEST 1 - ROI-JPEG] PASS! 64 piksel (245,188,143) dogrulandi (%0d cevrim).", cyc);
    end

    repeat (5) @(posedge clk);

    // =========================================================================
    // TEST 2: JPEG-LS (codec_sel = 1, 8x8 kayipsiz + 0xFF 7-bit unstuffing)
    // =========================================================================
    @(negedge clk);
    codec_sel      = 1'b1;
    cfg_w          = 16'd8;
    cfg_h          = 16'd8;
    cfg_roi_en     = 1'b0;
    l_cfg_near_roi = 8'd0;
    l_cfg_near_bg  = 8'd0;
    sof            = 1'b1;
    @(posedge clk);

    idx      = 0;
    pix_cnt  = 0;
    err_cnt  = 0;
    cyc      = 0;
    got_done = 1'b0;

    while (!got_done && cyc < 5000) begin
      @(negedge clk);
      sof      = 1'b0;
      in_valid = (idx < 3);
      in_byte  = (idx < 3) ? ls_vec[idx] : 8'd0;
      #1;
      take_byte = in_valid && in_ready;

      if (l_pix_valid && l_pix_ready) begin
        if (l_pix_data !== 8'd0) begin
          $display("[JPEGLS HATA] pix #%0d = %0d (beklenen 0)", pix_cnt, l_pix_data);
          err_cnt = err_cnt + 1;
        end
        pix_cnt = pix_cnt + 1;
      end

      @(posedge clk);
      #1;
      if (done) got_done = 1'b1;
      if (take_byte) idx = idx + 1;
      cyc = cyc + 1;
    end

    @(negedge clk);
    in_valid = 1'b0;

    if (!got_done || pix_cnt != 64 || err_cnt != 0) begin
      $display("[TEST 2 - JPEG-LS] FAIL! done=%0d pix=%0d mismatch=%0d cyc=%0d",
               got_done, pix_cnt, err_cnt, cyc);
      $finish;
    end else begin
      $display("[TEST 2 - JPEG-LS] PASS! 64 piksel (0) dogrulandi (%0d cevrim).", cyc);
    end

    repeat (5) @(posedge clk);
    $display("TUM DECODER TESTLERI BASARILI.");
    $finish;
  end
endmodule