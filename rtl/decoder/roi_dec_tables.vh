// Zigzag indeksi -> 8x8 raster indeksi (quant.py ZIGZAG)
function [5:0] dec_zz_pos;
  input [5:0] k;
  begin
    case (k)
      6'd0:  dec_zz_pos = 6'd0;   6'd1:  dec_zz_pos = 6'd1;   6'd2:  dec_zz_pos = 6'd8;   6'd3:  dec_zz_pos = 6'd16;
      6'd4:  dec_zz_pos = 6'd9;   6'd5:  dec_zz_pos = 6'd2;   6'd6:  dec_zz_pos = 6'd3;   6'd7:  dec_zz_pos = 6'd10;
      6'd8:  dec_zz_pos = 6'd17;  6'd9:  dec_zz_pos = 6'd24;  6'd10: dec_zz_pos = 6'd32;  6'd11: dec_zz_pos = 6'd25;
      6'd12: dec_zz_pos = 6'd18;  6'd13: dec_zz_pos = 6'd11;  6'd14: dec_zz_pos = 6'd4;   6'd15: dec_zz_pos = 6'd5;
      6'd16: dec_zz_pos = 6'd12;  6'd17: dec_zz_pos = 6'd19;  6'd18: dec_zz_pos = 6'd26;  6'd19: dec_zz_pos = 6'd33;
      6'd20: dec_zz_pos = 6'd40;  6'd21: dec_zz_pos = 6'd48;  6'd22: dec_zz_pos = 6'd41;  6'd23: dec_zz_pos = 6'd34;
      6'd24: dec_zz_pos = 6'd27;  6'd25: dec_zz_pos = 6'd20;  6'd26: dec_zz_pos = 6'd13;  6'd27: dec_zz_pos = 6'd6;
      6'd28: dec_zz_pos = 6'd7;   6'd29: dec_zz_pos = 6'd14;  6'd30: dec_zz_pos = 6'd21;  6'd31: dec_zz_pos = 6'd28;
      6'd32: dec_zz_pos = 6'd35;  6'd33: dec_zz_pos = 6'd42;  6'd34: dec_zz_pos = 6'd49;  6'd35: dec_zz_pos = 6'd56;
      6'd36: dec_zz_pos = 6'd57;  6'd37: dec_zz_pos = 6'd50;  6'd38: dec_zz_pos = 6'd43;  6'd39: dec_zz_pos = 6'd36;
      6'd40: dec_zz_pos = 6'd29;  6'd41: dec_zz_pos = 6'd22;  6'd42: dec_zz_pos = 6'd15;  6'd43: dec_zz_pos = 6'd23;
      6'd44: dec_zz_pos = 6'd30;  6'd45: dec_zz_pos = 6'd37;  6'd46: dec_zz_pos = 6'd44;  6'd47: dec_zz_pos = 6'd51;
      6'd48: dec_zz_pos = 6'd58;  6'd49: dec_zz_pos = 6'd59;  6'd50: dec_zz_pos = 6'd52;  6'd51: dec_zz_pos = 6'd45;
      6'd52: dec_zz_pos = 6'd38;  6'd53: dec_zz_pos = 6'd31;  6'd54: dec_zz_pos = 6'd39;  6'd55: dec_zz_pos = 6'd46;
      6'd56: dec_zz_pos = 6'd53;  6'd57: dec_zz_pos = 6'd60;  6'd58: dec_zz_pos = 6'd61;  6'd59: dec_zz_pos = 6'd54;
      6'd60: dec_zz_pos = 6'd47;  6'd61: dec_zz_pos = 6'd55;  6'd62: dec_zz_pos = 6'd62;  6'd63: dec_zz_pos = 6'd63;
    endcase
  end
endfunction

