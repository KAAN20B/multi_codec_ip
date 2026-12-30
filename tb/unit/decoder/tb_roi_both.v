`timescale 1ns/1ps
module tb_roi_both;
  localparam MAX_SCAN = 262144;
  localparam MAX_PIX  = 131072;
  localparam MAX_MASK = 4096;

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

  always #5 clk = ~clk;

  roi_decoder_top #(
    .MAXW  (512),
    .MASKN (MAX_MASK)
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

  reg [31:0] meta       [0:7];
  reg [7:0]  qt_mem     [0:255];
  reg        mask_buf   [0:MAX_MASK-1];
  reg [7:0]  jpeg_scan  [0:MAX_SCAN-1];
  reg [7:0]  ls0_scan   [0:MAX_SCAN-1];
  reg [7:0]  ls0_ref    [0:MAX_PIX-1];
  reg [7:0]  lsr_scan   [0:MAX_SCAN-1];
  reg [7:0]  lsr_ref    [0:MAX_PIX-1];
  reg [7:0]  fb_rgb     [0:MAX_PIX*3-1];
  reg [7:0]  fb_lsr     [0:MAX_PIX-1];

  integer img_w, img_h, mask_len, jpeg_len, ls0_len, lsr_len, near_roi, near_bg;
  integer i, idx, pix_cnt, err_cnt, pidx, fd;
  longint cyc;
  reg     take_byte, got_done;

  initial begin
    $readmemh("roi_meta.hex", meta);
    img_w    = meta[0];
    img_h    = meta[1];
    mask_len = meta[2];
    jpeg_len = meta[3];
    ls0_len  = meta[4];
    lsr_len  = meta[5];
    near_roi = meta[6];
    near_bg  = meta[7];

    $readmemh("roi_qt.hex",        qt_mem,    0, 255);
    $readmemh("roi_mask.hex",      mask_buf,  0, mask_len - 1);
    $readmemh("roi_jpeg_scan.hex", jpeg_scan, 0, jpeg_len - 1);
    $readmemh("ls0_scan.hex",      ls0_scan,  0, ls0_len  - 1);
    $readmemh("ls0_ref.hex",       ls0_ref,   0, img_w * img_h - 1);
    $readmemh("lsr_scan.hex",      lsr_scan,  0, lsr_len  - 1);
    $readmemh("lsr_ref.hex",       lsr_ref,   0, img_w * img_h - 1);

    rst            = 1'b1;
    codec_sel      = 1'b0;
    sof            = 1'b0;
    in_valid       = 1'b0;
    in_byte        = 8'd0;
    cfg_w          = img_w[15:0];
    cfg_h          = img_h[15:0];
    cfg_roi_en     = 1'b1;
    mask_we        = 1'b0;
    mask_addr      = 12'd0;
    mask_data      = 1'b0;
    j_cfg_gray     = 1'b0;
    j_cfg_we       = 1'b0;
    j_cfg_addr     = 8'd0;
    j_cfg_q        = 8'd1;
    j_pix_ready    = 1'b1;
    l_cfg_near_roi = near_roi[7:0];
    l_cfg_near_bg  = near_bg[7:0];
    l_pix_ready    = 1'b1;

    repeat (4) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;

    // Q tablolarini (4 tablo: BG Y/C + ROI Y/C) ve ROI maskesini yukle
    for (i = 0; i < 256; i = i + 1) begin
      @(negedge clk);
      j_cfg_we   = 1'b1;
      j_cfg_addr = i[7:0];
      j_cfg_q    = qt_mem[i];
      @(posedge clk);
    end
    @(negedge clk);
    j_cfg_we = 1'b0;

    for (i = 0; i < mask_len; i = i + 1) begin
      @(negedge clk);
      mask_we   = 1'b1;
      mask_addr = i[11:0];
      mask_data = mask_buf[i];
      @(posedge clk);
    end
    @(negedge clk);
    mask_we = 1'b0;

    // =========================================================================
    // TEST 1: ROI-JPEG (codec_sel = 0, roi_en = 1)
    // =========================================================================
    codec_sel  = 1'b0;
    cfg_roi_en = 1'b1;
    sof        = 1'b1;
    @(posedge clk);

    idx = 0; pix_cnt = 0; cyc = 0; got_done = 1'b0;
    while (!got_done && !j_err && cyc < 20000000) begin
      @(negedge clk);
      sof      = 1'b0;
      in_valid = (idx < jpeg_len);
      in_byte  = (idx < jpeg_len) ? jpeg_scan[idx] : 8'd0;
      #1;
      take_byte = in_valid && in_ready;

      if (j_pix_valid && j_pix_ready && j_pix_in_bounds) begin
        pidx = (j_pix_y * img_w + j_pix_x) * 3;
        fb_rgb[pidx + 0] = j_pix_r;
        fb_rgb[pidx + 1] = j_pix_g;
        fb_rgb[pidx + 2] = j_pix_b;
        pix_cnt = pix_cnt + 1;
      end

      @(posedge clk);
      #1;
      if (done) got_done = 1'b1;
      if (take_byte) idx = idx + 1;
      cyc = cyc + 1;
    end
    @(negedge clk); in_valid = 1'b0;

    if (j_err || !got_done || pix_cnt != img_w * img_h) begin
      $display("[TEST 1 - ROI-JPEG] FAIL! done=%0d err=%0d pix=%0d bayt=%0d/%0d",
               got_done, j_err, pix_cnt, idx, jpeg_len);
      $finish;
    end
    $display("[TEST 1 - ROI-JPEG] PASS! %0d piksel, %0d/%0d bayt, %0d cevrim.",
             pix_cnt, idx, jpeg_len, cyc);

    fd = $fopen("hw_roi_jpeg.ppm", "wb");
    $fwrite(fd, "P6\n%0d %0d\n255\n", img_w, img_h);
    for (i = 0; i < img_w * img_h * 3; i = i + 1) $fwrite(fd, "%c", fb_rgb[i]);
    $fclose(fd);

    repeat (5) @(posedge clk);

    // =========================================================================
    // TEST 2: JPEG-LS KAYIPSIZ (codec_sel = 1, roi_en = 0, near = 0)
    // =========================================================================
    @(negedge clk);
    codec_sel      = 1'b1;
    cfg_roi_en     = 1'b0;
    l_cfg_near_roi = 8'd0;
    l_cfg_near_bg  = 8'd0;
    sof            = 1'b1;
    @(posedge clk);

    idx = 0; pix_cnt = 0; err_cnt = 0; cyc = 0; got_done = 1'b0;
    while (!got_done && cyc < 20000000) begin
      @(negedge clk);
      sof      = 1'b0;
      in_valid = (idx < ls0_len);
      in_byte  = (idx < ls0_len) ? ls0_scan[idx] : 8'd0;
      #1;
      take_byte = in_valid && in_ready;

      if (l_pix_valid && l_pix_ready) begin
        if (l_pix_data !== ls0_ref[pix_cnt]) begin
          if (err_cnt < 5)
            $display("  [LS0 MISMATCH] pix #%0d: hw=%0d ref=%0d", pix_cnt, l_pix_data, ls0_ref[pix_cnt]);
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
    @(negedge clk); in_valid = 1'b0;

    if (!got_done || pix_cnt != img_w * img_h || err_cnt != 0) begin
      $display("[TEST 2 - JPEG-LS KAYIPSIZ] FAIL! done=%0d pix=%0d mismatch=%0d",
               got_done, pix_cnt, err_cnt);
      $finish;
    end
    $display("[TEST 2 - JPEG-LS KAYIPSIZ] PASS! %0d piksel BIT-EXACT (0 hata), %0d cevrim.",
             pix_cnt, cyc);

    repeat (5) @(posedge clk);

    // =========================================================================
    // TEST 3: ROI-JPEG-LS NEAR-LOSSLESS (codec_sel = 1, roi_en = 1, near=0/4)
    // =========================================================================
    @(negedge clk);
    codec_sel      = 1'b1;
    cfg_roi_en     = 1'b1;
    l_cfg_near_roi = near_roi[7:0];
    l_cfg_near_bg  = near_bg[7:0];
    sof            = 1'b1;
    @(posedge clk);

    idx = 0; pix_cnt = 0; err_cnt = 0; cyc = 0; got_done = 1'b0;
    while (!got_done && cyc < 20000000) begin
      @(negedge clk);
      sof      = 1'b0;
      in_valid = (idx < lsr_len);
      in_byte  = (idx < lsr_len) ? lsr_scan[idx] : 8'd0;
      #1;
      take_byte = in_valid && in_ready;

      if (l_pix_valid && l_pix_ready) begin
        fb_lsr[pix_cnt] = l_pix_data;
        if (l_pix_data !== lsr_ref[pix_cnt]) begin
          if (err_cnt < 5)
            $display("  [LSR MISMATCH] pix #%0d: hw=%0d ref=%0d", pix_cnt, l_pix_data, lsr_ref[pix_cnt]);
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
    @(negedge clk); in_valid = 1'b0;

    if (!got_done || pix_cnt != img_w * img_h || err_cnt != 0) begin
      $display("[TEST 3 - ROI-JPEG-LS] FAIL! done=%0d pix=%0d mismatch=%0d",
               got_done, pix_cnt, err_cnt);
      $finish;
    end
    $display("[TEST 3 - ROI-JPEG-LS] PASS! %0d piksel BIT-EXACT (0 hata), %0d cevrim.",
             pix_cnt, cyc);

    fd = $fopen("hw_roi_ls.pgm", "wb");
    $fwrite(fd, "P5\n%0d %0d\n255\n", img_w, img_h);
    for (i = 0; i < img_w * img_h; i = i + 1) $fwrite(fd, "%c", fb_lsr[i]);
    $fclose(fd);

    $display("TUM GERCEK GORUNTU ROI-JPEG + ROI-JPEG-LS TESTLERI BASARILI.");
    $finish;
  end
endmodule