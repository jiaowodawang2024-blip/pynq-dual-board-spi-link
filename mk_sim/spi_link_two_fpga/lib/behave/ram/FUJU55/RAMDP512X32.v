//                                          
//  Tetramax Library
//  C55LP 2RW RAM with SLP
//  (c) United Semiconductor Japan Co., Ltd., 2019
//  United Semiconductor Japan Confidential
//  
//   Version : 0002a

`resetall
`timescale 1ps/1ps
`celldefine

module RAMDP512X32 (SLP, A, B,
 I, IA, DMI, CKIA, CEIA, WEI,
 J, JB, DMJ, CKJB, CEJB, WEJ);

// `define BIT_RAMDP512X32 32 // bit_disper
// `define WORD_RAMDP512X32 512 // word_disper
// `define LOG_WORD_RAMDP512X32 512 // logical word
// `define ADDRESS_RAMDP512X32 9 // addres_num

input [31:0] I, DMI, J, DMJ;
input [8:0] IA, JB;
input CKIA, CEIA, WEI, CKJB, CEJB, WEJ, SLP;
output [31:0] A, B;

or (iweni, CEIA, WEI, ~SLP);
or (iwenj, CEJB, WEJ, ~SLP);
nor (reni, CEIA, ~WEI, ~SLP);
nor (renj, CEJB, ~WEJ, ~SLP);

RAMDP512X32_core i31 (A[31], B[31], I[31], IA, DMI[31], CKIA, J[31], JB, DMJ[31], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i30 (A[30], B[30], I[30], IA, DMI[30], CKIA, J[30], JB, DMJ[30], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i29 (A[29], B[29], I[29], IA, DMI[29], CKIA, J[29], JB, DMJ[29], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i28 (A[28], B[28], I[28], IA, DMI[28], CKIA, J[28], JB, DMJ[28], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i27 (A[27], B[27], I[27], IA, DMI[27], CKIA, J[27], JB, DMJ[27], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i26 (A[26], B[26], I[26], IA, DMI[26], CKIA, J[26], JB, DMJ[26], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i25 (A[25], B[25], I[25], IA, DMI[25], CKIA, J[25], JB, DMJ[25], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i24 (A[24], B[24], I[24], IA, DMI[24], CKIA, J[24], JB, DMJ[24], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i23 (A[23], B[23], I[23], IA, DMI[23], CKIA, J[23], JB, DMJ[23], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i22 (A[22], B[22], I[22], IA, DMI[22], CKIA, J[22], JB, DMJ[22], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i21 (A[21], B[21], I[21], IA, DMI[21], CKIA, J[21], JB, DMJ[21], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i20 (A[20], B[20], I[20], IA, DMI[20], CKIA, J[20], JB, DMJ[20], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i19 (A[19], B[19], I[19], IA, DMI[19], CKIA, J[19], JB, DMJ[19], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i18 (A[18], B[18], I[18], IA, DMI[18], CKIA, J[18], JB, DMJ[18], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i17 (A[17], B[17], I[17], IA, DMI[17], CKIA, J[17], JB, DMJ[17], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i16 (A[16], B[16], I[16], IA, DMI[16], CKIA, J[16], JB, DMJ[16], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i15 (A[15], B[15], I[15], IA, DMI[15], CKIA, J[15], JB, DMJ[15], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i14 (A[14], B[14], I[14], IA, DMI[14], CKIA, J[14], JB, DMJ[14], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i13 (A[13], B[13], I[13], IA, DMI[13], CKIA, J[13], JB, DMJ[13], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i12 (A[12], B[12], I[12], IA, DMI[12], CKIA, J[12], JB, DMJ[12], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i11 (A[11], B[11], I[11], IA, DMI[11], CKIA, J[11], JB, DMJ[11], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i10 (A[10], B[10], I[10], IA, DMI[10], CKIA, J[10], JB, DMJ[10], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i9 (A[9], B[9], I[9], IA, DMI[9], CKIA, J[9], JB, DMJ[9], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i8 (A[8], B[8], I[8], IA, DMI[8], CKIA, J[8], JB, DMJ[8], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i7 (A[7], B[7], I[7], IA, DMI[7], CKIA, J[7], JB, DMJ[7], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i6 (A[6], B[6], I[6], IA, DMI[6], CKIA, J[6], JB, DMJ[6], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i5 (A[5], B[5], I[5], IA, DMI[5], CKIA, J[5], JB, DMJ[5], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i4 (A[4], B[4], I[4], IA, DMI[4], CKIA, J[4], JB, DMJ[4], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i3 (A[3], B[3], I[3], IA, DMI[3], CKIA, J[3], JB, DMJ[3], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i2 (A[2], B[2], I[2], IA, DMI[2], CKIA, J[2], JB, DMJ[2], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i1 (A[1], B[1], I[1], IA, DMI[1], CKIA, J[1], JB, DMJ[1], CKJB, iweni, iwenj, reni, renj);
RAMDP512X32_core i0 (A[0], B[0], I[0], IA, DMI[0], CKIA, J[0], JB, DMJ[0], CKJB, iweni, iwenj, reni, renj);

endmodule
`endcelldefine

`celldefine
`define read_write readx
`define write_write xword
module RAMDP512X32_core (A, B,
 I, IA, DMI, CKIA,
 J, JB, DMJ, CKJB,
 iweni, iwenj, reni, renj);

input I, DMI, CKIA, J, DMJ, CKJB, iweni, iwenj, reni, renj;
input [8:0] IA, JB;
output A, B;

// 2RW PW RAM Core

reg [0:0] Mem[511:0];
reg A, B;

nor (weni, DMI, iweni);
nor (wenj, DMJ, iwenj);

always @(posedge CKIA) if (weni) begin
	Mem[IA] = I;
end

always @(posedge CKIA) if (reni) begin
	A = Mem[IA];
end

always @(posedge CKJB) if (wenj) begin
	Mem[JB] = J;
end

always @(posedge CKJB) if (renj) begin
	B = Mem[JB];
end

endmodule
`undef read_write
`undef write_write
`endcelldefine
