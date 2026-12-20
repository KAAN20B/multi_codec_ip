// JPEG-LS (ITU-T T.87, LOCO-I) encoder cekirdegi: 8 bit, tek bilesen, raster piksel akisi.
//   kayipsiz + near-lossless; MED tahmin, 365 baglam, bias duzeltme, sinirli uzunluklu Golomb, run modu.
//   ROI uzantisi: 8x8 blok maskesine gore piksel NEAR'i (near_roi / near_bg), her NEAR icin ayri istatistik
//   kumesi; run modu bolge sinirinda satir sonu gibi biter. (Python: jpegls._encode_plane ile BIREBIR)
// Cikti = tarama (scan) verisi; baslik (SOI/SOF55/SOS, ROI maskesi APP15) yazilim tarafindan eklenir.
// v1: cok cevrimli, ardisik durum makinesi (piksel basina ~6-12 cevrim); satir tamponlari yazmac dizisi.
`timescale 1ns/1ps
module jpegls_enc #(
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
  input  wire        pix_valid,
  output wire        pix_ready,
  input  wire [7:0]  pix_data,
  input  wire        eoi,
  output wire        out_valid,
  output wire [7:0]  out_byte,
  output reg         done,
  output wire        busy
);
  localparam S_IDLE = 5'd0,  S_PARAM = 5'd1,  S_INIT = 5'd2,   S_LSTART = 5'd3, S_FETCH = 5'd4,  S_DEC = 5'd5,
             S_REG = 5'd6,   S_ADV = 5'd7,    S_LEND = 5'd8,   S_LSWAP = 5'd9,  S_SEG = 5'd10,   S_SEG2 = 5'd11,
             S_RINIT = 5'd12, S_RCHK = 5'd13, S_RFETCH = 5'd14, S_ROUT = 5'd15, S_RI1 = 5'd16,   S_RIEND = 5'd17,
             S_REOL = 5'd18, S_EMITW = 5'd19, S_WEOI = 5'd20,  S_FLUSH = 5'd21, S_FWAIT = 5'd22;
  localparam LIMIT = 32;

  reg [4:0]  st, ret;
  reg [15:0] W, H, x, y, xr, segend, mw;
  reg [7:0]  near_roi_r, near_bg_r;
  reg        roi_eff;
  reg [7:0]  ix;
  reg        pp;                               // 0: prev=lineA cur=lineB ; 1: tersi
  reg [7:0]  lineA [0:MAXW+1];
  reg [7:0]  lineB [0:MAXW+1];
  reg        mask_mem [0:MASKN-1];
  reg        eoi_pend;
  reg [9:0]  ic;

  // --- NEAR kumesi basina turetilmis parametreler (0: arka plan, 1: ROI)
  reg [8:0]  p_near [0:1];
  reg [9:0]  p_step [0:1];
  reg [9:0]  p_range [0:1];
  reg [3:0]  p_qbpp [0:1];
  reg [8:0]  p_t1 [0:1];
  reg [8:0]  p_t2 [0:1];
  reg [8:0]  p_t3 [0:1];
  reg [15:0] p_a0 [0:1];
  reg [4:0]  ri_idx [0:1];                      // RUNindex

  // --- baglam bellekleri (indeks {set, ctx[8:0]})
  reg [15:0]        ctxA [0:1023];
  reg signed [17:0] ctxB [0:1023];
  reg signed [7:0]  ctxC [0:1023];
  reg [7:0]         ctxN [0:1023];
  // --- run interruption baglamlari (indeks {set, ritype})
  reg [15:0] riA [0:3];
  reg [7:0]  riN [0:3];
  reg [7:0]  riNn [0:3];

  // --- run durumu
  reg        s_run;
  reg [15:0] rcnt;
  reg [7:0]  runval;
  reg        eol_r;

  reg [31:0] ew_data;
  reg [5:0]  ew_len;

  wire       pk_ready, pk_flush_done;
  assign busy      = (st != S_IDLE);
  assign pix_ready = (st == S_FETCH || st == S_RFETCH);
  wire pk_valid    = (st == S_EMITW);
  wire pk_flush    = (st == S_FLUSH);
  jpegls_bitpacker u_pk (.clk(clk), .rst(rst), .in_valid(pk_valid), .in_data(ew_data), .in_len(ew_len),
                         .in_ready(pk_ready), .flush(pk_flush), .out_valid(out_valid), .out_byte(out_byte),
                         .flush_done(pk_flush_done));

  // J tablosu (T.87 Tablo A.?)
  function [3:0] jtab;
    input [4:0] i;
    begin
      case (i)
        0,1,2,3: jtab = 0;       4,5,6,7: jtab = 1;      8,9,10,11: jtab = 2;     12,13,14,15: jtab = 3;
        16,17: jtab = 4;         18,19: jtab = 5;        20,21: jtab = 6;         22,23: jtab = 7;
        24: jtab = 8;  25: jtab = 9;  26: jtab = 10; 27: jtab = 11; 28: jtab = 12; 29: jtab = 13; 30: jtab = 14;
        default: jtab = 15;
      endcase
    end
  endfunction

  function integer clampf;                       // T.87 CLAMP(i, j, MAXVAL)
    input integer i; input integer j; input integer maxv;
    begin clampf = (i > maxv || i < j) ? j : i; end
  endfunction

  function integer bitlen;
    input integer v;
    integer i;
    begin bitlen = 0; for (i = 0; i < 16; i = i + 1) if ((v >> i) != 0) bitlen = i + 1; end
  endfunction

  function integer qgrad;                        // gradyan nicemleme (-4..4)
    input integer d; input integer n; input integer t1; input integer t2; input integer t3;
    begin
      if (d <= -t3) qgrad = -4;
      else if (d <= -t2) qgrad = -3;
      else if (d <= -t1) qgrad = -2;
      else if (d < -n) qgrad = -1;
      else if (d <= n) qgrad = 0;
      else if (d < t1) qgrad = 1;
      else if (d < t2) qgrad = 2;
      else if (d < t3) qgrad = 3;
      else qgrad = 4;
    end
  endfunction

  // ---------------- satir tamponu erisimi
  function [7:0] rd_prev; input integer i; begin rd_prev = pp ? lineB[i] : lineA[i]; end endfunction
  function [7:0] rd_cur;  input integer i; begin rd_cur  = pp ? lineA[i] : lineB[i]; end endfunction

  // ---------------- gecici (blocking) degiskenler
  integer a_i, b_i, c_i, d_i, ix_i, n_i, step_i, rng_i, qb_i, s_i;
  integer q1, q2, q3, sgn, qi, px, err, rx, kk, Mv, qv, lim_i, mag;
  integer Nq, Aq, Bq, Cq, rit, ri_k, ri_map, EM, ctx_ix, rix, temp_i, nb;
  integer t1_i, t2_i, t3_i;
  integer wlen;
  reg [31:0] wdata;
  reg        mbit;
  reg [15:0] mrow;

  always @(posedge clk) begin
    if (mask_we) mask_mem[mask_addr] <= mask_data;
    if (rst) begin
      st <= S_IDLE; done <= 0; eoi_pend <= 0; x <= 0; y <= 0; pp <= 0; ic <= 0;
    end else begin
      done <= 0;
      if (eoi) eoi_pend <= 1;
      case (st)
        // ------------------------------------------------------------ baslangic
        S_IDLE: if (start) begin
          W <= cfg_w; H <= cfg_h; near_roi_r <= cfg_near_roi; near_bg_r <= cfg_near_bg;
          roi_eff <= cfg_roi_en && (cfg_near_roi != cfg_near_bg);
          mw <= (cfg_w + 7) >> 3; eoi_pend <= 0; st <= S_PARAM;
        end
        S_PARAM: begin
          for (s_i = 0; s_i < 2; s_i = s_i + 1) begin
            n_i    = (s_i == 0) ? near_bg_r : near_roi_r;
            step_i = 2 * n_i + 1;
            rng_i  = (255 + 2 * n_i) / step_i + 1;
            t1_i   = clampf(3 + 3 * n_i, n_i + 1, 255);
            t2_i   = clampf(7 + 5 * n_i, t1_i, 255);
            t3_i   = clampf(21 + 7 * n_i, t2_i, 255);
            p_near[s_i]  <= n_i;          p_step[s_i] <= step_i;     p_range[s_i] <= rng_i;
            p_qbpp[s_i]  <= bitlen(rng_i - 1);
            p_t1[s_i] <= t1_i;            p_t2[s_i] <= t2_i;         p_t3[s_i] <= t3_i;
            p_a0[s_i]    <= (rng_i + 32) / 64 > 2 ? (rng_i + 32) / 64 : 2;
            ri_idx[s_i]  <= 0;
          end
          ic <= 0; st <= S_INIT;
        end
        S_INIT: begin                              // baglamlar + satir tamponlari sifirla
          ctxA[ic] <= p_a0[ic[9]]; ctxB[ic] <= 0; ctxC[ic] <= 0; ctxN[ic] <= 1;
          if (ic <= MAXW + 1) begin lineA[ic] <= 0; lineB[ic] <= 0; end
          if (ic < 4) begin riA[ic] <= p_a0[ic[1]]; riN[ic] <= 1; riNn[ic] <= 0; end
          ic <= ic + 1;
          if (ic == 10'd1023) begin x <= 0; y <= 0; pp <= 0; st <= S_LSTART; end
        end
        S_LSTART: begin                            // cur[0] = prev[1]
          if (pp) lineA[0] <= rd_prev(1); else lineB[0] <= rd_prev(1);
          x <= 0; st <= S_FETCH;
        end
        // ------------------------------------------------------------ piksel al / karar
        S_FETCH: if (pix_valid) begin ix <= pix_data; st <= S_DEC; end
        S_DEC: begin
          a_i = rd_cur(x); b_i = rd_prev(x + 1); c_i = rd_prev(x); d_i = rd_prev(x + 2);
          mrow = (y >> 3) * mw;
          mbit = roi_eff ? mask_mem[mrow + (x >> 3)] : 1'b0;
          s_run <= mbit;
          n_i = mbit ? near_roi_r : near_bg_r;
          if ((d_i - b_i <= n_i) && (b_i - d_i <= n_i) && (b_i - c_i <= n_i) && (c_i - b_i <= n_i) &&
              (c_i - a_i <= n_i) && (a_i - c_i <= n_i)) st <= S_SEG;
          else st <= S_REG;
        end
        // ------------------------------------------------------------ duzenli mod
        S_REG: begin
          a_i = rd_cur(x); b_i = rd_prev(x + 1); c_i = rd_prev(x); d_i = rd_prev(x + 2); ix_i = ix;
          s_i = s_run; n_i = p_near[s_i]; step_i = p_step[s_i]; rng_i = p_range[s_i]; qb_i = p_qbpp[s_i];
          t1_i = p_t1[s_i]; t2_i = p_t2[s_i]; t3_i = p_t3[s_i];
          q1 = qgrad(d_i - b_i, n_i, t1_i, t2_i, t3_i);
          q2 = qgrad(b_i - c_i, n_i, t1_i, t2_i, t3_i);
          q3 = qgrad(c_i - a_i, n_i, t1_i, t2_i, t3_i);
          if (q1 < 0 || (q1 == 0 && (q2 < 0 || (q2 == 0 && q3 < 0)))) begin
            sgn = -1; q1 = -q1; q2 = -q2; q3 = -q3;
          end else sgn = 1;
          qi = q1 * 81 + q2 * 9 + q3;
          ctx_ix = s_i * 512 + qi;
          // MED tahmin
          if (c_i >= ((a_i > b_i) ? a_i : b_i)) px = (a_i < b_i) ? a_i : b_i;
          else if (c_i <= ((a_i < b_i) ? a_i : b_i)) px = (a_i > b_i) ? a_i : b_i;
          else px = a_i + b_i - c_i;
          Cq = ctxC[ctx_ix];
          px = px + sgn * Cq;
          px = (px < 0) ? 0 : (px > 255 ? 255 : px);
          err = ix_i - px;
          if (sgn < 0) err = -err;
          if (n_i > 0) err = (err > 0) ? (err + n_i) / step_i : -((n_i - err) / step_i);
          rx = px + sgn * err * step_i;
          rx = (rx < 0) ? 0 : (rx > 255 ? 255 : rx);
          if (err < 0) err = err + rng_i;
          if (err >= (rng_i + 1) / 2) err = err - rng_i;
          Nq = ctxN[ctx_ix]; Aq = ctxA[ctx_ix]; Bq = ctxB[ctx_ix];
          kk = 0;
          for (nb = 0; nb < 15; nb = nb + 1) if ((Nq << kk) < Aq) kk = kk + 1;
          if (n_i == 0 && kk == 0 && 2 * Bq <= -Nq) Mv = (err >= 0) ? 2 * err + 1 : -2 * (err + 1);
          else Mv = (err >= 0) ? 2 * err : -2 * err - 1;
          qv = Mv >> kk;
          if (qv < LIMIT - qb_i - 1) begin
            wlen = qv + 1 + kk; wdata = (32'd1 << kk) | (Mv & ((1 << kk) - 1));
          end else begin
            wlen = LIMIT; wdata = (32'd1 << qb_i) | ((Mv - 1) & ((1 << qb_i) - 1));
          end
          ew_data <= wdata; ew_len <= wlen;
          // degiskenleri guncelle
          Bq = Bq + err * step_i; Aq = Aq + ((err < 0) ? -err : err);
          if (Nq == 64) begin Aq = Aq >> 1; Bq = Bq >>> 1; Nq = Nq >> 1; end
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
          ctxA[ctx_ix] <= Aq; ctxB[ctx_ix] <= Bq; ctxC[ctx_ix] <= Cq; ctxN[ctx_ix] <= Nq;
          if (pp) lineA[x + 1] <= rx; else lineB[x + 1] <= rx;
          x <= x + 1; ret <= S_ADV; st <= S_EMITW;
        end
        S_ADV: if (x >= W) st <= S_LEND; else st <= S_FETCH;
        // ------------------------------------------------------------ satir sonu
        S_LEND: begin                               // cur[W+1] = cur[W]
          if (pp) lineA[W + 1] <= rd_cur(W); else lineB[W + 1] <= rd_cur(W);
          st <= S_LSWAP;
        end
        S_LSWAP: begin
          pp <= ~pp; y <= y + 1;
          if (y + 1 >= H) st <= S_WEOI; else st <= S_LSTART;
        end
        // ------------------------------------------------------------ run modu
        S_SEG: begin
          if (!roi_eff) begin segend <= W - 1; st <= S_RINIT; end
          else begin
            xr <= x >> 3;                           // blok indeksi (gecici: sbx)
            st <= S_SEG2;
          end
        end
        S_SEG2: begin                               // ayni maske bitine sahip son blogu bul
          mrow = (y >> 3) * mw;
          if ((xr + 1 < mw) && (mask_mem[mrow + xr + 1] == s_run)) xr <= xr + 1;
          else begin
            segend <= (xr * 8 + 7 > W - 1) ? W - 1 : xr * 8 + 7;
            st <= S_RINIT;
          end
        end
        S_RINIT: begin
          runval <= rd_cur(x); xr <= x; rcnt <= 0; st <= S_RCHK;
        end
        S_RCHK: begin
          ix_i = ix; a_i = runval; n_i = p_near[s_run];
          if ((ix_i - a_i <= n_i) && (a_i - ix_i <= n_i)) begin
            if (pp) lineA[xr + 1] <= runval; else lineB[xr + 1] <= runval;
            rcnt <= rcnt + 1; xr <= xr + 1;
            if (xr + 1 > segend) begin eol_r <= 1; st <= S_ROUT; end
            else st <= S_RFETCH;
          end else begin eol_r <= 0; st <= S_ROUT; end
        end
        S_RFETCH: if (pix_valid) begin ix <= pix_data; st <= S_RCHK; end
        S_ROUT: begin
          ri_k = jtab(ri_idx[s_run]);
          if (rcnt >= (16'd1 << ri_k)) begin
            ew_data <= 1; ew_len <= 1; rcnt <= rcnt - (16'd1 << ri_k);
            if (ri_idx[s_run] < 31) ri_idx[s_run] <= ri_idx[s_run] + 1;
            ret <= S_ROUT; st <= S_EMITW;
          end else if (eol_r) begin
            if (rcnt > 0) begin ew_data <= 1; ew_len <= 1; rcnt <= 0; ret <= S_REOL; st <= S_EMITW; end
            else st <= S_REOL;
          end else begin
            ew_data <= {16'd0, rcnt}; ew_len <= ri_k + 1; ret <= S_RI1; st <= S_EMITW;
          end
        end
        S_REOL: begin x <= segend + 1; st <= S_ADV; end
        // run kesen piksel (run interruption)
        S_RI1: begin
          s_i = s_run; n_i = p_near[s_i]; step_i = p_step[s_i]; rng_i = p_range[s_i]; qb_i = p_qbpp[s_i];
          a_i = rd_cur(xr); b_i = rd_prev(xr + 1); ix_i = ix;
          rit = ((a_i - b_i <= n_i) && (b_i - a_i <= n_i)) ? 1 : 0;
          px  = rit ? a_i : b_i;
          sgn = (rit == 0 && a_i > b_i) ? -1 : 1;
          err = ix_i - px; if (sgn < 0) err = -err;
          if (n_i > 0) err = (err > 0) ? (err + n_i) / step_i : -((n_i - err) / step_i);
          rx = px + sgn * err * step_i;
          rx = (rx < 0) ? 0 : (rx > 255 ? 255 : rx);
          if (err < 0) err = err + rng_i;
          if (err >= (rng_i + 1) / 2) err = err - rng_i;
          rix = s_i * 2 + rit;
          Nq = riN[rix]; Aq = riA[rix]; nb = riNn[rix];
          temp_i = Aq + (rit ? (Nq >> 1) : 0);
          kk = 0;
          for (ri_k = 0; ri_k < 15; ri_k = ri_k + 1) if ((Nq << kk) < temp_i) kk = kk + 1;
          if (kk == 0 && err > 0 && 2 * nb < Nq) ri_map = 1;
          else if (err < 0 && 2 * nb >= Nq) ri_map = 1;
          else if (err < 0 && kk != 0) ri_map = 1;
          else ri_map = 0;
          mag = (err < 0) ? -err : err;
          EM = 2 * mag - rit - ri_map;
          lim_i = LIMIT - jtab(ri_idx[s_i]) - 1;
          qv = EM >> kk;
          if (qv < lim_i - qb_i - 1) begin
            wlen = qv + 1 + kk; wdata = (32'd1 << kk) | (EM & ((1 << kk) - 1));
          end else begin
            wlen = lim_i; wdata = (32'd1 << qb_i) | ((EM - 1) & ((1 << qb_i) - 1));
          end
          ew_data <= wdata; ew_len <= wlen;
          if (err < 0) nb = nb + 1;
          Aq = Aq + ((EM + 1 - rit) >> 1);
          if (Nq == 64) begin Aq = Aq >> 1; Nq = Nq >> 1; nb = nb >> 1; end
          Nq = Nq + 1;
          riA[rix] <= Aq; riN[rix] <= Nq; riNn[rix] <= nb;
          if (pp) lineA[xr + 1] <= rx; else lineB[xr + 1] <= rx;
          ret <= S_RIEND; st <= S_EMITW;
        end
        S_RIEND: begin
          if (ri_idx[s_run] > 0) ri_idx[s_run] <= ri_idx[s_run] - 1;
          x <= xr + 1; st <= S_ADV;
        end
        // ------------------------------------------------------------ yardimci: kelime gonder
        S_EMITW: if (pk_ready) st <= ret;
        // ------------------------------------------------------------ kare sonu
        S_WEOI: if (eoi_pend) st <= S_FLUSH;
        S_FLUSH: st <= S_FWAIT;
        S_FWAIT: if (pk_flush_done) begin done <= 1; st <= S_IDLE; end
        default: st <= S_IDLE;
      endcase
    end
  end
endmodule
