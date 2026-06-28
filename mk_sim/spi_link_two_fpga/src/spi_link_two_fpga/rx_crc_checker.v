//------------------------------------------------------------------------------
// rx_crc_checker.v
//
// Accumulates CRC16-CCITT over packet bytes and compares received CRC.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module rx_crc_checker (
    input             clk,
    input             rst_n,
    input             start,
    input             crc_en,
    input      [7:0]  crc_data,
    input             check_valid,
    input      [15:0] received_crc,
    output            crc_error,
    output     [15:0] crc_value
);
    reg [15:0] crc_q;
    reg        crc_error_q;
    wire [15:0] crc_next_w;

    assign crc_error = check_valid ? (crc_q != received_crc) : crc_error_q;
    assign crc_value = crc_q;

    crc16_ccitt u_crc_step (
        .crc_in  (crc_q),
        .data_in (crc_data),
        .crc_out (crc_next_w)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            crc_q       <= 16'hFFFF;
            crc_error_q <= 1'b0;
        end else begin
            if (start) begin
                crc_q       <= 16'hFFFF;
                crc_error_q <= 1'b0;
            end else begin
                if (crc_en) begin
                    crc_q <= crc_next_w;
                end
                if (check_valid) begin
                    crc_error_q <= (crc_q != received_crc);
                end
            end
        end
    end

endmodule
