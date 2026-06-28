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

module RAMSP256X12 (A,
 I, IA, DM, CK, CE, WE, SLP);

// `define BIT_RAMSP256X12 12 // bit_disper
// `define WORD_RAMSP256X12 256 // word_disper
// `define LOG_WORD_RAMSP256X12 256 // logical word
// `define ADDRESS_RAMSP256X12 8 // addres_num

input [11:0] I, DM;
input [7:0] IA;
input CK, CE, WE, SLP;
output [11:0] A;

or (iwen, CE, WE, ~SLP);
and (ren, ~CE, WE, SLP);

RAMSP256X12_core i11 (A[11], I[11], IA, DM[11], CK, iwen, ren);
RAMSP256X12_core i10 (A[10], I[10], IA, DM[10], CK, iwen, ren);
RAMSP256X12_core i9 (A[9], I[9], IA, DM[9], CK, iwen, ren);
RAMSP256X12_core i8 (A[8], I[8], IA, DM[8], CK, iwen, ren);
RAMSP256X12_core i7 (A[7], I[7], IA, DM[7], CK, iwen, ren);
RAMSP256X12_core i6 (A[6], I[6], IA, DM[6], CK, iwen, ren);
RAMSP256X12_core i5 (A[5], I[5], IA, DM[5], CK, iwen, ren);
RAMSP256X12_core i4 (A[4], I[4], IA, DM[4], CK, iwen, ren);
RAMSP256X12_core i3 (A[3], I[3], IA, DM[3], CK, iwen, ren);
RAMSP256X12_core i2 (A[2], I[2], IA, DM[2], CK, iwen, ren);
RAMSP256X12_core i1 (A[1], I[1], IA, DM[1], CK, iwen, ren);
RAMSP256X12_core i0 (A[0], I[0], IA, DM[0], CK, iwen, ren);
endmodule
`endcelldefine

`celldefine
module RAMSP256X12_core (A,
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
