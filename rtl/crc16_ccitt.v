//------------------------------------------------------------------------------
// crc16_ccitt.v
//
// Synthesizable CRC16-CCITT byte step helper.
// Polynomial 0x1021, initial value supplied by caller, non-reflected.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module crc16_ccitt (
    input      [15:0] crc_in,
    input      [7:0]  data_in,
    output     [15:0] crc_out
);
    reg [15:0] crc_w;
    integer i;

    assign crc_out = crc_w;

    always @* begin
        crc_w = crc_in ^ {data_in, 8'h00};
        for (i = 0; i < 8; i = i + 1) begin
            if (crc_w[15]) begin
                crc_w = (crc_w << 1) ^ 16'h1021;
            end else begin
                crc_w = (crc_w << 1);
            end
        end
    end

endmodule
