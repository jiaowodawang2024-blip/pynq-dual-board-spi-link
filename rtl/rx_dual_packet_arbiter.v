//------------------------------------------------------------------------------
// rx_dual_packet_arbiter.v
//
// Packet-granular round-robin merge for two RX lane record streams. TLAST is
// asserted only on the final word of the configured bounded capture.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module rx_dual_packet_arbiter (
    input             clk,
    input             rst_n,
    input             clear,
    input             capture_start,
    input             capture_abort,
    input      [31:0] expected_records,

    input             lane0_packet_valid,
    output            lane0_enable,
    input             lane0_word_valid,
    input      [31:0] lane0_word_data,
    input             lane0_word_last,
    output            lane0_word_ready,

    input             lane1_packet_valid,
    output            lane1_enable,
    input             lane1_word_valid,
    input      [31:0] lane1_word_data,
    input             lane1_word_last,
    output            lane1_word_ready,

    output            m_axis_tvalid,
    input             m_axis_tready,
    output     [31:0] m_axis_tdata,
    output     [3:0]  m_axis_tkeep,
    output            m_axis_tlast,

    output            capture_active,
    output            capture_done,
    output     [31:0] records_sent,
    output     [31:0] axis_word_count,
    output     [1:0]  selected_lane
);
    localparam ST_IDLE   = 2'd0;
    localparam ST_STREAM = 2'd1;

    reg [1:0]  state_q;
    reg        capture_active_q;
    reg        capture_done_q;
    reg        next_lane_q;
    reg        selected_lane_q;
    reg        selected_final_record_q;
    reg [31:0] records_sent_q;
    reg [31:0] records_remaining_q;
    reg [31:0] axis_word_count_q;

    wire selected_valid_w;
    wire [31:0] selected_data_w;
    wire selected_last_w;
    wire axis_fire_w;
    wire final_record_w;
    wire choose_lane0_w;
    wire choose_lane1_w;

    assign choose_lane0_w = (next_lane_q == 1'b0) ? lane0_packet_valid :
                            (lane0_packet_valid && !lane1_packet_valid);
    assign choose_lane1_w = (next_lane_q == 1'b1) ? lane1_packet_valid :
                            (lane1_packet_valid && !lane0_packet_valid);

    assign lane0_enable = capture_active_q && (state_q == ST_STREAM) &&
                          (selected_lane_q == 1'b0);
    assign lane1_enable = capture_active_q && (state_q == ST_STREAM) &&
                          (selected_lane_q == 1'b1);

    assign selected_valid_w = (selected_lane_q == 1'b0) ? lane0_word_valid :
                                                            lane1_word_valid;
    assign selected_data_w  = (selected_lane_q == 1'b0) ? lane0_word_data :
                                                            lane1_word_data;
    assign selected_last_w  = (selected_lane_q == 1'b0) ? lane0_word_last :
                                                            lane1_word_last;
    assign final_record_w = selected_last_w && selected_final_record_q;
    assign m_axis_tvalid = capture_active_q && (state_q == ST_STREAM) &&
                           selected_valid_w;
    assign m_axis_tdata  = selected_data_w;
    assign m_axis_tkeep  = 4'hF;
    assign m_axis_tlast  = m_axis_tvalid && final_record_w;
    assign axis_fire_w   = m_axis_tvalid && m_axis_tready;

    assign lane0_word_ready = lane0_enable && m_axis_tready;
    assign lane1_word_ready = lane1_enable && m_axis_tready;

    assign capture_active = capture_active_q;
    assign capture_done   = capture_done_q;
    assign records_sent   = records_sent_q;
    assign axis_word_count = axis_word_count_q;
    assign selected_lane  = {1'b0, selected_lane_q};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q            <= ST_IDLE;
            capture_active_q   <= 1'b0;
            capture_done_q     <= 1'b0;
            next_lane_q        <= 1'b0;
            selected_lane_q    <= 1'b0;
            selected_final_record_q <= 1'b0;
            records_sent_q     <= 32'h0000_0000;
            records_remaining_q <= 32'h0000_0000;
            axis_word_count_q  <= 32'h0000_0000;
        end else if (clear) begin
            state_q            <= ST_IDLE;
            capture_active_q   <= 1'b0;
            capture_done_q     <= 1'b0;
            next_lane_q        <= 1'b0;
            selected_lane_q    <= 1'b0;
            selected_final_record_q <= 1'b0;
            records_sent_q     <= 32'h0000_0000;
            records_remaining_q <= 32'h0000_0000;
            axis_word_count_q  <= 32'h0000_0000;
        end else begin
            if (capture_abort) begin
                state_q          <= ST_IDLE;
                capture_active_q <= 1'b0;
                capture_done_q   <= 1'b0;
            end else if (capture_start) begin
                state_q           <= ST_IDLE;
                capture_active_q  <= (expected_records != 32'h0000_0000);
                capture_done_q    <= (expected_records == 32'h0000_0000);
                next_lane_q       <= 1'b0;
                selected_lane_q   <= 1'b0;
                selected_final_record_q <= 1'b0;
                records_sent_q    <= 32'h0000_0000;
                records_remaining_q <= expected_records;
                axis_word_count_q <= 32'h0000_0000;
            end else if (capture_active_q) begin
                case (state_q)
                    ST_IDLE: begin
                        if (records_remaining_q == 32'h0000_0000) begin
                            capture_active_q <= 1'b0;
                            capture_done_q   <= 1'b1;
                        end else if (choose_lane0_w) begin
                            selected_lane_q <= 1'b0;
                            selected_final_record_q <=
                                (records_remaining_q == 32'h0000_0001);
                            state_q         <= ST_STREAM;
                        end else if (choose_lane1_w) begin
                            selected_lane_q <= 1'b1;
                            selected_final_record_q <=
                                (records_remaining_q == 32'h0000_0001);
                            state_q         <= ST_STREAM;
                        end
                    end
                    ST_STREAM: begin
                        if (axis_fire_w) begin
                            axis_word_count_q <= axis_word_count_q + 32'h0000_0001;
                            if (selected_last_w) begin
                                records_sent_q <= records_sent_q + 32'h0000_0001;
                                records_remaining_q <= records_remaining_q - 32'h0000_0001;
                                next_lane_q    <= !selected_lane_q;
                                state_q        <= ST_IDLE;
                                selected_final_record_q <= 1'b0;
                                if (selected_final_record_q) begin
                                    capture_active_q <= 1'b0;
                                    capture_done_q   <= 1'b1;
                                end
                            end
                        end
                    end
                    default: state_q <= ST_IDLE;
                endcase
            end
        end
    end

endmodule
