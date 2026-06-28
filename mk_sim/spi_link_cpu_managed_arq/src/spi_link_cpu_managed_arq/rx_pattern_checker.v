//------------------------------------------------------------------------------
// rx_pattern_checker.v
//
// Checks received payload bytes against the deterministic TX pattern.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module rx_pattern_checker (
    input             clk,
    input             rst_n,
    input             start,
    input      [15:0] packet_id,
    input      [15:0] payload_len,
    input      [7:0]  pattern_type,
    input             payload_valid,
    input      [7:0]  payload_data,
    input      [15:0] payload_index,
    output            payload_error,
    output     [31:0] byte_error_events
);
    reg        payload_error_q;
    reg [31:0] byte_error_events_q;
    reg [6:0]  prbs_q;
    reg [7:0]  expected_w;

    assign payload_error     = payload_error_q;
    assign byte_error_events = byte_error_events_q;

    always @* begin
        case (pattern_type)
            8'h00: expected_w = payload_index[7:0];
            8'h01: expected_w = 8'h55;
            8'h02: expected_w = 8'hAA;
            8'h03: expected_w = 8'h00;
            8'h04: expected_w = 8'hFF;
            8'h05: expected_w = {prbs_q[6:0], prbs_q[6] ^ prbs_q[5]};
            default: expected_w = 8'h00;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            payload_error_q     <= 1'b0;
            byte_error_events_q <= 32'h0000_0000;
            prbs_q              <= 7'h5A;
        end else begin
            if (start) begin
                payload_error_q <= 1'b0;
                prbs_q          <= 7'h5A ^ packet_id[6:0];
            end else if (payload_valid) begin
                if (payload_data != expected_w) begin
                    payload_error_q     <= 1'b1;
                    byte_error_events_q <= byte_error_events_q + 32'h0000_0001;
                end
                prbs_q <= {prbs_q[5:0], prbs_q[6] ^ prbs_q[5]};
            end
            if (start && (payload_len == 16'h0000)) begin
                prbs_q <= 7'h5A ^ packet_id[6:0];
            end
        end
    end

endmodule
