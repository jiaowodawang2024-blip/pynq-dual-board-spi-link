//------------------------------------------------------------------------------
// tx_test_pattern_gen.v
//
// Generates deterministic payload bytes for link test packets.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tx_test_pattern_gen (
    input             clk,
    input             rst_n,
    input             start,
    input      [15:0] packet_id,
    input      [15:0] payload_len,
    input      [7:0]  pattern_type,
    output            payload_valid,
    input             payload_ready,
    output     [7:0]  payload_data,
    output            payload_last
);
    reg        active_q;
    reg [15:0] index_q;
    reg [15:0] payload_last_idx_q;
    reg [6:0]  prbs_q;
    reg [7:0]  payload_data_w;

    wire fire_w;

    assign payload_valid = active_q;
    assign payload_data  = payload_data_w;
    assign payload_last  = active_q && (index_q == payload_last_idx_q);
    assign fire_w        = payload_valid && payload_ready;

    always @* begin
        case (pattern_type)
            8'h00: payload_data_w = index_q[7:0];
            8'h01: payload_data_w = 8'h55;
            8'h02: payload_data_w = 8'hAA;
            8'h03: payload_data_w = 8'h00;
            8'h04: payload_data_w = 8'hFF;
            8'h05: payload_data_w = {prbs_q[6:0], prbs_q[6] ^ prbs_q[5]};
            default: payload_data_w = 8'h00;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active_q <= 1'b0;
            index_q  <= 16'h0000;
            payload_last_idx_q <= 16'h0000;
            prbs_q   <= 7'h5A;
        end else begin
            if (start) begin
                active_q <= (payload_len != 16'h0000);
                index_q  <= 16'h0000;
                payload_last_idx_q <= payload_len - 16'h0001;
                prbs_q   <= 7'h5A ^ packet_id[6:0];
            end else if (fire_w) begin
                prbs_q <= {prbs_q[5:0], prbs_q[6] ^ prbs_q[5]};
                if (payload_last) begin
                    active_q <= 1'b0;
                end else begin
                    index_q <= index_q + 16'h0001;
                end
            end
        end
    end

endmodule
