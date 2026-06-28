//   
//  Tetramax Library
//  C55LP 1RW RAM with SLP
//  (c) United Semiconductor Japan Co., Ltd., 2019
//  United Semiconductor Japan Confidential
//
//   Version : 0002a

`resetall
`timescale 1ps/1ps
`celldefine

module RAMSP256X64 (A,
 I, IA, DM, CK, CE, WE, SLP);

// `define BIT_RAMSP256X64 64 // bit_disper
// `define WORD_RAMSP256X64 256 // word_disper
// `define LOG_WORD_RAMSP256X64 256 // logical word
// `define ADDRESS_RAMSP256X64 8 // addres_num

input [63:0] I, DM;
input [7:0] IA;
input CK, CE, WE, SLP;
output [63:0] A;

or (iwen, CE, WE, ~SLP);
and (ren, ~CE, WE, SLP);

RAMSP256X64_core i63 (A[63], I[63], IA, DM[63], CK, iwen, ren);
RAMSP256X64_core i62 (A[62], I[62], IA, DM[62], CK, iwen, ren);
RAMSP256X64_core i61 (A[61], I[61], IA, DM[61], CK, iwen, ren);
RAMSP256X64_core i60 (A[60], I[60], IA, DM[60], CK, iwen, ren);
RAMSP256X64_core i59 (A[59], I[59], IA, DM[59], CK, iwen, ren);
RAMSP256X64_core i58 (A[58], I[58], IA, DM[58], CK, iwen, ren);
RAMSP256X64_core i57 (A[57], I[57], IA, DM[57], CK, iwen, ren);
RAMSP256X64_core i56 (A[56], I[56], IA, DM[56], CK, iwen, ren);
RAMSP256X64_core i55 (A[55], I[55], IA, DM[55], CK, iwen, ren);
RAMSP256X64_core i54 (A[54], I[54], IA, DM[54], CK, iwen, ren);
RAMSP256X64_core i53 (A[53], I[53], IA, DM[53], CK, iwen, ren);
RAMSP256X64_core i52 (A[52], I[52], IA, DM[52], CK, iwen, ren);
RAMSP256X64_core i51 (A[51], I[51], IA, DM[51], CK, iwen, ren);
RAMSP256X64_core i50 (A[50], I[50], IA, DM[50], CK, iwen, ren);
RAMSP256X64_core i49 (A[49], I[49], IA, DM[49], CK, iwen, ren);
RAMSP256X64_core i48 (A[48], I[48], IA, DM[48], CK, iwen, ren);
RAMSP256X64_core i47 (A[47], I[47], IA, DM[47], CK, iwen, ren);
RAMSP256X64_core i46 (A[46], I[46], IA, DM[46], CK, iwen, ren);
RAMSP256X64_core i45 (A[45], I[45], IA, DM[45], CK, iwen, ren);
RAMSP256X64_core i44 (A[44], I[44], IA, DM[44], CK, iwen, ren);
RAMSP256X64_core i43 (A[43], I[43], IA, DM[43], CK, iwen, ren);
RAMSP256X64_core i42 (A[42], I[42], IA, DM[42], CK, iwen, ren);
RAMSP256X64_core i41 (A[41], I[41], IA, DM[41], CK, iwen, ren);
RAMSP256X64_core i40 (A[40], I[40], IA, DM[40], CK, iwen, ren);
RAMSP256X64_core i39 (A[39], I[39], IA, DM[39], CK, iwen, ren);
RAMSP256X64_core i38 (A[38], I[38], IA, DM[38], CK, iwen, ren);
RAMSP256X64_core i37 (A[37], I[37], IA, DM[37], CK, iwen, ren);
RAMSP256X64_core i36 (A[36], I[36], IA, DM[36], CK, iwen, ren);
RAMSP256X64_core i35 (A[35], I[35], IA, DM[35], CK, iwen, ren);
RAMSP256X64_core i34 (A[34], I[34], IA, DM[34], CK, iwen, ren);
RAMSP256X64_core i33 (A[33], I[33], IA, DM[33], CK, iwen, ren);
RAMSP256X64_core i32 (A[32], I[32], IA, DM[32], CK, iwen, ren);
RAMSP256X64_core i31 (A[31], I[31], IA, DM[31], CK, iwen, ren);
RAMSP256X64_core i30 (A[30], I[30], IA, DM[30], CK, iwen, ren);
RAMSP256X64_core i29 (A[29], I[29], IA, DM[29], CK, iwen, ren);
RAMSP256X64_core i28 (A[28], I[28], IA, DM[28], CK, iwen, ren);
RAMSP256X64_core i27 (A[27], I[27], IA, DM[27], CK, iwen, ren);
RAMSP256X64_core i26 (A[26], I[26], IA, DM[26], CK, iwen, ren);
RAMSP256X64_core i25 (A[25], I[25], IA, DM[25], CK, iwen, ren);
RAMSP256X64_core i24 (A[24], I[24], IA, DM[24], CK, iwen, ren);
RAMSP256X64_core i23 (A[23], I[23], IA, DM[23], CK, iwen, ren);
RAMSP256X64_core i22 (A[22], I[22], IA, DM[22], CK, iwen, ren);
RAMSP256X64_core i21 (A[21], I[21], IA, DM[21], CK, iwen, ren);
RAMSP256X64_core i20 (A[20], I[20], IA, DM[20], CK, iwen, ren);
RAMSP256X64_core i19 (A[19], I[19], IA, DM[19], CK, iwen, ren);
RAMSP256X64_core i18 (A[18], I[18], IA, DM[18], CK, iwen, ren);
RAMSP256X64_core i17 (A[17], I[17], IA, DM[17], CK, iwen, ren);
RAMSP256X64_core i16 (A[16], I[16], IA, DM[16], CK, iwen, ren);
RAMSP256X64_core i15 (A[15], I[15], IA, DM[15], CK, iwen, ren);
RAMSP256X64_core i14 (A[14], I[14], IA, DM[14], CK, iwen, ren);
RAMSP256X64_core i13 (A[13], I[13], IA, DM[13], CK, iwen, ren);
RAMSP256X64_core i12 (A[12], I[12], IA, DM[12], CK, iwen, ren);
RAMSP256X64_core i11 (A[11], I[11], IA, DM[11], CK, iwen, ren);
RAMSP256X64_core i10 (A[10], I[10], IA, DM[10], CK, iwen, ren);
RAMSP256X64_core i9 (A[9], I[9], IA, DM[9], CK, iwen, ren);
RAMSP256X64_core i8 (A[8], I[8], IA, DM[8], CK, iwen, ren);
RAMSP256X64_core i7 (A[7], I[7], IA, DM[7], CK, iwen, ren);
RAMSP256X64_core i6 (A[6], I[6], IA, DM[6], CK, iwen, ren);
RAMSP256X64_core i5 (A[5], I[5], IA, DM[5], CK, iwen, ren);
RAMSP256X64_core i4 (A[4], I[4], IA, DM[4], CK, iwen, ren);
RAMSP256X64_core i3 (A[3], I[3], IA, DM[3], CK, iwen, ren);
RAMSP256X64_core i2 (A[2], I[2], IA, DM[2], CK, iwen, ren);
RAMSP256X64_core i1 (A[1], I[1], IA, DM[1], CK, iwen, ren);
RAMSP256X64_core i0 (A[0], I[0], IA, DM[0], CK, iwen, ren);
endmodule
`endcelldefine

`celldefine
module RAMSP256X64_core (A,
 I, IA, DM, CK, iwen, ren);

input I, DM;
input [7:0] IA;
input CK, iwen, ren;
output A;

// 1RW PW RAM Core

reg [0:0] Mem[255:0];
reg A;

nor (wen, iwen, DM);

always @(posedge CK) if (wen) begin
	Mem[IA] = I;
end

always @(posedge CK) if (ren) begin
	A = Mem[IA];
end

endmodule
`endcelldefine