// Q14 DCT/IDCT kosinus matrisi: round(C * 2^14) (dct.py CQ ile birebir)
function signed [15:0] dec_dct_cq;
  input [2:0] k;
  input [2:0] n;
  begin
    case (k)
      3'd0: dec_dct_cq = 16'sd5793;
      3'd1: case (n)
        3'd0: dec_dct_cq =  16'sd8035; 3'd1: dec_dct_cq =  16'sd6811;
        3'd2: dec_dct_cq =  16'sd4551; 3'd3: dec_dct_cq =  16'sd1598;
        3'd4: dec_dct_cq = -16'sd1598; 3'd5: dec_dct_cq = -16'sd4551;
        3'd6: dec_dct_cq = -16'sd6811; 3'd7: dec_dct_cq = -16'sd8035;
      endcase
      3'd2: case (n)
        3'd0: dec_dct_cq =  16'sd7568; 3'd1: dec_dct_cq =  16'sd3135;
        3'd2: dec_dct_cq = -16'sd3135; 3'd3: dec_dct_cq = -16'sd7568;
        3'd4: dec_dct_cq = -16'sd7568; 3'd5: dec_dct_cq = -16'sd3135;
        3'd6: dec_dct_cq =  16'sd3135; 3'd7: dec_dct_cq =  16'sd7568;
      endcase
      3'd3: case (n)
        3'd0: dec_dct_cq =  16'sd6811; 3'd1: dec_dct_cq = -16'sd1598;
        3'd2: dec_dct_cq = -16'sd8035; 3'd3: dec_dct_cq = -16'sd4551;
        3'd4: dec_dct_cq =  16'sd4551; 3'd5: dec_dct_cq =  16'sd8035;
        3'd6: dec_dct_cq =  16'sd1598; 3'd7: dec_dct_cq = -16'sd6811;
      endcase
      3'd4: case (n)
        3'd0: dec_dct_cq =  16'sd5793; 3'd1: dec_dct_cq = -16'sd5793;
        3'd2: dec_dct_cq = -16'sd5793; 3'd3: dec_dct_cq =  16'sd5793;
        3'd4: dec_dct_cq =  16'sd5793; 3'd5: dec_dct_cq = -16'sd5793;
        3'd6: dec_dct_cq = -16'sd5793; 3'd7: dec_dct_cq =  16'sd5793;
      endcase
      3'd5: case (n)
        3'd0: dec_dct_cq =  16'sd4551; 3'd1: dec_dct_cq = -16'sd8035;
        3'd2: dec_dct_cq =  16'sd1598; 3'd3: dec_dct_cq =  16'sd6811;
        3'd4: dec_dct_cq = -16'sd6811; 3'd5: dec_dct_cq = -16'sd1598;
        3'd6: dec_dct_cq =  16'sd8035; 3'd7: dec_dct_cq = -16'sd4551;
      endcase
      3'd6: case (n)
        3'd0: dec_dct_cq =  16'sd3135; 3'd1: dec_dct_cq = -16'sd7568;
        3'd2: dec_dct_cq =  16'sd7568; 3'd3: dec_dct_cq = -16'sd3135;
        3'd4: dec_dct_cq = -16'sd3135; 3'd5: dec_dct_cq =  16'sd7568;
        3'd6: dec_dct_cq = -16'sd7568; 3'd7: dec_dct_cq =  16'sd3135;
      endcase
      3'd7: case (n)
        3'd0: dec_dct_cq =  16'sd1598; 3'd1: dec_dct_cq = -16'sd4551;
        3'd2: dec_dct_cq =  16'sd6811; 3'd3: dec_dct_cq = -16'sd8035;
        3'd4: dec_dct_cq =  16'sd8035; 3'd5: dec_dct_cq = -16'sd6811;
        3'd6: dec_dct_cq =  16'sd4551; 3'd7: dec_dct_cq = -16'sd1598;
      endcase
    endcase
  end
endfunction

