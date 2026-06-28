//------------------------------------------------------------------------------
// rx_ack_generator.v
//
// Maps packet check results to ACK/NACK byte.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module rx_ack_generator (
    input        packet_done,
    input        header_error,
    input        length_error,
    input        seq_error,
    input        payload_error,
    input        crc_error,
    output       ack_valid,
    output [7:0] ack_data,
    output       ack_ok,
    output [7:0] error_type
);
    wire any_error_w;

    assign any_error_w = header_error || length_error || seq_error || payload_error || crc_error;
    assign ack_valid   = packet_done;
    assign ack_data    = any_error_w ? 8'h1F : 8'h79;
    assign ack_ok      = packet_done && !any_error_w;
    assign error_type  = header_error ? 8'd1 :
                         length_error ? 8'd5 :
                         seq_error ? 8'd2 :
                         payload_error ? 8'd3 :
                         crc_error ? 8'd4 : 8'd0;

endmodule
