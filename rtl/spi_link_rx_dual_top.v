//------------------------------------------------------------------------------
// spi_link_rx_dual_top.v
//
// Dual-SPI RX top with hardware-managed ACK and AXI-Stream DDR record output.
// It keeps the existing TX packet protocol unchanged and adds a bounded capture
// register interface for AXI DMA S2MM.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_link_rx_dual_top #(
    parameter MAX_PAYLOAD_LEN = 96,
    parameter FIFO_DEPTH      = 2
) (
    input             clk,
    input             rst_n,
    input             reg_wr_en,
    input      [7:0]  reg_wr_addr,
    input      [31:0] reg_wr_data,
    input             reg_rd_en,
    input      [7:0]  reg_rd_addr,
    output     [31:0] reg_rd_data,

    input             spi0_cs_n,
    input             spi0_sclk,
    input             spi0_mosi,
    output            spi0_miso,
    input             spi1_cs_n,
    input             spi1_sclk,
    input             spi1_mosi,
    output            spi1_miso,

    output            m_axis_tvalid,
    input             m_axis_tready,
    output     [31:0] m_axis_tdata,
    output     [3:0]  m_axis_tkeep,
    output            m_axis_tlast,

    output            dbg0_rx_valid,
    output     [7:0]  dbg0_rx_data,
    output            dbg0_packet_done,
    output            dbg0_ack_valid,
    output     [7:0]  dbg0_ack_data,
    output            dbg1_rx_valid,
    output     [7:0]  dbg1_rx_data,
    output            dbg1_packet_done,
    output            dbg1_ack_valid,
    output     [7:0]  dbg1_ack_data,
    output            capture_active_status,
    output            capture_done_status,
    output            lane0_active_status,
    output            lane1_active_status
);
    localparam REG_CTRL             = 8'h00;
    localparam REG_STATUS           = 8'h04;
    localparam REG_EXPECTED_RECORDS = 8'h08;
    localparam REG_CAPTURED_RECORDS = 8'h0C;
    localparam REG_AXIS_WORDS       = 8'h10;
    localparam REG_SELECTED_LANE    = 8'h14;
    localparam REG_LANE0_STATUS     = 8'h20;
    localparam REG_LANE1_STATUS     = 8'h24;
    localparam REG_LANE0_RX_PKT     = 8'h30;
    localparam REG_LANE1_RX_PKT     = 8'h34;
    localparam REG_LANE0_ACCEPTED   = 8'h38;
    localparam REG_LANE1_ACCEPTED   = 8'h3C;
    localparam REG_LANE0_ACK        = 8'h40;
    localparam REG_LANE1_ACK        = 8'h44;
    localparam REG_LANE0_NACK       = 8'h48;
    localparam REG_LANE1_NACK       = 8'h4C;
    localparam REG_LANE0_BUSY       = 8'h50;
    localparam REG_LANE1_BUSY       = 8'h54;
    localparam REG_LANE0_CRC_ERR    = 8'h58;
    localparam REG_LANE1_CRC_ERR    = 8'h5C;
    localparam REG_LANE0_HDR_ERR    = 8'h60;
    localparam REG_LANE1_HDR_ERR    = 8'h64;
    localparam REG_LANE0_PAY_ERR    = 8'h68;
    localparam REG_LANE1_PAY_ERR    = 8'h6C;
    localparam REG_LANE0_FIFO_LEVEL = 8'h70;
    localparam REG_LANE1_FIFO_LEVEL = 8'h74;
    localparam REG_LANE0_LAST_ID    = 8'h78;
    localparam REG_LANE1_LAST_ID    = 8'h7C;

    localparam CTRL_CLEAR = 0;
    localparam CTRL_SW_RESET = 1;
    localparam CTRL_CAPTURE_START = 2;
    localparam CTRL_CAPTURE_ABORT = 3;

    reg [31:0] reg_rd_data_q;
    reg [31:0] expected_records_q;
    reg        clear_pulse_q;
    reg        capture_start_pulse_q;
    reg        capture_abort_pulse_q;

    wire       core_clear_w;
    wire       lane0_packet_valid_w, lane1_packet_valid_w;
    wire [15:0] lane0_packet_words_w, lane1_packet_words_w;
    wire       lane0_enable_w, lane1_enable_w;
    wire       lane0_word_valid_w, lane1_word_valid_w;
    wire [31:0] lane0_word_data_w, lane1_word_data_w;
    wire       lane0_word_last_w, lane1_word_last_w;
    wire       lane0_word_ready_w, lane1_word_ready_w;
    wire       capture_active_w, capture_done_w;
    wire [31:0] captured_records_w, axis_word_count_w;
    wire [1:0] selected_lane_w;
    wire [31:0] lane0_status_w, lane1_status_w;
    wire [31:0] lane0_rx_pkt_w, lane1_rx_pkt_w;
    wire [31:0] lane0_accepted_w, lane1_accepted_w;
    wire [31:0] lane0_ack_w, lane1_ack_w;
    wire [31:0] lane0_nack_w, lane1_nack_w;
    wire [31:0] lane0_busy_w, lane1_busy_w;
    wire [31:0] lane0_crc_w, lane1_crc_w;
    wire [31:0] lane0_hdr_w, lane1_hdr_w;
    wire [31:0] lane0_pay_w, lane1_pay_w;
    wire [31:0] lane0_fifo_level_w, lane1_fifo_level_w;
    wire [31:0] lane0_last_id_w, lane1_last_id_w;
    wire [31:0] status_w;

    assign core_clear_w = clear_pulse_q || capture_abort_pulse_q;
    assign reg_rd_data = reg_rd_data_q;
    assign capture_active_status = capture_active_w;
    assign capture_done_status = capture_done_w;
    assign lane0_active_status = spi0_cs_n == 1'b0;
    assign lane1_active_status = spi1_cs_n == 1'b0;
    assign status_w = {8'h00,
                       selected_lane_w,
                       4'h0,
                       lane1_packet_valid_w,
                       lane0_packet_valid_w,
                       m_axis_tlast,
                       m_axis_tready,
                       m_axis_tvalid,
                       capture_done_w,
                       capture_active_w};

    spi_link_rx_lane #(
        .LANE_ID(8'd0),
        .MAX_PAYLOAD_LEN(MAX_PAYLOAD_LEN),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) u_lane0 (
        .clk(clk),
        .rst_n(rst_n),
        .clear(core_clear_w),
        .capture_active(capture_active_w),
        .spi_cs_n(spi0_cs_n),
        .spi_sclk(spi0_sclk),
        .spi_mosi(spi0_mosi),
        .spi_miso(spi0_miso),
        .out_packet_valid(lane0_packet_valid_w),
        .out_packet_words(lane0_packet_words_w),
        .out_enable(lane0_enable_w),
        .out_valid(lane0_word_valid_w),
        .out_data(lane0_word_data_w),
        .out_last(lane0_word_last_w),
        .out_ready(lane0_word_ready_w),
        .dbg_rx_valid(dbg0_rx_valid),
        .dbg_rx_data(dbg0_rx_data),
        .dbg_packet_done(dbg0_packet_done),
        .dbg_ack_valid(dbg0_ack_valid),
        .dbg_ack_data(dbg0_ack_data),
        .status_value(lane0_status_w),
        .rx_packet_cnt(lane0_rx_pkt_w),
        .accepted_packet_cnt(lane0_accepted_w),
        .ack_response_cnt(lane0_ack_w),
        .nack_response_cnt(lane0_nack_w),
        .busy_response_cnt(lane0_busy_w),
        .crc_error_cnt(lane0_crc_w),
        .header_error_cnt(lane0_hdr_w),
        .payload_error_cnt(lane0_pay_w),
        .fifo_level(lane0_fifo_level_w),
        .last_packet_id(lane0_last_id_w)
    );

    spi_link_rx_lane #(
        .LANE_ID(8'd1),
        .MAX_PAYLOAD_LEN(MAX_PAYLOAD_LEN),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) u_lane1 (
        .clk(clk),
        .rst_n(rst_n),
        .clear(core_clear_w),
        .capture_active(capture_active_w),
        .spi_cs_n(spi1_cs_n),
        .spi_sclk(spi1_sclk),
        .spi_mosi(spi1_mosi),
        .spi_miso(spi1_miso),
        .out_packet_valid(lane1_packet_valid_w),
        .out_packet_words(lane1_packet_words_w),
        .out_enable(lane1_enable_w),
        .out_valid(lane1_word_valid_w),
        .out_data(lane1_word_data_w),
        .out_last(lane1_word_last_w),
        .out_ready(lane1_word_ready_w),
        .dbg_rx_valid(dbg1_rx_valid),
        .dbg_rx_data(dbg1_rx_data),
        .dbg_packet_done(dbg1_packet_done),
        .dbg_ack_valid(dbg1_ack_valid),
        .dbg_ack_data(dbg1_ack_data),
        .status_value(lane1_status_w),
        .rx_packet_cnt(lane1_rx_pkt_w),
        .accepted_packet_cnt(lane1_accepted_w),
        .ack_response_cnt(lane1_ack_w),
        .nack_response_cnt(lane1_nack_w),
        .busy_response_cnt(lane1_busy_w),
        .crc_error_cnt(lane1_crc_w),
        .header_error_cnt(lane1_hdr_w),
        .payload_error_cnt(lane1_pay_w),
        .fifo_level(lane1_fifo_level_w),
        .last_packet_id(lane1_last_id_w)
    );

    rx_dual_packet_arbiter u_arbiter (
        .clk(clk),
        .rst_n(rst_n),
        .clear(core_clear_w),
        .capture_start(capture_start_pulse_q),
        .capture_abort(capture_abort_pulse_q),
        .expected_records(expected_records_q),
        .lane0_packet_valid(lane0_packet_valid_w),
        .lane0_enable(lane0_enable_w),
        .lane0_word_valid(lane0_word_valid_w),
        .lane0_word_data(lane0_word_data_w),
        .lane0_word_last(lane0_word_last_w),
        .lane0_word_ready(lane0_word_ready_w),
        .lane1_packet_valid(lane1_packet_valid_w),
        .lane1_enable(lane1_enable_w),
        .lane1_word_valid(lane1_word_valid_w),
        .lane1_word_data(lane1_word_data_w),
        .lane1_word_last(lane1_word_last_w),
        .lane1_word_ready(lane1_word_ready_w),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tdata(m_axis_tdata),
        .m_axis_tkeep(m_axis_tkeep),
        .m_axis_tlast(m_axis_tlast),
        .capture_active(capture_active_w),
        .capture_done(capture_done_w),
        .records_sent(captured_records_w),
        .axis_word_count(axis_word_count_w),
        .selected_lane(selected_lane_w)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expected_records_q     <= 32'h0000_0000;
            clear_pulse_q          <= 1'b0;
            capture_start_pulse_q  <= 1'b0;
            capture_abort_pulse_q  <= 1'b0;
            reg_rd_data_q          <= 32'h0000_0000;
        end else begin
            clear_pulse_q         <= 1'b0;
            capture_start_pulse_q <= 1'b0;
            capture_abort_pulse_q <= 1'b0;

            if (reg_wr_en) begin
                case (reg_wr_addr)
                    REG_CTRL: begin
                        clear_pulse_q <= reg_wr_data[CTRL_CLEAR] |
                                         reg_wr_data[CTRL_SW_RESET];
                        capture_start_pulse_q <= reg_wr_data[CTRL_CAPTURE_START];
                        capture_abort_pulse_q <= reg_wr_data[CTRL_CAPTURE_ABORT];
                    end
                    REG_EXPECTED_RECORDS: expected_records_q <= reg_wr_data;
                    default: begin
                    end
                endcase
            end

            if (reg_rd_en) begin
                case (reg_rd_addr)
                    REG_STATUS:           reg_rd_data_q <= status_w;
                    REG_EXPECTED_RECORDS: reg_rd_data_q <= expected_records_q;
                    REG_CAPTURED_RECORDS: reg_rd_data_q <= captured_records_w;
                    REG_AXIS_WORDS:       reg_rd_data_q <= axis_word_count_w;
                    REG_SELECTED_LANE:    reg_rd_data_q <= {30'h00000000, selected_lane_w};
                    REG_LANE0_STATUS:     reg_rd_data_q <= lane0_status_w;
                    REG_LANE1_STATUS:     reg_rd_data_q <= lane1_status_w;
                    REG_LANE0_RX_PKT:     reg_rd_data_q <= lane0_rx_pkt_w;
                    REG_LANE1_RX_PKT:     reg_rd_data_q <= lane1_rx_pkt_w;
                    REG_LANE0_ACCEPTED:   reg_rd_data_q <= lane0_accepted_w;
                    REG_LANE1_ACCEPTED:   reg_rd_data_q <= lane1_accepted_w;
                    REG_LANE0_ACK:        reg_rd_data_q <= lane0_ack_w;
                    REG_LANE1_ACK:        reg_rd_data_q <= lane1_ack_w;
                    REG_LANE0_NACK:       reg_rd_data_q <= lane0_nack_w;
                    REG_LANE1_NACK:       reg_rd_data_q <= lane1_nack_w;
                    REG_LANE0_BUSY:       reg_rd_data_q <= lane0_busy_w;
                    REG_LANE1_BUSY:       reg_rd_data_q <= lane1_busy_w;
                    REG_LANE0_CRC_ERR:    reg_rd_data_q <= lane0_crc_w;
                    REG_LANE1_CRC_ERR:    reg_rd_data_q <= lane1_crc_w;
                    REG_LANE0_HDR_ERR:    reg_rd_data_q <= lane0_hdr_w;
                    REG_LANE1_HDR_ERR:    reg_rd_data_q <= lane1_hdr_w;
                    REG_LANE0_PAY_ERR:    reg_rd_data_q <= lane0_pay_w;
                    REG_LANE1_PAY_ERR:    reg_rd_data_q <= lane1_pay_w;
                    REG_LANE0_FIFO_LEVEL: reg_rd_data_q <= lane0_fifo_level_w;
                    REG_LANE1_FIFO_LEVEL: reg_rd_data_q <= lane1_fifo_level_w;
                    REG_LANE0_LAST_ID:    reg_rd_data_q <= lane0_last_id_w;
                    REG_LANE1_LAST_ID:    reg_rd_data_q <= lane1_last_id_w;
                    default:              reg_rd_data_q <= 32'h0000_0000;
                endcase
            end
        end
    end

endmodule
