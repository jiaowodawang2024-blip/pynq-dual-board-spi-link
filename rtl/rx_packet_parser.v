//------------------------------------------------------------------------------
// rx_packet_parser.v
//
// Parses the SPI link packet format from RX byte stream.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module rx_packet_parser #(
    parameter MAX_PAYLOAD_LEN = 256
) (
    input             clk,
    input             rst_n,
    input             cs_active,
    input             rx_valid,
    input      [7:0]  rx_data,
    output            packet_start,
    output            payload_start,
    output            packet_done,
    output            header_error,
    output            length_error,
    output     [15:0] packet_id,
    output     [15:0] payload_len,
    output     [7:0]  pattern_type,
    output            payload_valid,
    output     [7:0]  payload_data,
    output     [15:0] payload_index,
    output            crc_en,
    output     [7:0]  crc_data,
    output            crc_check_valid,
    output     [15:0] received_crc
);
    localparam ST_MAGIC0  = 4'd0;
    localparam ST_MAGIC1  = 4'd1;
    localparam ST_ID_H    = 4'd2;
    localparam ST_ID_L    = 4'd3;
    localparam ST_LEN_H   = 4'd4;
    localparam ST_LEN_L   = 4'd5;
    localparam ST_PATTERN = 4'd6;
    localparam ST_PAYLOAD = 4'd7;
    localparam ST_CRC_H   = 4'd8;
    localparam ST_CRC_L   = 4'd9;
    localparam ST_DROP    = 4'd10;

    reg [3:0]  state_q;
    reg        cs_active_q;
    reg        packet_start_q;
    reg        packet_done_q;
    reg        payload_start_q;
    reg        header_error_q;
    reg        length_error_q;
    reg [15:0] packet_id_q;
    reg [15:0] payload_len_q;
    reg [7:0]  pattern_type_q;
    reg [15:0] payload_index_q;
    reg [15:0] payload_remaining_q;
    reg [15:0] payload_index_out_q;
    reg [7:0]  payload_data_q;
    reg        payload_valid_q;
    reg        crc_en_q;
    reg [7:0]  crc_data_q;
    reg        crc_check_valid_q;
    reg [15:0] received_crc_q;

    wire cs_start_w;
    wire payload_last_w;

    assign cs_start_w      = cs_active && !cs_active_q;
    assign payload_last_w  = (payload_remaining_q == 16'h0001);
    assign packet_start    = packet_start_q;
    assign payload_start   = payload_start_q;
    assign packet_done     = packet_done_q;
    assign header_error    = header_error_q;
    assign length_error    = length_error_q;
    assign packet_id       = packet_id_q;
    assign payload_len     = payload_len_q;
    assign pattern_type    = pattern_type_q;
    assign payload_valid   = payload_valid_q;
    assign payload_data    = payload_data_q;
    assign payload_index   = payload_index_out_q;
    assign crc_en          = crc_en_q;
    assign crc_data        = crc_data_q;
    assign crc_check_valid = crc_check_valid_q;
    assign received_crc    = received_crc_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q           <= ST_MAGIC0;
            cs_active_q       <= 1'b0;
            packet_start_q    <= 1'b0;
            packet_done_q     <= 1'b0;
            payload_start_q    <= 1'b0;
            header_error_q    <= 1'b0;
            length_error_q    <= 1'b0;
            packet_id_q       <= 16'h0000;
            payload_len_q     <= 16'h0000;
            pattern_type_q    <= 8'h00;
            payload_index_q   <= 16'h0000;
            payload_remaining_q <= 16'h0000;
            payload_index_out_q <= 16'h0000;
            payload_data_q    <= 8'h00;
            payload_valid_q   <= 1'b0;
            crc_en_q          <= 1'b0;
            crc_data_q        <= 8'h00;
            crc_check_valid_q <= 1'b0;
            received_crc_q    <= 16'h0000;
        end else begin
            cs_active_q       <= cs_active;
            packet_start_q    <= 1'b0;
            packet_done_q     <= 1'b0;
            payload_start_q    <= 1'b0;
            payload_valid_q   <= 1'b0;
            crc_en_q          <= 1'b0;
            crc_check_valid_q <= 1'b0;

            if (cs_start_w) begin
                state_q         <= ST_MAGIC0;
                packet_start_q  <= 1'b1;
                header_error_q  <= 1'b0;
                length_error_q  <= 1'b0;
                payload_index_q <= 16'h0000;
                payload_remaining_q <= 16'h0000;
                payload_index_out_q <= 16'h0000;
            end

            if (!cs_active) begin
                state_q <= ST_MAGIC0;
            end else if (rx_valid) begin
                case (state_q)
                    ST_MAGIC0: begin
                        crc_en_q   <= 1'b1;
                        crc_data_q <= rx_data;
                        if (rx_data != 8'hA5) header_error_q <= 1'b1;
                        state_q <= ST_MAGIC1;
                    end
                    ST_MAGIC1: begin
                        crc_en_q   <= 1'b1;
                        crc_data_q <= rx_data;
                        if (rx_data != 8'h5A) header_error_q <= 1'b1;
                        state_q <= ST_ID_H;
                    end
                    ST_ID_H: begin
                        crc_en_q       <= 1'b1;
                        crc_data_q     <= rx_data;
                        packet_id_q[15:8] <= rx_data;
                        state_q        <= ST_ID_L;
                    end
                    ST_ID_L: begin
                        crc_en_q      <= 1'b1;
                        crc_data_q    <= rx_data;
                        packet_id_q[7:0] <= rx_data;
                        state_q       <= ST_LEN_H;
                    end
                    ST_LEN_H: begin
                        crc_en_q          <= 1'b1;
                        crc_data_q        <= rx_data;
                        payload_len_q[15:8] <= rx_data;
                        state_q           <= ST_LEN_L;
                    end
                    ST_LEN_L: begin
                        crc_en_q         <= 1'b1;
                        crc_data_q       <= rx_data;
                        payload_len_q[7:0] <= rx_data;
                        if ({payload_len_q[15:8], rx_data} > MAX_PAYLOAD_LEN[15:0]) begin
                            length_error_q <= 1'b1;
                        end
                        state_q <= ST_PATTERN;
                    end
                    ST_PATTERN: begin
                        crc_en_q       <= 1'b1;
                        crc_data_q     <= rx_data;
                        pattern_type_q <= rx_data;
                        payload_start_q <= 1'b1;
                        payload_index_q <= 16'h0000;
                        if (payload_len_q == 16'h0000) begin
                            state_q <= ST_CRC_H;
                        end else begin
                            payload_remaining_q <= payload_len_q;
                            state_q <= ST_PAYLOAD;
                        end
                    end
                    ST_PAYLOAD: begin
                        crc_en_q        <= 1'b1;
                        crc_data_q      <= rx_data;
                        payload_data_q  <= rx_data;
                        payload_index_out_q <= payload_index_q;
                        payload_valid_q <= 1'b1;
                        if (payload_last_w) begin
                            state_q <= ST_CRC_H;
                        end else begin
                            payload_index_q <= payload_index_q + 16'h0001;
                            payload_remaining_q <= payload_remaining_q - 16'h0001;
                        end
                    end
                    ST_CRC_H: begin
                        received_crc_q[15:8] <= rx_data;
                        state_q <= ST_CRC_L;
                    end
                    ST_CRC_L: begin
                        received_crc_q[7:0] <= rx_data;
                        crc_check_valid_q    <= 1'b1;
                        packet_done_q        <= 1'b1;
                        state_q              <= ST_DROP;
                    end
                    ST_DROP: begin
                    end
                    default: state_q <= ST_MAGIC0;
                endcase
            end
        end
    end

endmodule
