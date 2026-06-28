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
    output     [7:0]  dbg_ack_data,
    output     [7:0]  rx_payload_data,
    output            rx_payload_valid,
    input             rx_payload_ready,
    output            rx_payload_last
);
    localparam MAX_ARQ_PAYLOAD_LEN = 16'd1024;
    localparam RX_FIFO_DEPTH = 4096;
    localparam [12:0] RX_FIFO_DEPTH_COUNT = 13'd4096;
    localparam POLL_MAGIC = 8'hC3;
    localparam POLL_CMD   = 8'hA7;
    localparam RESP_ACK   = 8'h79;
    localparam RESP_NACK  = 8'h1F;
    localparam RESP_BUSY  = 8'h3C;

    wire clear_stats_pulse_w, sw_reset_pulse_w, run_start_pulse_w, run_abort_pulse_w;
    wire rx_ack_commit_pulse_w, rx_ack_only_pulse_w, rx_nack_drop_pulse_w;
    wire rx_busy_hold_pulse_w, rx_clear_response_pulse_w;
    wire build_packet_pulse_w, send_once_pulse_w, accept_packet_pulse_w;
    wire retry_packet_pulse_w, drop_packet_pulse_w, poll_response_pulse_w;
    wire [15:0] cfg_payload_len_w, cfg_packet_num_w, cfg_spi_clock_div_w;
    wire [7:0]  cfg_pattern_type_w;
    wire        cfg_retry_enable_w, cfg_cpu_managed_enable_w;
    wire [3:0]  cfg_max_retry_w;
    wire [31:0] cfg_timeout_cfg_w;
    wire rst_core_n_w;
    wire rx_valid_w, rx_active_w;
    wire [7:0] rx_data_w;
    wire parser_rx_valid_w;
    wire poll_first_byte_w, poll_response_load_w;
    wire [7:0] poll_response_code_w;
    wire tx_ack_valid_w;
    wire [7:0] tx_ack_data_w;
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
    reg [31:0] lifetime_ack_count_q;
    reg        run_active_q;
    reg        run_done_q;
    reg        run_error_q;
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
    reg [1:0]  spi_byte_index_q;
    reg        poll_mode_q;
    reg        packet_pending_q;
    reg        pending_valid_q;
    reg        pending_header_error_q;
    reg        pending_length_error_q;
    reg        pending_crc_error_q;
    reg [15:0] pending_packet_id_q;
    reg [15:0] pending_payload_len_q;
    reg [7:0]  pending_pattern_type_q;
    reg        response_valid_q;
    reg [7:0]  response_code_q;
    reg        response_no_space_q;
    reg        commit_busy_q;
    reg [10:0] commit_rd_ptr_q;
    reg [7:0]  candidate_mem_q [0:MAX_ARQ_PAYLOAD_LEN-1];
    reg [7:0]  rx_fifo_data_q [0:RX_FIFO_DEPTH-1];
    reg        rx_fifo_last_q [0:RX_FIFO_DEPTH-1];
    reg [11:0] rx_fifo_wr_ptr_q;
    reg [11:0] rx_fifo_rd_ptr_q;
    reg [12:0] rx_fifo_count_q;
    reg [7:0]  rx_payload_data_q;
    reg        rx_payload_valid_q;
    reg        rx_payload_last_q;
    reg [31:0] rx_ack_commit_cnt_q;
    reg [31:0] rx_nack_drop_cnt_q;
    reg [31:0] rx_busy_hold_cnt_q;
    wire       candidate_store_w;
    wire       pending_checks_ok_w;
    wire [12:0] rx_fifo_space_w;
    wire       rx_payload_fire_w;
    wire       rx_output_load_w;
    wire [12:0] rx_fifo_count_after_load_w;
    wire       commit_has_byte_w;
    wire       rx_fifo_push_w;
    wire       commit_last_byte_w;

    assign rst_core_n_w = rst_n && !sw_reset_pulse_w;
    assign expected_packet_w = have_expected_q && (packet_id_w == expected_packet_id_q);
    assign duplicate_packet_w = have_last_acked_q && (packet_id_w == last_acked_packet_id_q);
    assign new_run_packet_w = (packet_id_w == 16'h0000) && !duplicate_packet_w &&
                              (!run_active_q || run_done_q);
    assign seq_error_w  = packet_done_w && have_expected_q &&
                          !expected_packet_w && !duplicate_packet_w && !new_run_packet_w;
    assign nack_event_w = ack_valid_w && !ack_ok_w;
    assign auto_run_reset_w = AUTO_RUN_RESET_EN && packet_done_w && ack_ok_w && new_run_packet_w;
    assign poll_first_byte_w = cfg_cpu_managed_enable_w && rx_valid_w &&
                               (spi_byte_index_q == 2'd0) && (rx_data_w == POLL_MAGIC);
    assign parser_rx_valid_w = rx_valid_w && !(cfg_cpu_managed_enable_w &&
                               (poll_mode_q || poll_first_byte_w));
    assign pending_checks_ok_w = pending_valid_q && !pending_header_error_q &&
                                 !pending_length_error_q && !pending_crc_error_q;
    assign rx_fifo_space_w = RX_FIFO_DEPTH_COUNT - rx_fifo_count_q;
    assign rx_payload_fire_w = rx_payload_valid_q && rx_payload_ready;
    assign rx_output_load_w = (!rx_payload_valid_q || rx_payload_ready) &&
                              (rx_fifo_count_q != 13'd0);
    assign rx_fifo_count_after_load_w = rx_fifo_count_q -
                                        (rx_output_load_w ? 13'd1 : 13'd0);
    assign commit_has_byte_w = commit_busy_q && (commit_rd_ptr_q < pending_payload_len_q[10:0]);
    assign rx_fifo_push_w = commit_has_byte_w &&
                            (rx_fifo_count_after_load_w < RX_FIFO_DEPTH_COUNT);
    assign commit_last_byte_w = rx_fifo_push_w &&
                                ((commit_rd_ptr_q + 11'd1) >= pending_payload_len_q[10:0]);
    assign candidate_store_w = cfg_cpu_managed_enable_w && payload_valid_w &&
                               !packet_pending_q && !commit_busy_q &&
                               (payload_index_w < MAX_ARQ_PAYLOAD_LEN);
    assign poll_response_code_w = response_valid_q ? response_code_q : RESP_BUSY;
    assign poll_response_load_w = cfg_cpu_managed_enable_w && poll_mode_q && rx_valid_w &&
                                  (spi_byte_index_q == 2'd1) && (rx_data_w == POLL_CMD);
    assign tx_ack_valid_w = cfg_cpu_managed_enable_w ? poll_response_load_w : ack_valid_w;
    assign tx_ack_data_w  = cfg_cpu_managed_enable_w ? poll_response_code_w : ack_data_w;
    assign rx_payload_valid = rx_payload_valid_q;
    assign rx_payload_data  = rx_payload_data_q;
    assign rx_payload_last  = rx_payload_last_q;
    assign status_w     = cfg_cpu_managed_enable_w ?
                           {17'h00000, cfg_cpu_managed_enable_w, response_no_space_q,
                            commit_busy_q, response_valid_q, pending_checks_ok_w,
                            packet_pending_q, (rx_fifo_count_q != 13'd0),
                            poll_mode_q, pending_crc_error_q, pending_length_error_q,
                            pending_header_error_q, (response_code_q == RESP_BUSY),
                            (response_code_q == RESP_NACK), (response_code_q == RESP_ACK),
                            rx_active_w} :
                           {24'h000000, run_error_q, run_done_q, run_active_q, error_seen_q,
                            last_nack_q, last_ack_ok_q, rx_active_w};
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
        .build_packet_pulse(build_packet_pulse_w), .send_once_pulse(send_once_pulse_w),
        .accept_packet_pulse(accept_packet_pulse_w),
        .retry_packet_pulse(retry_packet_pulse_w), .drop_packet_pulse(drop_packet_pulse_w),
        .poll_response_pulse(poll_response_pulse_w),
        .run_start_pulse(run_start_pulse_w), .run_abort_pulse(run_abort_pulse_w),
        .rx_ack_commit_pulse(rx_ack_commit_pulse_w), .rx_ack_only_pulse(rx_ack_only_pulse_w),
        .rx_nack_drop_pulse(rx_nack_drop_pulse_w), .rx_busy_hold_pulse(rx_busy_hold_pulse_w),
        .rx_clear_response_pulse(rx_clear_response_pulse_w),
        .cfg_payload_len(cfg_payload_len_w), .cfg_packet_num(cfg_packet_num_w),
        .cfg_pattern_type(cfg_pattern_type_w), .cfg_retry_enable(cfg_retry_enable_w),
        .cfg_cpu_managed_enable(cfg_cpu_managed_enable_w),
        .cfg_max_retry(cfg_max_retry_w), .cfg_spi_clock_div(cfg_spi_clock_div_w),
        .cfg_timeout_cfg(cfg_timeout_cfg_w),
        .status_value(status_w),
        .stat0(rx_packet_cnt_w), .stat1(ack_cnt_w), .stat2(nack_cnt_w), .stat3(crc_error_cnt_w),
        .stat4(header_error_cnt_w), .stat5(seq_error_cnt_w), .stat6(payload_error_cnt_w),
        .stat7(byte_error_cnt_w), .stat8(bit_error_cnt_w), .stat9(last_packet_id_w),
        .stat10(last_error_packet_id_w), .stat11(last_error_type_w),
        .stat12({16'h0000, run_ack_count_q}), .stat13(lifetime_ack_count_q),
        .stat14(cfg_cpu_managed_enable_w ?
                {3'b000, pending_header_error_q, pending_length_error_q, pending_crc_error_q,
                 pending_valid_q, response_no_space_q, response_code_q,
                 pending_packet_id_q} :
                {13'h0000, run_error_q, run_done_q, run_active_q, expected_packet_id_q}),
        .stat15(cfg_cpu_managed_enable_w ?
                {13'h0000, packet_pending_q, response_valid_q, commit_busy_q,
                 pending_payload_len_q} :
                {16'h0000, last_acked_packet_id_q}),
        .stat16({19'h00000, rx_fifo_count_q}),
        .stat17({19'h00000, rx_fifo_space_w}),
        .stat18(rx_ack_commit_cnt_q),
        .stat19({rx_busy_hold_cnt_q[15:0], rx_nack_drop_cnt_q[15:0]})
    );

    spi_slave_phy u_slave_phy (
        .clk(clk), .rst_n(rst_core_n_w),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .rx_valid(rx_valid_w), .rx_data(rx_data_w), .rx_active(rx_active_w),
        .tx_ack_valid(tx_ack_valid_w), .tx_ack_data(tx_ack_data_w)
    );

    rx_packet_parser #(.MAX_PAYLOAD_LEN(MAX_ARQ_PAYLOAD_LEN)) u_parser (
        .clk(clk), .rst_n(rst_core_n_w), .cs_active(rx_active_w),
        .rx_valid(parser_rx_valid_w), .rx_data(rx_data_w),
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
        .packet_done(packet_done_w),
        .ack_event(cfg_cpu_managed_enable_w ?
                   (poll_response_load_w && (poll_response_code_w == RESP_ACK)) :
                   (ack_valid_w && ack_ok_w)),
        .nack_event(cfg_cpu_managed_enable_w ?
                    (poll_response_load_w && (poll_response_code_w == RESP_NACK)) :
                    nack_event_w),
        .crc_error(crc_error_w), .header_error(header_error_w || length_error_w),
        .seq_error(cfg_cpu_managed_enable_w ? 1'b0 : seq_error_w),
        .payload_error(cfg_cpu_managed_enable_w ? 1'b0 : payload_error_w),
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
            spi_byte_index_q      <= 2'd0;
            poll_mode_q           <= 1'b0;
            packet_pending_q      <= 1'b0;
            pending_valid_q       <= 1'b0;
            pending_header_error_q <= 1'b0;
            pending_length_error_q <= 1'b0;
            pending_crc_error_q   <= 1'b0;
            pending_packet_id_q   <= 16'h0000;
            pending_payload_len_q <= 16'h0000;
            pending_pattern_type_q <= 8'h00;
            response_valid_q      <= 1'b0;
            response_code_q       <= RESP_BUSY;
            response_no_space_q   <= 1'b0;
            commit_busy_q         <= 1'b0;
            commit_rd_ptr_q       <= 11'h000;
            rx_fifo_wr_ptr_q      <= 12'h000;
            rx_fifo_rd_ptr_q      <= 12'h000;
            rx_fifo_count_q       <= 13'h0000;
            rx_payload_data_q     <= 8'h00;
            rx_payload_valid_q    <= 1'b0;
            rx_payload_last_q     <= 1'b0;
            rx_ack_commit_cnt_q   <= 32'h0000_0000;
            rx_nack_drop_cnt_q    <= 32'h0000_0000;
            rx_busy_hold_cnt_q    <= 32'h0000_0000;
        end else if (sw_reset_pulse_w || clear_stats_pulse_w) begin
            spi_byte_index_q      <= 2'd0;
            poll_mode_q           <= 1'b0;
            packet_pending_q      <= 1'b0;
            pending_valid_q       <= 1'b0;
            pending_header_error_q <= 1'b0;
            pending_length_error_q <= 1'b0;
            pending_crc_error_q   <= 1'b0;
            pending_packet_id_q   <= 16'h0000;
            pending_payload_len_q <= 16'h0000;
            pending_pattern_type_q <= 8'h00;
            response_valid_q      <= 1'b0;
            response_code_q       <= RESP_BUSY;
            response_no_space_q   <= 1'b0;
            commit_busy_q         <= 1'b0;
            commit_rd_ptr_q       <= 11'h000;
            rx_fifo_wr_ptr_q      <= 12'h000;
            rx_fifo_rd_ptr_q      <= 12'h000;
            rx_fifo_count_q       <= 13'h0000;
            rx_payload_data_q     <= 8'h00;
            rx_payload_valid_q    <= 1'b0;
            rx_payload_last_q     <= 1'b0;
            rx_ack_commit_cnt_q   <= 32'h0000_0000;
            rx_nack_drop_cnt_q    <= 32'h0000_0000;
            rx_busy_hold_cnt_q    <= 32'h0000_0000;
        end else begin
            if (!rx_active_w) begin
                spi_byte_index_q <= 2'd0;
                poll_mode_q      <= 1'b0;
            end else if (rx_valid_w) begin
                if (spi_byte_index_q == 2'd0) begin
                    poll_mode_q <= cfg_cpu_managed_enable_w && (rx_data_w == POLL_MAGIC);
                end
                if (spi_byte_index_q != 2'd3) begin
                    spi_byte_index_q <= spi_byte_index_q + 2'd1;
                end
            end

            if (rx_output_load_w) begin
                rx_payload_data_q  <= rx_fifo_data_q[rx_fifo_rd_ptr_q];
                rx_payload_last_q  <= rx_fifo_last_q[rx_fifo_rd_ptr_q];
                rx_payload_valid_q <= 1'b1;
                rx_fifo_rd_ptr_q <= rx_fifo_rd_ptr_q + 12'd1;
            end else if (rx_payload_fire_w) begin
                rx_payload_valid_q <= 1'b0;
            end
            if (rx_fifo_push_w) begin
`ifndef SYNTHESIS
                if ($test$plusargs("TRACE_ARQ_PAYLOAD") && (rx_fifo_wr_ptr_q < 12'd16)) begin
                    $display("TRACE_RX_PUSH wr=%0d rd=%0d data=0x%02x",
                             rx_fifo_wr_ptr_q, commit_rd_ptr_q, candidate_mem_q[commit_rd_ptr_q]);
                end
`endif
                rx_fifo_data_q[rx_fifo_wr_ptr_q] <= candidate_mem_q[commit_rd_ptr_q];
                rx_fifo_last_q[rx_fifo_wr_ptr_q] <= commit_last_byte_w;
                rx_fifo_wr_ptr_q <= rx_fifo_wr_ptr_q + 12'd1;
                commit_rd_ptr_q  <= commit_rd_ptr_q + 11'd1;
            end
            rx_fifo_count_q <= rx_fifo_count_q -
                               (rx_output_load_w ? 13'd1 : 13'd0) +
                               (rx_fifo_push_w ? 13'd1 : 13'd0);

            if (cfg_cpu_managed_enable_w && candidate_store_w) begin
`ifndef SYNTHESIS
                if ($test$plusargs("TRACE_ARQ_PAYLOAD") && (payload_index_w < 16'd16)) begin
                    $display("TRACE_RX_STORE idx=%0d data=0x%02x",
                             payload_index_w, payload_data_w);
                end
`endif
                candidate_mem_q[payload_index_w[9:0]] <= payload_data_w;
            end

            if (cfg_cpu_managed_enable_w && packet_done_w) begin
                if (!packet_pending_q && !commit_busy_q) begin
                    packet_pending_q       <= 1'b1;
                    pending_valid_q        <= !(header_error_w || length_error_w || crc_error_w);
                    pending_header_error_q <= header_error_w;
                    pending_length_error_q <= length_error_w;
                    pending_crc_error_q    <= crc_error_w;
                    pending_packet_id_q    <= packet_id_w;
                    pending_payload_len_q  <= payload_len_w;
                    pending_pattern_type_q <= pattern_type_w;
                    response_valid_q       <= 1'b0;
                    response_code_q        <= RESP_BUSY;
                    response_no_space_q    <= 1'b0;
                end else begin
                    response_valid_q       <= 1'b1;
                    response_code_q        <= RESP_BUSY;
                    response_no_space_q    <= 1'b1;
                end
            end

            if (commit_last_byte_w || (commit_busy_q && (pending_payload_len_q == 16'h0000))) begin
                commit_busy_q      <= 1'b0;
                commit_rd_ptr_q    <= 11'h000;
                packet_pending_q   <= 1'b0;
                response_valid_q   <= 1'b1;
                response_code_q    <= RESP_ACK;
                response_no_space_q <= 1'b0;
            end

            if (cfg_cpu_managed_enable_w && rx_clear_response_pulse_w) begin
                response_valid_q    <= 1'b0;
                response_code_q     <= RESP_BUSY;
                response_no_space_q <= 1'b0;
            end else if (cfg_cpu_managed_enable_w && rx_busy_hold_pulse_w) begin
                response_valid_q    <= 1'b1;
                response_code_q     <= RESP_BUSY;
                rx_busy_hold_cnt_q  <= rx_busy_hold_cnt_q + 32'h0000_0001;
            end else if (cfg_cpu_managed_enable_w && rx_nack_drop_pulse_w) begin
                packet_pending_q    <= 1'b0;
                commit_busy_q       <= 1'b0;
                commit_rd_ptr_q     <= 11'h000;
                response_valid_q    <= 1'b1;
                response_code_q     <= RESP_NACK;
                response_no_space_q <= 1'b0;
                rx_nack_drop_cnt_q  <= rx_nack_drop_cnt_q + 32'h0000_0001;
            end else if (cfg_cpu_managed_enable_w && rx_ack_only_pulse_w) begin
                if (packet_pending_q && pending_checks_ok_w) begin
                    packet_pending_q    <= 1'b0;
                    response_valid_q    <= 1'b1;
                    response_code_q     <= RESP_ACK;
                    response_no_space_q <= 1'b0;
                end else begin
                    response_valid_q    <= 1'b1;
                    response_code_q     <= RESP_NACK;
                    rx_nack_drop_cnt_q  <= rx_nack_drop_cnt_q + 32'h0000_0001;
                end
            end else if (cfg_cpu_managed_enable_w && rx_ack_commit_pulse_w) begin
                if (packet_pending_q && pending_checks_ok_w &&
                    (rx_fifo_space_w >= {2'b00, pending_payload_len_q[10:0]})) begin
                    response_valid_q    <= (pending_payload_len_q == 16'h0000);
                    response_code_q     <= (pending_payload_len_q == 16'h0000) ? RESP_ACK : RESP_BUSY;
                    response_no_space_q <= 1'b0;
                    rx_ack_commit_cnt_q <= rx_ack_commit_cnt_q + 32'h0000_0001;
                    if (pending_payload_len_q == 16'h0000) begin
                        packet_pending_q <= 1'b0;
                    end else begin
                        commit_busy_q   <= 1'b1;
                        commit_rd_ptr_q <= 11'h000;
                    end
                end else begin
                    response_valid_q    <= 1'b1;
                    response_code_q     <= RESP_BUSY;
                    response_no_space_q <= 1'b1;
                end
            end
        end
    end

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
            lifetime_ack_count_q <= 32'h0000_0000;
            run_active_q         <= 1'b0;
            run_done_q           <= 1'b0;
            run_error_q          <= 1'b0;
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
            if (clear_stats_pulse_w) begin
                lifetime_ack_count_q <= 32'h0000_0000;
            end
            run_active_q         <= 1'b0;
            run_done_q           <= 1'b0;
            run_error_q          <= 1'b0;
        end else if (!cfg_cpu_managed_enable_w && run_start_pulse_w) begin
            expected_packet_id_q <= 16'h0000;
            have_expected_q      <= 1'b1;
            last_acked_packet_id_q <= 16'h0000;
            have_last_acked_q      <= 1'b0;
            seq_error_q          <= 1'b0;
            last_ack_ok_q        <= 1'b0;
            last_nack_q          <= 1'b0;
            error_seen_q         <= 1'b0;
            run_ack_count_q      <= 16'h0000;
            run_active_q         <= 1'b1;
            run_done_q           <= 1'b0;
            run_error_q          <= 1'b0;
        end else if (!cfg_cpu_managed_enable_w && run_abort_pulse_w) begin
            expected_packet_id_q <= 16'h0000;
            have_expected_q      <= 1'b0;
            last_acked_packet_id_q <= 16'h0000;
            have_last_acked_q      <= 1'b0;
            seq_error_q          <= 1'b0;
            last_ack_ok_q        <= 1'b0;
            last_nack_q          <= 1'b0;
            error_seen_q         <= 1'b0;
            run_ack_count_q      <= 16'h0000;
            run_active_q         <= 1'b0;
            run_done_q           <= 1'b0;
            run_error_q          <= 1'b0;
        end else if (!cfg_cpu_managed_enable_w) begin
            if (packet_done_w) begin
                seq_error_q   <= seq_error_w;
                if (auto_run_reset_w) begin
                    expected_packet_id_q <= 16'h0001;
                    have_expected_q      <= 1'b1;
                    last_acked_packet_id_q <= 16'h0000;
                    have_last_acked_q      <= 1'b1;
                    seq_error_q          <= 1'b0;
                    last_ack_ok_q        <= ack_ok_w;
                    last_nack_q          <= !ack_ok_w;
                    error_seen_q         <= 1'b0;
                    run_ack_count_q      <= 16'h0001;
                    lifetime_ack_count_q <= lifetime_ack_count_q + 32'h0000_0001;
                    run_active_q         <= (RUN_PACKET_NUM > 16'd1);
                    run_done_q           <= (RUN_PACKET_NUM <= 16'd1);
                    run_error_q          <= !ack_ok_w;
                end else begin
                    last_ack_ok_q <= ack_ok_w;
                    last_nack_q   <= !ack_ok_w;
                end
                if (!ack_ok_w) begin
                    error_seen_q <= 1'b1;
                    run_error_q  <= 1'b1;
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
                        lifetime_ack_count_q <= lifetime_ack_count_q + 32'h0000_0001;
                        run_active_q         <= (RUN_PACKET_NUM > 16'd1);
                        run_done_q           <= (RUN_PACKET_NUM <= 16'd1);
                        run_error_q          <= 1'b0;
                    end else begin
                        expected_packet_id_q <= packet_id_w + 16'h0001;
                        have_expected_q      <= 1'b1;
                        last_acked_packet_id_q <= packet_id_w;
                        have_last_acked_q      <= 1'b1;
                        run_ack_count_q      <= run_ack_count_q + 16'h0001;
                        lifetime_ack_count_q <= lifetime_ack_count_q + 32'h0000_0001;
                        if ((RUN_PACKET_NUM != 16'd0) &&
                            ((run_ack_count_q + 16'h0001) >= RUN_PACKET_NUM)) begin
                            run_done_q   <= 1'b1;
                            run_active_q <= 1'b0;
                        end
                    end
                end
            end
        end
    end

endmodule