// Kanonik Huffman aralik bilgisi: {valid(1), min(16), max(16), first(8)} = 41 bit
function [40:0] huff_range_info;
  input       is_ac;
  input       is_chroma;
  input [3:0] w;
  begin
    huff_range_info = 41'd0;
    case ({is_ac, is_chroma})
      2'b00: case (w) // DC Luma
        4'd1:  huff_range_info = {1'b1, 16'd0,     16'd0,     8'd0};
        4'd2:  huff_range_info = {1'b1, 16'd2,     16'd6,     8'd1};
        4'd3:  huff_range_info = {1'b1, 16'd14,    16'd14,    8'd6};
        4'd4:  huff_range_info = {1'b1, 16'd30,    16'd30,    8'd7};
        4'd5:  huff_range_info = {1'b1, 16'd62,    16'd62,    8'd8};
        4'd6:  huff_range_info = {1'b1, 16'd126,   16'd126,   8'd9};
        4'd7:  huff_range_info = {1'b1, 16'd254,   16'd254,   8'd10};
        4'd8:  huff_range_info = {1'b1, 16'd510,   16'd510,   8'd11};
        default: huff_range_info = 41'd0;
      endcase
      2'b01: case (w) // DC Chroma
        4'd1:  huff_range_info = {1'b1, 16'd0,     16'd2,     8'd0};
        4'd2:  huff_range_info = {1'b1, 16'd6,     16'd6,     8'd3};
        4'd3:  huff_range_info = {1'b1, 16'd14,    16'd14,    8'd4};
        4'd4:  huff_range_info = {1'b1, 16'd30,    16'd30,    8'd5};
        4'd5:  huff_range_info = {1'b1, 16'd62,    16'd62,    8'd6};
        4'd6:  huff_range_info = {1'b1, 16'd126,   16'd126,   8'd7};
        4'd7:  huff_range_info = {1'b1, 16'd254,   16'd254,   8'd8};
        4'd8:  huff_range_info = {1'b1, 16'd510,   16'd510,   8'd9};
        4'd9:  huff_range_info = {1'b1, 16'd1022,  16'd1022,  8'd10};
        4'd10: huff_range_info = {1'b1, 16'd2046,  16'd2046,  8'd11};
        default: huff_range_info = 41'd0;
      endcase
      2'b10: case (w) // AC Luma
        4'd1:  huff_range_info = {1'b1, 16'd0,     16'd1,     8'd0};
        4'd2:  huff_range_info = {1'b1, 16'd4,     16'd4,     8'd2};
        4'd3:  huff_range_info = {1'b1, 16'd10,    16'd12,    8'd3};
        4'd4:  huff_range_info = {1'b1, 16'd26,    16'd28,    8'd6};
        4'd5:  huff_range_info = {1'b1, 16'd58,    16'd59,    8'd9};
        4'd6:  huff_range_info = {1'b1, 16'd120,   16'd123,   8'd11};
        4'd7:  huff_range_info = {1'b1, 16'd248,   16'd250,   8'd15};
        4'd8:  huff_range_info = {1'b1, 16'd502,   16'd506,   8'd18};
        4'd9:  huff_range_info = {1'b1, 16'd1014,  16'd1018,  8'd23};
        4'd10: huff_range_info = {1'b1, 16'd2038,  16'd2041,  8'd28};
        4'd11: huff_range_info = {1'b1, 16'd4084,  16'd4087,  8'd32};
        4'd14: huff_range_info = {1'b1, 16'd32704, 16'd32704, 8'd36};
        4'd15: huff_range_info = {1'b1, 16'd65410, 16'd65534, 8'd37};
        default: huff_range_info = 41'd0;
      endcase
      2'b11: case (w) // AC Chroma
        4'd1:  huff_range_info = {1'b1, 16'd0,     16'd1,     8'd0};
        4'd2:  huff_range_info = {1'b1, 16'd4,     16'd4,     8'd2};
        4'd3:  huff_range_info = {1'b1, 16'd10,    16'd11,    8'd3};
        4'd4:  huff_range_info = {1'b1, 16'd24,    16'd27,    8'd5};
        4'd5:  huff_range_info = {1'b1, 16'd56,    16'd59,    8'd9};
        4'd6:  huff_range_info = {1'b1, 16'd120,   16'd122,   8'd13};
        4'd7:  huff_range_info = {1'b1, 16'd246,   16'd249,   8'd16};
        4'd8:  huff_range_info = {1'b1, 16'd500,   16'd506,   8'd20};
        4'd9:  huff_range_info = {1'b1, 16'd1014,  16'd1018,  8'd27};
        4'd10: huff_range_info = {1'b1, 16'd2038,  16'd2041,  8'd32};
        4'd11: huff_range_info = {1'b1, 16'd4084,  16'd4087,  8'd36};
        4'd13: huff_range_info = {1'b1, 16'd16352, 16'd16352, 8'd40};
        4'd14: huff_range_info = {1'b1, 16'd32706, 16'd32707, 8'd41};
        4'd15: huff_range_info = {1'b1, 16'd65416, 16'd65534, 8'd43};
        default: huff_range_info = 41'd0;
      endcase
    endcase
  end
