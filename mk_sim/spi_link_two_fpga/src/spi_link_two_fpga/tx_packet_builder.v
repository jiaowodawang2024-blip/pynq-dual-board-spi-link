//------------------------------------------------------------------------------
// tx_packet_builder.v
//
// Builds SPI link test packets from header, generated payload, and CRC16.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tx_packet_builder (
    input             clk,
    input             rst_n,
    input             start,
    input      [15:0] packet_id,
    input      [15:0] payload_len,
    input      [7:0]  pattern_type,
    output            tx_valid,
    input             tx_ready,
    output     [7:0]  tx_data,
    output            tx_last,
    output            busy,
    output            done
);
    localparam ST_IDLE    = 3'd0;
    localparam ST_HEADER  = 3'd1;
    localparam ST_PAYLOAD = 3'd2;
    localparam ST_CRC_H   = 3'd3;
    localparam ST_CRC_L   = 3'd4;
    localparam ST_DONE    = 3'd5;

    reg [2:0]  state_q;
    reg [2:0]  hdr_idx_q;
    reg [15:0] payload_idx_q;
    reg [15:0] crc_q;
    reg        gen_start_q;
    reg        done_q;
    reg [7:0]  tx_data_w;
    reg        tx_valid_w;
    reg        tx_last_w;
    reg [7:0]  crc_data_w;
    reg        crc_en_w;

    wire [15:0] crc_next_w;
    wire payload_valid_w;
    wire payload_ready_w;
    wire [7:0] payload_data_w;
    wire payload_last_w;
    wire fire_w;

    assign tx_valid = tx_valid_w;
    assign tx_data  = tx_data_w;
    assign tx_last  = tx_last_w;
    assign busy     = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done     = done_q;
    assign fire_w   = tx_valid_w && tx_ready;
    assign payload_ready_w = (state_q == ST_PAYLOAD) && tx_ready;

    crc16_ccitt u_crc_step (
        .crc_in  (crc_q),
        .data_in (crc_data_w),
        .crc_out (crc_next_w)
    );

    tx_test_pattern_gen u_pattern_gen (
        .clk           (clk),
        .rst_n         (rst_n),
        .start         (gen_start_q),
        .packet_id     (packet_id),
        .payload_len   (payload_len),
        .pattern_type  (pattern_type),
        .payload_valid (payload_valid_w),
        .payload_ready (payload_ready_w),
        .payload_data  (payload_data_w),
        .payload_last  (payload_last_w)
    );

    always @* begin
        tx_valid_w = 1'b0;
        tx_data_w  = 8'h00;
        tx_last_w  = 1'b0;
        crc_data_w = 8'h00;
        crc_en_w   = 1'b0;

        case (state_q)
            ST_HEADER: begin
                tx_valid_w = 1'b1;
                case (hdr_idx_q)
                    3'd0: tx_data_w = 8'hA5;
                    3'd1: tx_data_w = 8'h5A;
                    3'd2: tx_data_w = packet_id[15:8];
                    3'd3: tx_data_w = packet_id[7:0];
                    3'd4: tx_data_w = payload_len[15:8];
                    3'd5: tx_data_w = payload_len[7:0];
                    default: tx_data_w = pattern_type;
                endcase
                crc_data_w = tx_data_w;
                crc_en_w   = fire_w;
            end
            ST_PAYLOAD: begin
                tx_valid_w = payload_valid_w;
                tx_data_w  = payload_data_w;
                crc_data_w = payload_data_w;
                crc_en_w   = fire_w;
            end
            ST_CRC_H: begin
                tx_valid_w = 1'b1;
                tx_data_w  = crc_q[15:8];
            end
            ST_CRC_L: begin
                tx_valid_w = 1'b1;
                tx_data_w  = crc_q[7:0];
                tx_last_w  = 1'b1;
            end
            default: begin
            end
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q       <= ST_IDLE;
            hdr_idx_q     <= 3'd0;
            payload_idx_q <= 16'h0000;
            crc_q         <= 16'hFFFF;
            gen_start_q   <= 1'b0;
            done_q        <= 1'b0;
        end else begin
            gen_start_q <= 1'b0;
            done_q      <= 1'b0;

            case (state_q)
                ST_IDLE: begin
                    if (start) begin
                        state_q       <= ST_HEADER;
                        hdr_idx_q     <= 3'd0;
                        payload_idx_q <= 16'h0000;
                        crc_q         <= 16'hFFFF;
                        gen_start_q   <= 1'b1;
                    end
                end
                ST_HEADER: begin
                    if (crc_en_w) begin
                        crc_q <= crc_next_w;
                        if (hdr_idx_q == 3'd6) begin
                            if (payload_len == 16'h0000) begin
                                state_q <= ST_CRC_H;
                            end else begin
                                state_q <= ST_PAYLOAD;
                            end
                        end else begin
                            hdr_idx_q <= hdr_idx_q + 3'd1;
                        end
                    end
                end
                ST_PAYLOAD: begin
                    if (crc_en_w) begin
                        crc_q <= crc_next_w;
                        if (payload_last_w) begin
                            state_q <= ST_CRC_H;
                        end else begin
                            payload_idx_q <= payload_idx_q + 16'h0001;
                        end
                    end
                end
                ST_CRC_H: begin
                    if (fire_w) begin
                        state_q <= ST_CRC_L;
                    end
                end
                ST_CRC_L: begin
                    if (fire_w) begin
                        state_q <= ST_DONE;
                        done_q  <= 1'b1;
                    end
                end
                ST_DONE: begin
                    state_q <= ST_IDLE;
                end
                default: state_q <= ST_IDLE;
            endcase
        end
    end

endmodule
