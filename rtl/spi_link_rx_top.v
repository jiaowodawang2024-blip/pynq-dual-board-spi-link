//------------------------------------------------------------------------------
// spi_link_rx_top.v
//
// FPGA-B SPI slave link-test top. It receives packets, checks header, sequence,
// payload pattern, and CRC, returns ACK/NACK, and exposes RX statistics.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_link_rx_top #(
    parameter AUTO_RUN_RESET_EN = 1'b1,
    parameter RUN_PACKET_NUM    = 16'd360
) (
    input             clk,
    input             rst_n,
    input             reg_wr_en,
    input      [7:0]  reg_wr_addr,
    input      [31:0] reg_wr_data,
    input             reg_rd_en,
    input      [7:0]  reg_rd_addr,
    output     [31:0] reg_rd_data,
    input             spi_cs_n,
    input             spi_sclk,
    input             spi_mosi,
    output            spi_miso,
    output            dbg_rx_valid,
    output     [7:0]  dbg_rx_data,
    output            dbg_packet_done,
    output            dbg_ack_valid,
    output     [7:0]  dbg_ack_data
);
    wire clear_stats_pulse_w, sw_reset_pulse_w;
    wire rst_core_n_w;
    wire rx_valid_w, rx_active_w;
    wire [7:0] rx_data_w;
    wire packet_start_w, payload_start_w, packet_done_w;
    wire header_error_w, length_error_w;
    wire [15:0] packet_id_w, payload_len_w, payload_index_w;
    wire [7:0] pattern_type_w, payload_data_w;
    wire payload_valid_w;
    wire crc_en_w, crc_check_valid_w, crc_error_w;
    wire [7:0] crc_data_w;
    wire [15:0] received_crc_w;
    wire payload_error_w;
    wire [31:0] byte_error_events_w;
    wire ack_valid_w, ack_ok_w;
    wire [7:0] ack_data_w, error_type_w;
    reg [15:0] expected_packet_id_q;
    reg        have_expected_q;
    reg [15:0] last_acked_packet_id_q;
    reg        have_last_acked_q;
    reg        seq_error_q;
    reg        last_ack_ok_q;
    reg        last_nack_q;
    reg        error_seen_q;
    reg [15:0] run_ack_count_q;
    wire       seq_error_w;
    wire       expected_packet_w;
    wire       duplicate_packet_w;
    wire       new_run_packet_w;
    wire       nack_event_w;
    wire       auto_run_reset_w;
    wire [31:0] rx_packet_cnt_w, ack_cnt_w, nack_cnt_w, crc_error_cnt_w;
    wire [31:0] header_error_cnt_w, seq_error_cnt_w, payload_error_cnt_w;
    wire [31:0] byte_error_cnt_w, bit_error_cnt_w, last_packet_id_w;
    wire [31:0] last_error_packet_id_w, last_error_type_w, status_w;

    assign rst_core_n_w = rst_n && !sw_reset_pulse_w;
    assign expected_packet_w = have_expected_q && (packet_id_w == expected_packet_id_q);
    assign duplicate_packet_w = have_last_acked_q && (packet_id_w == last_acked_packet_id_q);
    assign new_run_packet_w = have_expected_q && (expected_packet_id_q != 16'h0000) &&
                              (packet_id_w == 16'h0000) && !duplicate_packet_w;
    assign seq_error_w  = packet_done_w && have_expected_q &&
                          !expected_packet_w && !duplicate_packet_w && !new_run_packet_w;
    assign nack_event_w = ack_valid_w && !ack_ok_w;
    assign auto_run_reset_w = AUTO_RUN_RESET_EN && (RUN_PACKET_NUM != 16'd0) &&
                              packet_done_w && ack_ok_w && !duplicate_packet_w &&
                              (new_run_packet_w ? (RUN_PACKET_NUM <= 16'd1) :
                               ((run_ack_count_q + 16'h0001) >= RUN_PACKET_NUM));
    assign status_w     = {28'h0000000, error_seen_q, last_nack_q, last_ack_ok_q, rx_active_w};
    assign dbg_rx_valid    = rx_valid_w;
    assign dbg_rx_data     = rx_data_w;
    assign dbg_packet_done = packet_done_w;
    assign dbg_ack_valid   = ack_valid_w;
    assign dbg_ack_data    = ack_data_w;

    simple_reg_if #(.IS_TX(0)) u_reg_if (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(reg_wr_en), .reg_wr_addr(reg_wr_addr), .reg_wr_data(reg_wr_data),
        .reg_rd_en(reg_rd_en), .reg_rd_addr(reg_rd_addr), .reg_rd_data(reg_rd_data),
        .start_test_pulse(), .clear_stats_pulse(clear_stats_pulse_w), .sw_reset_pulse(sw_reset_pulse_w),
        .cfg_payload_len(), .cfg_packet_num(), .cfg_pattern_type(), .cfg_retry_enable(),
        .cfg_max_retry(), .cfg_spi_clock_div(), .cfg_timeout_cfg(),
        .status_value(status_w),
        .stat0(rx_packet_cnt_w), .stat1(ack_cnt_w), .stat2(nack_cnt_w), .stat3(crc_error_cnt_w),
        .stat4(header_error_cnt_w), .stat5(seq_error_cnt_w), .stat6(payload_error_cnt_w),
        .stat7(byte_error_cnt_w), .stat8(bit_error_cnt_w), .stat9(last_packet_id_w),
        .stat10(last_error_packet_id_w), .stat11(last_error_type_w), .stat12(32'h0000_0000)
    );

    spi_slave_phy u_slave_phy (
        .clk(clk), .rst_n(rst_core_n_w),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .rx_valid(rx_valid_w), .rx_data(rx_data_w), .rx_active(rx_active_w),
        .tx_ack_valid(ack_valid_w), .tx_ack_data(ack_data_w)
    );

    rx_packet_parser u_parser (
        .clk(clk), .rst_n(rst_core_n_w), .cs_active(rx_active_w),
        .rx_valid(rx_valid_w), .rx_data(rx_data_w),
        .packet_start(packet_start_w), .payload_start(payload_start_w), .packet_done(packet_done_w),
        .header_error(header_error_w), .length_error(length_error_w),
        .packet_id(packet_id_w), .payload_len(payload_len_w), .pattern_type(pattern_type_w),
        .payload_valid(payload_valid_w), .payload_data(payload_data_w), .payload_index(payload_index_w),
        .crc_en(crc_en_w), .crc_data(crc_data_w), .crc_check_valid(crc_check_valid_w),
        .received_crc(received_crc_w)
    );

    rx_pattern_checker u_pattern_checker (
        .clk(clk), .rst_n(rst_core_n_w), .start(payload_start_w),
        .packet_id(packet_id_w), .payload_len(payload_len_w), .pattern_type(pattern_type_w),
        .payload_valid(payload_valid_w), .payload_data(payload_data_w), .payload_index(payload_index_w),
        .payload_error(payload_error_w), .byte_error_events(byte_error_events_w)
    );

    rx_crc_checker u_crc_checker (
        .clk(clk), .rst_n(rst_core_n_w), .start(packet_start_w),
        .crc_en(crc_en_w), .crc_data(crc_data_w),
        .check_valid(crc_check_valid_w), .received_crc(received_crc_w),
        .crc_error(crc_error_w), .crc_value()
    );

    rx_ack_generator u_ack_gen (
        .packet_done(packet_done_w),
        .header_error(header_error_w), .length_error(length_error_w), .seq_error(seq_error_w),
        .payload_error(payload_error_w), .crc_error(crc_error_w),
        .ack_valid(ack_valid_w), .ack_data(ack_data_w), .ack_ok(ack_ok_w), .error_type(error_type_w)
    );

    rx_stat_counter u_stat (
        .clk(clk), .rst_n(rst_core_n_w), .clear(clear_stats_pulse_w),
        .packet_done(packet_done_w), .ack_event(ack_valid_w && ack_ok_w), .nack_event(nack_event_w),
        .crc_error(crc_error_w), .header_error(header_error_w || length_error_w),
        .seq_error(seq_error_w), .payload_error(payload_error_w),
        .byte_error_events(byte_error_events_w), .packet_id(packet_id_w), .error_type(error_type_w),
        .rx_packet_cnt(rx_packet_cnt_w), .ack_cnt(ack_cnt_w), .nack_cnt(nack_cnt_w),
        .crc_error_cnt(crc_error_cnt_w), .header_error_cnt(header_error_cnt_w),
        .seq_error_cnt(seq_error_cnt_w), .payload_error_cnt(payload_error_cnt_w),
        .byte_error_cnt(byte_error_cnt_w), .bit_error_cnt(bit_error_cnt_w),
        .last_packet_id(last_packet_id_w), .last_error_packet_id(last_error_packet_id_w),
        .last_error_type(last_error_type_w)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expected_packet_id_q <= 16'h0000;
            have_expected_q      <= 1'b0;
            last_acked_packet_id_q <= 16'h0000;
            have_last_acked_q      <= 1'b0;
            seq_error_q          <= 1'b0;
            last_ack_ok_q        <= 1'b0;
            last_nack_q          <= 1'b0;
            error_seen_q         <= 1'b0;
            run_ack_count_q      <= 16'h0000;
        end else if (sw_reset_pulse_w || clear_stats_pulse_w) begin
            expected_packet_id_q <= 16'h0000;
            have_expected_q      <= 1'b0;
            last_acked_packet_id_q <= 16'h0000;
            have_last_acked_q      <= 1'b0;
            seq_error_q          <= 1'b0;
            last_ack_ok_q        <= 1'b0;
            last_nack_q          <= 1'b0;
            error_seen_q         <= 1'b0;
            run_ack_count_q      <= 16'h0000;
        end else begin
            if (packet_done_w) begin
                seq_error_q   <= seq_error_w;
                if (auto_run_reset_w) begin
                    expected_packet_id_q <= 16'h0000;
                    have_expected_q      <= 1'b0;
                    last_acked_packet_id_q <= 16'h0000;
                    have_last_acked_q      <= 1'b0;
                    seq_error_q          <= 1'b0;
                    last_ack_ok_q        <= 1'b0;
                    last_nack_q          <= 1'b0;
                    error_seen_q         <= 1'b0;
                    run_ack_count_q      <= 16'h0000;
                end else begin
                    last_ack_ok_q <= ack_ok_w;
                    last_nack_q   <= !ack_ok_w;
                end
                if (!ack_ok_w) begin
                    error_seen_q <= 1'b1;
                end else if (!auto_run_reset_w) begin
                    if (duplicate_packet_w) begin
                        expected_packet_id_q <= expected_packet_id_q;
                        have_expected_q      <= have_expected_q;
                        last_acked_packet_id_q <= last_acked_packet_id_q;
                        have_last_acked_q      <= have_last_acked_q;
                        run_ack_count_q      <= run_ack_count_q;
                    end else if (new_run_packet_w) begin
                        expected_packet_id_q <= 16'h0001;
                        have_expected_q      <= 1'b1;
                        last_acked_packet_id_q <= 16'h0000;
                        have_last_acked_q      <= 1'b1;
                        run_ack_count_q      <= 16'h0001;
                    end else begin
                        expected_packet_id_q <= packet_id_w + 16'h0001;
                        have_expected_q      <= 1'b1;
                        last_acked_packet_id_q <= packet_id_w;
                        have_last_acked_q      <= 1'b1;
                        run_ack_count_q      <= run_ack_count_q + 16'h0001;
                    end
                end
            end
        end
    end

endmodule