endfunction

// AC Luma sembol tablosu (162 sembol)
function [7:0] ac0_sym;
  input [7:0] idx;
  begin
    case (idx)
      8'd0:   ac0_sym = 8'd1;   8'd1:   ac0_sym = 8'd2;   8'd2:   ac0_sym = 8'd3;   8'd3:   ac0_sym = 8'd0;
      8'd4:   ac0_sym = 8'd4;   8'd5:   ac0_sym = 8'd17;  8'd6:   ac0_sym = 8'd5;   8'd7:   ac0_sym = 8'd18;
      8'd8:   ac0_sym = 8'd33;  8'd9:   ac0_sym = 8'd49;  8'd10:  ac0_sym = 8'd65;  8'd11:  ac0_sym = 8'd6;
      8'd12:  ac0_sym = 8'd19;  8'd13:  ac0_sym = 8'd81;  8'd14:  ac0_sym = 8'd97;  8'd15:  ac0_sym = 8'd7;
      8'd16:  ac0_sym = 8'd34;  8'd17:  ac0_sym = 8'd113; 8'd18:  ac0_sym = 8'd20;  8'd19:  ac0_sym = 8'd50;
      8'd20:  ac0_sym = 8'd129; 8'd21:  ac0_sym = 8'd145; 8'd22:  ac0_sym = 8'd161; 8'd23:  ac0_sym = 8'd8;
      8'd24:  ac0_sym = 8'd35;  8'd25:  ac0_sym = 8'd66;  8'd26:  ac0_sym = 8'd177; 8'd27:  ac0_sym = 8'd193;
      8'd28:  ac0_sym = 8'd21;  8'd29:  ac0_sym = 8'd82;  8'd30:  ac0_sym = 8'd209; 8'd31:  ac0_sym = 8'd240;
      8'd32:  ac0_sym = 8'd36;  8'd33:  ac0_sym = 8'd51;  8'd34:  ac0_sym = 8'd98;  8'd35:  ac0_sym = 8'd114;
      8'd36:  ac0_sym = 8'd130; 8'd37:  ac0_sym = 8'd9;   8'd38:  ac0_sym = 8'd10;  8'd39:  ac0_sym = 8'd22;
      8'd40:  ac0_sym = 8'd23;  8'd41:  ac0_sym = 8'd24;  8'd42:  ac0_sym = 8'd25;  8'd43:  ac0_sym = 8'd26;
      8'd44:  ac0_sym = 8'd37;  8'd45:  ac0_sym = 8'd38;  8'd46:  ac0_sym = 8'd39;  8'd47:  ac0_sym = 8'd40;
      8'd48:  ac0_sym = 8'd41;  8'd49:  ac0_sym = 8'd42;  8'd50:  ac0_sym = 8'd52;  8'd51:  ac0_sym = 8'd53;
      8'd52:  ac0_sym = 8'd54;  8'd53:  ac0_sym = 8'd55;  8'd54:  ac0_sym = 8'd56;  8'd55:  ac0_sym = 8'd57;
      8'd56:  ac0_sym = 8'd58;  8'd57:  ac0_sym = 8'd67;  8'd58:  ac0_sym = 8'd68;  8'd59:  ac0_sym = 8'd69;
      8'd60:  ac0_sym = 8'd70;  8'd61:  ac0_sym = 8'd71;  8'd62:  ac0_sym = 8'd72;  8'd63:  ac0_sym = 8'd73;
      8'd64:  ac0_sym = 8'd74;  8'd65:  ac0_sym = 8'd83;  8'd66:  ac0_sym = 8'd84;  8'd67:  ac0_sym = 8'd85;
      8'd68:  ac0_sym = 8'd86;  8'd69:  ac0_sym = 8'd87;  8'd70:  ac0_sym = 8'd88;  8'd71:  ac0_sym = 8'd89;
      8'd72:  ac0_sym = 8'd90;  8'd73:  ac0_sym = 8'd99;  8'd74:  ac0_sym = 8'd100; 8'd75:  ac0_sym = 8'd101;
      8'd76:  ac0_sym = 8'd102; 8'd77:  ac0_sym = 8'd103; 8'd78:  ac0_sym = 8'd104; 8'd79:  ac0_sym = 8'd105;
      8'd80:  ac0_sym = 8'd106; 8'd81:  ac0_sym = 8'd115; 8'd82:  ac0_sym = 8'd116; 8'd83:  ac0_sym = 8'd117;
      8'd84:  ac0_sym = 8'd118; 8'd85:  ac0_sym = 8'd119; 8'd86:  ac0_sym = 8'd120; 8'd87:  ac0_sym = 8'd121;
      8'd88:  ac0_sym = 8'd122; 8'd89:  ac0_sym = 8'd131; 8'd90:  ac0_sym = 8'd132; 8'd91:  ac0_sym = 8'd133;
      8'd92:  ac0_sym = 8'd134; 8'd93:  ac0_sym = 8'd135; 8'd94:  ac0_sym = 8'd136; 8'd95:  ac0_sym = 8'd137;
      8'd96:  ac0_sym = 8'd138; 8'd97:  ac0_sym = 8'd146; 8'd98:  ac0_sym = 8'd147; 8'd99:  ac0_sym = 8'd148;
      8'd100: ac0_sym = 8'd149; 8'd101: ac0_sym = 8'd150; 8'd102: ac0_sym = 8'd151; 8'd103: ac0_sym = 8'd152;
      8'd104: ac0_sym = 8'd153; 8'd105: ac0_sym = 8'd154; 8'd106: ac0_sym = 8'd162; 8'd107: ac0_sym = 8'd163;
      8'd108: ac0_sym = 8'd164; 8'd109: ac0_sym = 8'd165; 8'd110: ac0_sym = 8'd166; 8'd111: ac0_sym = 8'd167;
      8'd112: ac0_sym = 8'd168; 8'd113: ac0_sym = 8'd169; 8'd114: ac0_sym = 8'd170; 8'd115: ac0_sym = 8'd178;
      8'd116: ac0_sym = 8'd179; 8'd117: ac0_sym = 8'd180; 8'd118: ac0_sym = 8'd181; 8'd119: ac0_sym = 8'd182;
      8'd120: ac0_sym = 8'd183; 8'd121: ac0_sym = 8'd184; 8'd122: ac0_sym = 8'd185; 8'd123: ac0_sym = 8'd186;
      8'd124: ac0_sym = 8'd194; 8'd125: ac0_sym = 8'd195; 8'd126: ac0_sym = 8'd196; 8'd127: ac0_sym = 8'd197;
      8'd128: ac0_sym = 8'd198; 8'd129: ac0_sym = 8'd199; 8'd130: ac0_sym = 8'd200; 8'd131: ac0_sym = 8'd201;
      8'd132: ac0_sym = 8'd202; 8'd133: ac0_sym = 8'd210; 8'd134: ac0_sym = 8'd211; 8'd135: ac0_sym = 8'd212;
      8'd136: ac0_sym = 8'd213; 8'd137: ac0_sym = 8'd214; 8'd138: ac0_sym = 8'd215; 8'd139: ac0_sym = 8'd216;
      8'd140: ac0_sym = 8'd217; 8'd141: ac0_sym = 8'd218; 8'd142: ac0_sym = 8'd225; 8'd143: ac0_sym = 8'd226;
      8'd144: ac0_sym = 8'd227; 8'd145: ac0_sym = 8'd228; 8'd146: ac0_sym = 8'd229; 8'd147: ac0_sym = 8'd230;
      8'd148: ac0_sym = 8'd231; 8'd149: ac0_sym = 8'd232; 8'd150: ac0_sym = 8'd233; 8'd151: ac0_sym = 8'd234;
      8'd152: ac0_sym = 8'd241; 8'd153: ac0_sym = 8'd242; 8'd154: ac0_sym = 8'd243; 8'd155: ac0_sym = 8'd244;
      8'd156: ac0_sym = 8'd245; 8'd157: ac0_sym = 8'd246; 8'd158: ac0_sym = 8'd247; 8'd159: ac0_sym = 8'd248;
      8'd160: ac0_sym = 8'd249; 8'd161: ac0_sym = 8'd250;
      default: ac0_sym = 8'd0;
    endcase
  end
