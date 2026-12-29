`timescale 1ns/1ps
// ROI uzantili JPEG-LS (ITU-T T.87 / LOCO-I) Decoder (Verilog-2001).
// jpegls_enc.v ve Python jpegls._decode_plane ile birebir bit-dogru eslesir.
module jpegls_dec #(
  parameter MAXW  = 512,
  parameter MASKN = 4096
) (
  input  wire        clk,
  input  wire        rst,
  input  wire [15:0] cfg_w,
  input  wire [15:0] cfg_h,
  input  wire [7:0]  cfg_near_roi,
  input  wire [7:0]  cfg_near_bg,
  input  wire        cfg_roi_en,
  input  wire        mask_we,
  input  wire [11:0] mask_addr,
  input  wire        mask_data,
  input  wire        start,
  input  wire        in_valid,
  input  wire [7:0]  in_byte,
  output wire        in_ready,
  output wire        pix_valid,
  input  wire        pix_ready,
  output wire [7:0]  pix_data,
  output reg         done,
  output wire        busy
);
  localparam LIMIT = 32;

  localparam S_IDLE      = 5'd0,
             S_PARAM     = 5'd1,
             S_INIT      = 5'd2,
             S_LSTART    = 5'd3,
             S_DEC       = 5'd4,
             S_REG_PREP  = 5'd5,
             S_GOL_UNARY = 5'd6,
             S_GOL_REM   = 5'd7,
             S_REG_DONE  = 5'd8,
             S_PIX_OUT   = 5'd9,
             S_ADV       = 5'd10,
             S_LEND      = 5'd11,
             S_LSWAP     = 5'd12,
             S_SEG       = 5'd13,
             S_SEG2      = 5'd14,
             S_RINIT     = 5'd15,
             S_RBIT      = 5'd16,
             S_RREM      = 5'd17,
             S_REMIT     = 5'd18,
             S_RI_PREP   = 5'd19,
             S_RI_DONE   = 5'd20;

  reg [4:0]  st;
  reg [15:0] W, H, x, y, xr, segend, mw;
  reg [7:0]  near_roi_r, near_bg_r;
  reg        roi_eff;
  reg        pp;
  reg [7:0]  lineA [0:MAXW+1];
  reg [7:0]  lineB [0:MAXW+1];
  reg        mask_mem [0:MASKN-1];
  reg [9:0]  ic;

  // NEAR kumesi basina turetilmis parametreler (0: arka plan, 1: ROI)
  reg [8:0]  p_near  [0:1];
  reg [9:0]  p_step  [0:1];
  reg [9:0]  p_range [0:1];
  reg [3:0]  p_qbpp  [0:1];
  reg [8:0]  p_t1    [0:1];
  reg [8:0]  p_t2    [0:1];
  reg [8:0]  p_t3    [0:1];
  reg [15:0] p_a0    [0:1];
  reg [4:0]  ri_idx0, ri_idx1;

  // Baglam bellekleri (indeks {set, ctx[8:0]})
  reg [15:0]        ctxA [0:1023];
  reg signed [17:0] ctxB [0:1023];
  reg signed [7:0]  ctxC [0:1023];
  reg [7:0]         ctxN [0:1023];

  // Run interruption baglamlari (indeks {set, ritype})
  reg [15:0] riA  [0:3];
  reg [7:0]  riN  [0:3];
  reg [7:0]  riNn [0:3];

  // Run ve Golomb calisma yazmaclari
  reg        s_run;
  reg [7:0]  runval;
  reg [15:0] rem_run, rcnt;
  reg        eol_r;

  reg        gol_is_ri;
  reg        gol_esc;
  reg [3:0]  gol_k, gol_qb;
  reg [5:0]  gol_lim, gol_q;
  reg [15:0] gol_val;

  reg [9:0]  reg_ctx_ix;
  reg        reg_neg;
  reg [7:0]  reg_px;
  reg        ri_rit;
  reg [1:0]  ri_rix;
  reg        ri_neg;
  reg [7:0]  ri_px;
  reg [7:0]  out_pix;

  // Bit okuyucu
  wire [15:0] br_peek;
  wire [5:0]  br_cnt;
  reg         br_consume;
  reg  [4:0]  br_len;

  jpegls_bitreader u_br (
    .clk         (clk),
    .rst         (rst),
    .clear       (start && (st == S_IDLE)),
    .in_valid    (in_valid && (st != S_IDLE)),
    .in_byte     (in_byte),
    .in_ready    (in_ready),
    .peek_bits   (br_peek),
    .bit_count   (br_cnt),
    .consume_en  (br_consume),
    .consume_len (br_len)
  );

  // T.87 J tablosu
  function [3:0] jtab;
    input [4:0] idx;
    begin
      case (idx)
        5'd0,5'd1,5'd2,5'd3:     jtab = 4'd0;
        5'd4,5'd5,5'd6,5'd7:     jtab = 4'd1;
        5'd8,5'd9,5'd10,5'd11:   jtab = 4'd2;
        5'd12,5'd13,5'd14,5'd15: jtab = 4'd3;
        5'd16,5'd17:             jtab = 4'd4;
        5'd18,5'd19:             jtab = 4'd5;
        5'd20,5'd21:             jtab = 4'd6;
        5'd22,5'd23:             jtab = 4'd7;
        5'd24: jtab = 4'd8;  5'd25: jtab = 4'd9;  5'd26: jtab = 4'd10; 5'd27: jtab = 4'd11;
        5'd28: jtab = 4'd12; 5'd29: jtab = 4'd13; 5'd30: jtab = 4'd14;
        default: jtab = 4'd15;
      endcase
    end
  endfunction

  function integer clampf;
    input integer i; input integer j; input integer maxv;
    begin clampf = (i > maxv || i < j) ? j : i; end
  endfunction

  function integer bitlen;
    input integer v;
    integer i;
    begin
      bitlen = 0;
      for (i = 0; i < 16; i = i + 1) if ((v >> i) != 0) bitlen = i + 1;
    end
  endfunction

  function integer qgrad;
    input integer d; input integer n; input integer t1; input integer t2; input integer t3;
    begin
      if (d <= -t3)      qgrad = -4;
      else if (d <= -t2) qgrad = -3;
      else if (d <= -t1) qgrad = -2;
      else if (d < -n)   qgrad = -1;
      else if (d <= n)   qgrad = 0;
      else if (d < t1)   qgrad = 1;
      else if (d < t2)   qgrad = 2;
      else if (d < t3)   qgrad = 3;
      else               qgrad = 4;
    end
  endfunction

  function [7:0] rd_prev; input integer i; begin rd_prev = pp ? lineB[i] : lineA[i]; end endfunction
  function [7:0] rd_cur;  input integer i; begin rd_cur  = pp ? lineA[i] : lineB[i]; end endfunction

  wire [4:0] cur_ri_idx   = s_run ? ri_idx1 : ri_idx0;
  wire [3:0] cur_jbits    = jtab(cur_ri_idx);
  wire [3:0] gol_rem_bits = gol_esc ? gol_qb : gol_k;

  always @(*) begin
    br_consume = 1'b0;
    br_len     = 5'd0;
    if ((st == S_RBIT || st == S_GOL_UNARY) && br_cnt >= 6'd1) begin
      br_consume = 1'b1;
      br_len     = 5'd1;
    end else if (st == S_RREM && br_cnt >= {2'b00, cur_jbits}) begin
      br_consume = 1'b1;
      br_len     = {1'b0, cur_jbits};
    end else if (st == S_GOL_REM && br_cnt >= {2'b00, gol_rem_bits}) begin
      br_consume = 1'b1;
      br_len     = {1'b0, gol_rem_bits};
    end
  end

  assign busy      = (st != S_IDLE);
  assign pix_valid = (st == S_REMIT) || (st == S_PIX_OUT);
  assign pix_data  = (st == S_REMIT) ? runval : out_pix;

  // Gecici (blocking) degiskenler
  integer s_i, n_i, step_i, rng_i, t1_i, t2_i, t3_i, a0_i;
  integer a_i, b_i, c_i, d_i, q1, q2, q3, qi, ctx_ix, px;
  integer Nq, Aq, Bq, Cq, kk, nb, Mv, err, rx;
  integer rit, rix, temp_i, EM, mp, m;
  reg        mbit, neg_map0;
  reg [15:0] mrow, rem_v, j_step, tot_t;

  always @(posedge clk) begin
    if (mask_we) mask_mem[mask_addr] <= mask_data;

    if (rst) begin
      st      <= S_IDLE;
      done    <= 1'b0;
      x       <= 16'd0;
      y       <= 16'd0;
      pp      <= 1'b0;
      ic      <= 10'd0;
      ri_idx0 <= 5'd0;
      ri_idx1 <= 5'd0;
    end else begin
      done <= 1'b0;
      case (st)
        S_IDLE: begin
          if (start) begin
            W          <= cfg_w;
            H          <= cfg_h;
            near_roi_r <= cfg_near_roi;
            near_bg_r  <= cfg_near_bg;
            roi_eff    <= cfg_roi_en && (cfg_near_roi != cfg_near_bg);
            mw         <= (cfg_w + 16'd7) >> 3;
            st         <= S_PARAM;
          end
        end

        S_PARAM: begin
          for (s_i = 0; s_i < 2; s_i = s_i + 1) begin
            n_i    = (s_i == 0) ? near_bg_r : near_roi_r;
            step_i = 2 * n_i + 1;
            rng_i  = (255 + 2 * n_i) / step_i + 1;
            t1_i   = clampf(3 + 3 * n_i, n_i + 1, 255);
            t2_i   = clampf(7 + 5 * n_i, t1_i, 255);
            t3_i   = clampf(21 + 7 * n_i, t2_i, 255);
            a0_i   = ((rng_i + 32) / 64 > 2) ? ((rng_i + 32) / 64) : 2;

            p_near[s_i]  <= n_i[8:0];
            p_step[s_i]  <= step_i[9:0];
            p_range[s_i] <= rng_i[9:0];
            p_qbpp[s_i]  <= bitlen(rng_i - 1);
            p_t1[s_i]    <= t1_i[8:0];
            p_t2[s_i]    <= t2_i[8:0];
            p_t3[s_i]    <= t3_i[8:0];
            p_a0[s_i]    <= a0_i[15:0];
          end
          ri_idx0 <= 5'd0;
          ri_idx1 <= 5'd0;
          ic      <= 10'd0;
          st      <= S_INIT;
        end

        S_INIT: begin
          ctxA[ic] <= p_a0[ic[9]];
          ctxB[ic] <= 18'sd0;
          ctxC[ic] <= 8'sd0;
          ctxN[ic] <= 8'd1;
          if (ic <= MAXW + 1) begin
            lineA[ic] <= 8'd0;
            lineB[ic] <= 8'd0;
          end
          if (ic < 10'd4) begin
            riA[ic[1:0]]  <= p_a0[ic[1]];
            riN[ic[1:0]]  <= 8'd1;
            riNn[ic[1:0]] <= 8'd0;
          end
          ic <= ic + 10'd1;
          if (ic == 10'd1023) begin
            x  <= 16'd0;
            y  <= 16'd0;
            pp <= 1'b0;
            st <= S_LSTART;
          end
        end

        S_LSTART: begin
          if (pp) lineA[0] <= rd_prev(1);
          else    lineB[0] <= rd_prev(1);
          x  <= 16'd0;
          st <= S_DEC;
        end

        // ---------------- Mod Karari (Regular vs Run) ----------------
        S_DEC: begin
          a_i  = rd_cur(x);
          b_i  = rd_prev(x + 1);
          c_i  = rd_prev(x);
          d_i  = rd_prev(x + 2);
          mrow = (y >> 3) * mw;
          mbit = roi_eff ? mask_mem[mrow[11:0] + x[14:3]] : 1'b0;
          s_run <= mbit;
          n_i   = mbit ? near_roi_r : near_bg_r;

          if ((d_i - b_i <= n_i) && (b_i - d_i <= n_i) &&
              (b_i - c_i <= n_i) && (c_i - b_i <= n_i) &&
              (c_i - a_i <= n_i) && (a_i - c_i <= n_i))
            st <= S_SEG;
          else
            st <= S_REG_PREP;
        end

        // ---------------- Duzenli Mod (Regular) ----------------
        S_REG_PREP: begin
          a_i  = rd_cur(x);
          b_i  = rd_prev(x + 1);
          c_i  = rd_prev(x);
          d_i  = rd_prev(x + 2);
          s_i  = s_run;
          n_i  = p_near[s_i];
          t1_i = p_t1[s_i];
          t2_i = p_t2[s_i];
          t3_i = p_t3[s_i];

          q1 = qgrad(d_i - b_i, n_i, t1_i, t2_i, t3_i);
          q2 = qgrad(b_i - c_i, n_i, t1_i, t2_i, t3_i);
          q3 = qgrad(c_i - a_i, n_i, t1_i, t2_i, t3_i);
          if (q1 < 0 || (q1 == 0 && (q2 < 0 || (q2 == 0 && q3 < 0)))) begin
            reg_neg <= 1'b1;
            q1 = -q1; q2 = -q2; q3 = -q3;
          end else begin
            reg_neg <= 1'b0;
          end
          qi     = q1 * 81 + q2 * 9 + q3;
          ctx_ix = s_i * 512 + qi;

          if (c_i >= ((a_i > b_i) ? a_i : b_i))      px = (a_i < b_i) ? a_i : b_i;
          else if (c_i <= ((a_i < b_i) ? a_i : b_i)) px = (a_i > b_i) ? a_i : b_i;
          else                                       px = a_i + b_i - c_i;

          Cq = ctxC[ctx_ix];
          if (q1 < 0 || (q1 == 0 && (q2 < 0 || (q2 == 0 && q3 < 0))))
            px = px - Cq;
          else if ((d_i - b_i < -t3_i) || 1'b0)
            px = px;
          // Isareti temiz sekilde uygula (q1/q2/q3 yukarida cevrildigi icin ham reg_neg kosulu):
          px = (c_i >= ((a_i > b_i) ? a_i : b_i)) ? ((a_i < b_i) ? a_i : b_i) :
               (c_i <= ((a_i < b_i) ? a_i : b_i)) ? ((a_i > b_i) ? a_i : b_i) : (a_i + b_i - c_i);
          if (qgrad(d_i - b_i, n_i, t1_i, t2_i, t3_i) < 0 ||
              (qgrad(d_i - b_i, n_i, t1_i, t2_i, t3_i) == 0 &&
               (qgrad(b_i - c_i, n_i, t1_i, t2_i, t3_i) < 0 ||
                (qgrad(b_i - c_i, n_i, t1_i, t2_i, t3_i) == 0 &&
                 qgrad(c_i - a_i, n_i, t1_i, t2_i, t3_i) < 0))))
            px = px - Cq;
          else
            px = px + Cq;

          px = (px < 0) ? 0 : (px > 255 ? 255 : px);

          Nq = ctxN[ctx_ix];
          Aq = ctxA[ctx_ix];
          kk = 0;
          for (nb = 0; nb < 15; nb = nb + 1) if ((Nq << kk) < Aq) kk = kk + 1;

          reg_ctx_ix <= ctx_ix[9:0];
          reg_px     <= px[7:0];
          gol_is_ri  <= 1'b0;
          gol_k      <= kk[3:0];
          gol_qb     <= p_qbpp[s_i];
          gol_lim    <= LIMIT;
          gol_q      <= 6'd0;
          st         <= S_GOL_UNARY;
        end

        S_REG_DONE: begin
          s_i    = s_run;
          n_i    = p_near[s_i];
          step_i = p_step[s_i];
          rng_i  = p_range[s_i];
          Mv     = gol_val;

          Nq = ctxN[reg_ctx_ix];
          Aq = ctxA[reg_ctx_ix];
          Bq = ctxB[reg_ctx_ix];
          Cq = ctxC[reg_ctx_ix];

          if (n_i == 0 && gol_k == 4'd0 && 2 * Bq <= -Nq)
            err = (Mv & 1) ? ((Mv - 1) >> 1) : (-(Mv >> 1) - 1);
          else
            err = !(Mv & 1) ? (Mv >> 1) : (-((Mv + 1) >> 1));

          Bq = Bq + err * step_i;
          Aq = Aq + ((err < 0) ? -err : err);
          if (Nq == 64) begin
            Aq = Aq >> 1;
            Bq = Bq >>> 1;
            Nq = Nq >> 1;
          end
          Nq = Nq + 1;
          if (Bq <= -Nq) begin
            if (Cq > -128) Cq = Cq - 1;
            Bq = Bq + Nq;
            if (Bq <= -Nq) Bq = -Nq + 1;
          end else if (Bq > 0) begin
            if (Cq < 127) Cq = Cq + 1;
            Bq = Bq - Nq;
            if (Bq > 0) Bq = 0;
          end

          ctxA[reg_ctx_ix] <= Aq[15:0];
          ctxB[reg_ctx_ix] <= Bq[17:0];
          ctxC[reg_ctx_ix] <= Cq[7:0];
          ctxN[reg_ctx_ix] <= Nq[7:0];

          rx = reg_px + (reg_neg ? -(err * step_i) : (err * step_i));
          if (rx < -n_i)           rx = rx + rng_i * step_i;
          else if (rx > 255 + n_i) rx = rx - rng_i * step_i;
          rx = (rx < 0) ? 0 : (rx > 255 ? 255 : rx);

          if (pp) lineA[x + 1] <= rx[7:0];
          else    lineB[x + 1] <= rx[7:0];
          out_pix <= rx[7:0];
          x       <= x + 16'd1;
          st      <= S_PIX_OUT;
        end

        // ---------------- Ortak Golomb-Rice Cozucu ----------------
        S_GOL_UNARY: begin
          if (br_cnt >= 6'd1) begin
            if (br_peek[15] == 1'b0) begin
              gol_q <= gol_q + 6'd1;
            end else begin
              if (gol_q < (gol_lim - {2'd0, gol_qb} - 6'd1)) begin
                gol_esc <= 1'b0;
                if (gol_k == 4'd0) begin
                  gol_val <= {10'd0, gol_q};
                  st      <= gol_is_ri ? S_RI_DONE : S_REG_DONE;
                end else begin
                  st <= S_GOL_REM;
                end
              end else begin
                gol_esc <= 1'b1;
                st      <= S_GOL_REM;
              end
            end
          end
        end

        S_GOL_REM: begin
          if (br_cnt >= {2'b00, gol_rem_bits}) begin
            rem_v = br_peek >> (5'd16 - {1'b0, gol_rem_bits});
            if (gol_esc)
              gol_val <= rem_v + 16'd1;
            else
              gol_val <= ({10'd0, gol_q} << gol_k) | rem_v;
            st <= gol_is_ri ? S_RI_DONE : S_REG_DONE;
          end
        end

        // ---------------- Run Modu (ROI Siniri Destekli) ----------------
        S_SEG: begin
          if (!roi_eff) begin
            segend <= W - 16'd1;
            st     <= S_RINIT;
          end else begin
            xr <= x >> 3;
            st <= S_SEG2;
          end
        end

        S_SEG2: begin
          mrow = (y >> 3) * mw;
          if ((xr + 16'd1 < mw) && (mask_mem[mrow[11:0] + xr[11:0] + 12'd1] == s_run)) begin
            xr <= xr + 16'd1;
          end else begin
            segend <= ({xr[12:0], 3'b111} > (W - 16'd1)) ? (W - 16'd1) : {xr[12:0], 3'b111};
            st     <= S_RINIT;
          end
        end

        S_RINIT: begin
          runval  <= rd_cur(x);
          xr      <= x;
          rem_run <= segend - x + 16'd1;
          rcnt    <= 16'd0;
          eol_r   <= 1'b0;
          st      <= S_RBIT;
        end

        S_RBIT: begin
          if (br_cnt >= 6'd1) begin
            if (br_peek[15] == 1'b1) begin
              j_step = 16'd1 << cur_jbits;
              if (rem_run > j_step) begin
                rcnt    <= rcnt + j_step;
                rem_run <= rem_run - j_step;
                if (!s_run && ri_idx0 < 5'd31)     ri_idx0 <= ri_idx0 + 5'd1;
                else if (s_run && ri_idx1 < 5'd31) ri_idx1 <= ri_idx1 + 5'd1;
              end else begin
                rcnt <= rcnt + rem_run;
                if (rem_run == j_step) begin
                  if (!s_run && ri_idx0 < 5'd31)     ri_idx0 <= ri_idx0 + 5'd1;
                  else if (s_run && ri_idx1 < 5'd31) ri_idx1 <= ri_idx1 + 5'd1;
                end
                rem_run <= 16'd0;
                eol_r   <= 1'b1;
                st      <= S_REMIT;
              end
            end else begin
              if (cur_jbits == 4'd0)
                st <= (rcnt == 16'd0) ? S_RI_PREP : S_REMIT;
              else
                st <= S_RREM;
            end
          end
        end

        S_RREM: begin
          if (br_cnt >= {2'b00, cur_jbits}) begin
            rem_v = br_peek >> (5'd16 - {1'b0, cur_jbits});
            tot_t = rcnt + rem_v;
            rcnt  <= tot_t;
            st    <= (tot_t == 16'd0) ? S_RI_PREP : S_REMIT;
          end
        end

        S_REMIT: begin
          if (pix_ready) begin
            if (pp) lineA[xr + 1] <= runval;
            else    lineB[xr + 1] <= runval;
            xr   <= xr + 16'd1;
            rcnt <= rcnt - 16'd1;
            if (rcnt == 16'd1) begin
              if (eol_r) begin
                x  <= segend + 16'd1;
                st <= S_ADV;
              end else begin
                st <= S_RI_PREP;
              end
            end
          end
        end

        // ---------------- Run Interruption (Kesinti Pikseli) ----------------
        S_RI_PREP: begin
          s_i = s_run;
          n_i = p_near[s_i];
          a_i = rd_cur(xr);
          b_i = rd_prev(xr + 1);

          rit    = ((a_i - b_i <= n_i) && (b_i - a_i <= n_i)) ? 1 : 0;
          rix    = s_i * 2 + rit;
          Nq     = riN[rix];
          Aq     = riA[rix];
          temp_i = Aq + (rit ? (Nq >> 1) : 0);
          kk     = 0;
          for (nb = 0; nb < 15; nb = nb + 1) if ((Nq << kk) < temp_i) kk = kk + 1;

          ri_rit    <= rit[0];
          ri_rix    <= rix[1:0];
          ri_px     <= rit ? a_i[7:0] : b_i[7:0];
          ri_neg    <= (rit == 0 && a_i > b_i) ? 1'b1 : 1'b0;
          gol_is_ri <= 1'b1;
          gol_k     <= kk[3:0];
          gol_qb    <= p_qbpp[s_i];
          gol_lim   <= LIMIT - {2'd0, cur_jbits} - 6'd1;
          gol_q     <= 6'd0;
          st        <= S_GOL_UNARY;
        end

        S_RI_DONE: begin
          s_i    = s_run;
          n_i    = p_near[s_i];
          step_i = p_step[s_i];
          rng_i  = p_range[s_i];
          rit    = ri_rit;
          EM     = gol_val;

          Nq       = riN[ri_rix];
          Aq       = riA[ri_rix];
          nb       = riNn[ri_rix];
          mp       = (EM + rit) & 1;
          m        = (EM + rit + mp) >> 1;
          neg_map0 = (gol_k == 4'd0) && (2 * nb < Nq);

          if (mp != 0) err = neg_map0 ?  m : -m;
          else         err = neg_map0 ? -m :  m;

          if (err < 0) nb = nb + 1;
          Aq = Aq + ((EM + 1 - rit) >> 1);
          if (Nq == 64) begin
            Aq = Aq >> 1;
            Nq = Nq >> 1;
            nb = nb >> 1;
          end
          Nq = Nq + 1;

          riA[ri_rix]  <= Aq[15:0];
          riN[ri_rix]  <= Nq[7:0];
          riNn[ri_rix] <= nb[7:0];

          rx = ri_px + (ri_neg ? -(err * step_i) : (err * step_i));
          if (rx < -n_i)           rx = rx + rng_i * step_i;
          else if (rx > 255 + n_i) rx = rx - rng_i * step_i;
          rx = (rx < 0) ? 0 : (rx > 255 ? 255 : rx);

          if (pp) lineA[xr + 1] <= rx[7:0];
          else    lineB[xr + 1] <= rx[7:0];
          out_pix <= rx[7:0];
          if (!s_run && ri_idx0 > 5'd0)     ri_idx0 <= ri_idx0 - 5'd1;
          else if (s_run && ri_idx1 > 5'd0) ri_idx1 <= ri_idx1 - 5'd1;
          x  <= xr + 16'd1;
          st <= S_PIX_OUT;
        end

        // ---------------- Piksel Cikisi ve Satir Gecisi ----------------
        S_PIX_OUT: begin
          if (pix_ready) st <= S_ADV;
        end

        S_ADV: begin
          if (x >= W) st <= S_LEND;
          else        st <= S_DEC;
        end

        S_LEND: begin
          if (pp) lineA[W + 1] <= rd_cur(W);
          else    lineB[W + 1] <= rd_cur(W);
          st <= S_LSWAP;
        end

        S_LSWAP: begin
          pp <= ~pp;
          y  <= y + 16'd1;
          if (y + 16'd1 >= H) begin
            done <= 1'b1;
            st   <= S_IDLE;
          end else begin
            st <= S_LSTART;
          end
        end

        default: st <= S_IDLE;
      endcase
    end
  end
endmodule