endfunction

// AC Chroma sembol tablosu (162 sembol)
function [7:0] ac1_sym;
  input [7:0] idx;
  begin
    case (idx)
      8'd0:   ac1_sym = 8'd0;   8'd1:   ac1_sym = 8'd1;   8'd2:   ac1_sym = 8'd2;   8'd3:   ac1_sym = 8'd3;
      8'd4:   ac1_sym = 8'd17;  8'd5:   ac1_sym = 8'd4;   8'd6:   ac1_sym = 8'd5;   8'd7:   ac1_sym = 8'd33;
      8'd8:   ac1_sym = 8'd49;  8'd9:   ac1_sym = 8'd6;   8'd10:  ac1_sym = 8'd18;  8'd11:  ac1_sym = 8'd65;
      8'd12:  ac1_sym = 8'd81;  8'd13:  ac1_sym = 8'd7;   8'd14:  ac1_sym = 8'd97;  8'd15:  ac1_sym = 8'd113;
      8'd16:  ac1_sym = 8'd19;  8'd17:  ac1_sym = 8'd34;  8'd18:  ac1_sym = 8'd50;  8'd19:  ac1_sym = 8'd129;
      8'd20:  ac1_sym = 8'd8;   8'd21:  ac1_sym = 8'd20;  8'd22:  ac1_sym = 8'd66;  8'd23:  ac1_sym = 8'd145;
      8'd24:  ac1_sym = 8'd161; 8'd25:  ac1_sym = 8'd177; 8'd26:  ac1_sym = 8'd193; 8'd27:  ac1_sym = 8'd9;
      8'd28:  ac1_sym = 8'd35;  8'd29:  ac1_sym = 8'd51;  8'd30:  ac1_sym = 8'd82;  8'd31:  ac1_sym = 8'd240;
      8'd32:  ac1_sym = 8'd21;  8'd33:  ac1_sym = 8'd98;  8'd34:  ac1_sym = 8'd114; 8'd35:  ac1_sym = 8'd209;
      8'd36:  ac1_sym = 8'd10;  8'd37:  ac1_sym = 8'd22;  8'd38:  ac1_sym = 8'd36;  8'd39:  ac1_sym = 8'd52;
      8'd40:  ac1_sym = 8'd225; 8'd41:  ac1_sym = 8'd37;  8'd42:  ac1_sym = 8'd241; 8'd43:  ac1_sym = 8'd23;
      8'd44:  ac1_sym = 8'd24;  8'd45:  ac1_sym = 8'd25;  8'd46:  ac1_sym = 8'd26;  8'd47:  ac1_sym = 8'd38;
      8'd48:  ac1_sym = 8'd39;  8'd49:  ac1_sym = 8'd40;  8'd50:  ac1_sym = 8'd41;  8'd51:  ac1_sym = 8'd42;
      8'd52:  ac1_sym = 8'd53;  8'd53:  ac1_sym = 8'd54;  8'd54:  ac1_sym = 8'd55;  8'd55:  ac1_sym = 8'd56;
      8'd56:  ac1_sym = 8'd57;  8'd57:  ac1_sym = 8'd58;  8'd58:  ac1_sym = 8'd67;  8'd59:  ac1_sym = 8'd68;
      8'd60:  ac1_sym = 8'd69;  8'd61:  ac1_sym = 8'd70;  8'd62:  ac1_sym = 8'd71;  8'd63:  ac1_sym = 8'd72;
      8'd64:  ac1_sym = 8'd73;  8'd65:  ac1_sym = 8'd74;  8'd66:  ac1_sym = 8'd83;  8'd67:  ac1_sym = 8'd84;
      8'd68:  ac1_sym = 8'd85;  8'd69:  ac1_sym = 8'd86;  8'd70:  ac1_sym = 8'd87;  8'd71:  ac1_sym = 8'd88;
      8'd72:  ac1_sym = 8'd89;  8'd73:  ac1_sym = 8'd90;  8'd74:  ac1_sym = 8'd99;  8'd75:  ac1_sym = 8'd100;
      8'd76:  ac1_sym = 8'd101; 8'd77:  ac1_sym = 8'd102; 8'd78:  ac1_sym = 8'd103; 8'd79:  ac1_sym = 8'd104;
      8'd80:  ac1_sym = 8'd105; 8'd81:  ac1_sym = 8'd106; 8'd82:  ac1_sym = 8'd115; 8'd83:  ac1_sym = 8'd116;
      8'd84:  ac1_sym = 8'd117; 8'd85:  ac1_sym = 8'd118; 8'd86:  ac1_sym = 8'd119; 8'd87:  ac1_sym = 8'd120;
      8'd88:  ac1_sym = 8'd121; 8'd89:  ac1_sym = 8'd122; 8'd90:  ac1_sym = 8'd130; 8'd91:  ac1_sym = 8'd131;
      8'd92:  ac1_sym = 8'd132; 8'd93:  ac1_sym = 8'd133; 8'd94:  ac1_sym = 8'd134; 8'd95:  ac1_sym = 8'd135;
      8'd96:  ac1_sym = 8'd136; 8'd97:  ac1_sym = 8'd137; 8'd98:  ac1_sym = 8'd138; 8'd99:  ac1_sym = 8'd146;
      8'd100: ac1_sym = 8'd147; 8'd101: ac1_sym = 8'd148; 8'd102: ac1_sym = 8'd149; 8'd103: ac1_sym = 8'd150;
      8'd104: ac1_sym = 8'd151; 8'd105: ac1_sym = 8'd152; 8'd106: ac1_sym = 8'd153; 8'd107: ac1_sym = 8'd154;
      8'd108: ac1_sym = 8'd162; 8'd109: ac1_sym = 8'd163; 8'd110: ac1_sym = 8'd164; 8'd111: ac1_sym = 8'd165;
      8'd112: ac1_sym = 8'd166; 8'd113: ac1_sym = 8'd167; 8'd114: ac1_sym = 8'd168; 8'd115: ac1_sym = 8'd169;
      8'd116: ac1_sym = 8'd170; 8'd117: ac1_sym = 8'd178; 8'd118: ac1_sym = 8'd179; 8'd119: ac1_sym = 8'd180;
      8'd120: ac1_sym = 8'd181; 8'd121: ac1_sym = 8'd182; 8'd122: ac1_sym = 8'd183; 8'd123: ac1_sym = 8'd184;
      8'd124: ac1_sym = 8'd185; 8'd125: ac1_sym = 8'd186; 8'd126: ac1_sym = 8'd194; 8'd127: ac1_sym = 8'd195;
      8'd128: ac1_sym = 8'd196; 8'd129: ac1_sym = 8'd197; 8'd130: ac1_sym = 8'd198; 8'd131: ac1_sym = 8'd199;
      8'd132: ac1_sym = 8'd200; 8'd133: ac1_sym = 8'd201; 8'd134: ac1_sym = 8'd202; 8'd135: ac1_sym = 8'd210;
      8'd136: ac1_sym = 8'd211; 8'd137: ac1_sym = 8'd212; 8'd138: ac1_sym = 8'd213; 8'd139: ac1_sym = 8'd214;
      8'd140: ac1_sym = 8'd215; 8'd141: ac1_sym = 8'd216; 8'd142: ac1_sym = 8'd217; 8'd143: ac1_sym = 8'd218;
      8'd144: ac1_sym = 8'd226; 8'd145: ac1_sym = 8'd227; 8'd146: ac1_sym = 8'd228; 8'd147: ac1_sym = 8'd229;
      8'd148: ac1_sym = 8'd230; 8'd149: ac1_sym = 8'd231; 8'd150: ac1_sym = 8'd232; 8'd151: ac1_sym = 8'd233;
      8'd152: ac1_sym = 8'd234; 8'd153: ac1_sym = 8'd242; 8'd154: ac1_sym = 8'd243; 8'd155: ac1_sym = 8'd244;
      8'd156: ac1_sym = 8'd245; 8'd157: ac1_sym = 8'd246; 8'd158: ac1_sym = 8'd247; 8'd159: ac1_sym = 8'd248;
      8'd160: ac1_sym = 8'd249; 8'd161: ac1_sym = 8'd250;
      default: ac1_sym = 8'd0;
    endcase
  end
endfunction