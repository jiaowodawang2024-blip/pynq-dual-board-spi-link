//------------------------------------------------------------------------------
// spi_link_tx_top.v
//
// FPGA-A SPI master link-test top. It builds deterministic packets, sends them
// over SPI, receives ACK/NACK bytes, and counts link-test events.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_link_tx_top #(
    parameter [15:0] FIXED_SPI_CLOCK_DIV = 16'd1
) (
    input             clk,
    input             rst_n,
    input             reg_wr_en,
    input      [7:0]  reg_wr_addr,
    input      [31:0] reg_wr_data,
    input             reg_rd_en,
    input      [7:0]  reg_rd_addr,
    output     [31:0] reg_rd_data,
    output            spi_cs_n,
    output            spi_sclk,
    output            spi_mosi,
    input             spi_miso,
    input      [7:0]  tx_payload_data,
    input             tx_payload_valid,
    output            tx_payload_ready,
    output            tx_payload_active,
    output     [31:0] debug_status
);
    localparam ST_IDLE         = 4'd0;
    localparam ST_START_PKT    = 4'd1;
    localparam ST_START_ATT    = 4'd2;
    localparam ST_SEND_PKT     = 4'd3;
    localparam ST_ACK_SEND     = 4'd4;
    localparam ST_ACK_WAIT     = 4'd5;
    localparam ST_RESULT       = 4'd6;
    localparam ST_DONE         = 4'd7;
    localparam ST_CPU_BUILD    = 4'd8;
    localparam ST_CPU_READY    = 4'd9;
    localparam ST_CPU_SEND     = 4'd10;
    localparam ST_CPU_ACK_SEND = 4'd11;
    localparam ST_CPU_ACK_WAIT = 4'd12;
    localparam ST_CPU_RESULT   = 4'd13;
    localparam ST_CPU_POLL     = 4'd14;
    localparam ST_CFG_CHECK    = 4'd15;
    localparam ACK_TURNAROUND_CYCLES = 8'd64;
    localparam CPU_POLL_TURNAROUND_CYCLES = 8'd64;
    localparam [15:0] CPU_POLL_RESPONSE_MIN_DIV = 16'd6;
    localparam TEST_TIME_LIMIT_CYCLES = 32'd2600000;
    localparam TX_INPUT_BUFFER_DEPTH = 4096;
    localparam [12:0] TX_INPUT_BUFFER_DEPTH_COUNT = 13'd4096;
    localparam PACKET_BUFFER_DEPTH = TX_INPUT_BUFFER_DEPTH;
    localparam MAX_ARQ_PAYLOAD_LEN = 16'd1024;
    localparam POLL_MAGIC = 8'hC3;
    localparam POLL_CMD   = 8'hA7;
    localparam POLL_DUMMY = 8'h00;
    localparam RESP_ACK   = 8'h79;
    localparam RESP_NACK  = 8'h1F;
    localparam RESP_BUSY  = 8'h3C;

    reg [3:0]  state_q, state_d;
    reg        auto_result_entry_d;
    reg        cpu_result_entry_d;
    reg [15:0] current_packet_id_q, current_packet_id_d;
    reg [15:0] packets_done_q, packets_done_d;
    reg [15:0] packets_left_q, packets_left_d;
    reg        current_packet_is_last_q, current_packet_is_last_d;
    reg [3:0]  retry_count_q, retry_count_d;
    reg        test_done_q, test_done_d;
    reg        error_q, error_d;
    reg        builder_start_q, builder_start_d;
    reg        use_ack_byte_q, use_ack_byte_d;
    reg        last_ack_ok_q, last_ack_ok_d;
    reg        last_nack_q, last_nack_d;
    reg        last_busy_q, last_busy_d;
    reg        last_timeout_q, last_timeout_d;
    reg        last_invalid_q, last_invalid_d;
    reg [31:0] timeout_cnt_q, timeout_cnt_d;
    reg [31:0] timeout_rem_q, timeout_rem_d;
    reg        timeout_hit_q, timeout_hit_d;
    reg [15:0] last_fail_packet_id_q, last_fail_packet_id_d;
    reg [31:0] last_rx_status_q, last_rx_status_d;
    reg        ack_gap_active_q, ack_gap_active_d;
    reg [7:0]  ack_gap_cnt_q, ack_gap_cnt_d;
    reg [7:0]  ack_shift_q, ack_shift_d;
    reg [3:0]  ack_bit_count_q, ack_bit_count_d;
    reg        ack_dummy_sent_q, ack_dummy_sent_d;
    reg        packet_done_is_last_q, packet_done_is_last_d;
    reg        cfg_check_cpu_q, cfg_check_cpu_d;
    reg [15:0] active_payload_len_q, active_payload_len_d;
    reg [15:0] active_packet_num_q, active_packet_num_d;
    reg [7:0]  active_pattern_type_q, active_pattern_type_d;
    reg        active_retry_enable_q, active_retry_enable_d;
    reg [3:0]  active_max_retry_q, active_max_retry_d;
    reg [15:0] active_spi_clock_div_q, active_spi_clock_div_d;
    reg [31:0] active_timeout_cfg_q, active_timeout_cfg_d;
    reg [31:0] elapsed_cycle_cnt_q;
    reg [31:0] last_test_cycles_q;
    reg [31:0] max_test_cycles_q;
    reg [31:0] over_time_limit_cnt_q;
    reg        test_cycles_captured_q;
    reg        packet_ready_q, packet_ready_d;
    reg        packet_sent_q, packet_sent_d;
    reg        result_ready_q, result_ready_d;
    reg        cpu_build_active_q, cpu_build_active_d;
    reg [12:0] packet_len_q, packet_len_d;
    reg [12:0] build_wr_ptr_q, build_wr_ptr_d;
    reg [12:0] packet_last_wr_idx_q, packet_last_wr_idx_d;
    reg [12:0] send_rd_ptr_q, send_rd_ptr_d;
    reg [2:0]  cpu_send_phase_q, cpu_send_phase_d;
    reg [2:0]  cpu_hdr_idx_q, cpu_hdr_idx_d;
    reg [15:0] cpu_crc_q, cpu_crc_d;
    reg [1:0]  poll_tx_idx_q, poll_tx_idx_d;
    reg [1:0]  poll_rx_idx_q, poll_rx_idx_d;
    reg [11:0] packet_mem_rd_addr_q, packet_mem_rd_addr_d;
    reg [11:0] packet_mem_wr_addr_q, packet_mem_wr_addr_d;
    reg [11:0] packet_mem_wr_addr_pipe_q;
    reg [7:0]  packet_mem_wr_data_q;
    reg        packet_mem_we_q;
    reg [7:0]  packet_mem_rd_data_q;
    (* ram_style = "block" *)
    reg [7:0]  packet_mem_q [0:PACKET_BUFFER_DEPTH-1];

    wire start_test_pulse_w, clear_stats_pulse_w, sw_reset_pulse_w;
    wire build_packet_pulse_w, send_once_pulse_w, accept_packet_pulse_w;
    wire retry_packet_pulse_w, drop_packet_pulse_w, poll_response_pulse_w;
    wire run_start_pulse_w, run_abort_pulse_w;
    wire rx_ack_commit_pulse_w, rx_ack_only_pulse_w, rx_nack_drop_pulse_w;
    wire rx_busy_hold_pulse_w, rx_clear_response_pulse_w;
    wire [15:0] cfg_payload_len_w, cfg_packet_num_w, cfg_spi_clock_div_w;
    wire [7:0]  cfg_pattern_type_w;
    wire        cfg_retry_enable_w;
    wire        cfg_cpu_managed_enable_w;
    wire [3:0]  cfg_max_retry_w;
    wire [31:0] cfg_timeout_cfg_w;
    wire rst_core_n_w;
    wire builder_valid_w, builder_ready_w, builder_last_w, builder_busy_w, builder_done_w;
    wire [7:0] builder_data_w;
    wire phy_tx_valid_w, phy_tx_ready_w, phy_tx_last_w;
    wire [7:0] phy_tx_data_w;
    wire phy_rx_valid_w;
    wire [7:0] phy_rx_data_w;
    wire phy_rx_sample_valid_w, phy_rx_sample_bit_w;
    wire timeout_hit_w, timeout_reached_w;
    wire ack_sample_en_w, ack_seq_valid_w, ack_seq_ack_w, ack_seq_nack_w;
    wire ack_dummy_valid_w, ack_dummy_accept_w;
    wire cpu_builder_fire_w, cpu_send_valid_w, cpu_send_accept_w, cpu_send_last_w;
    wire cpu_send_busy_w, cpu_build_busy_w, cpu_busy_w;
    wire cpu_poll_valid_w, cpu_poll_accept_w, cpu_poll_last_w;
    wire cpu_poll_response_byte_w;
    wire [7:0] cpu_send_data_w, cpu_poll_data_w, cpu_crc_data_w;
    wire [15:0] cpu_crc_next_w;
    wire [15:0] phy_clock_div_w;
    wire cpu_crc_advance_w;
    wire [7:0] ack_shift_next_w;
    wire packet_event_w, attempt_event_w, ack_event_w, nack_event_w;
    wire timeout_event_w, retry_event_w, max_retry_fail_event_w, final_fail_event_w;
    wire test_start_event_w;
    wire [31:0] tx_packet_cnt_w, tx_attempt_cnt_w, ack_cnt_w, nack_cnt_w;
    wire [31:0] timeout_cnt_w, retry_cnt_w, max_retry_fail_cnt_w;
    wire [31:0] status_w;
    wire [12:0] tx_buffer_level_w, tx_buffer_space_w;
    wire [7:0]  last_response_code_w;
    wire [31:0] timeout_limit_w;

    assign rst_core_n_w = rst_n && !sw_reset_pulse_w;
    assign timeout_hit_w = timeout_hit_q;
    assign timeout_limit_w = (active_timeout_cfg_q == 32'h0) ? 32'd1 : active_timeout_cfg_q;
    assign timeout_reached_w = (timeout_rem_q == 32'h0000_0000);
    assign test_start_event_w = (state_q == ST_IDLE) && start_test_pulse_w;
    assign ack_dummy_valid_w = use_ack_byte_q && !ack_dummy_sent_q;
    assign ack_dummy_accept_w = ack_dummy_valid_w && phy_tx_ready_w;
    assign tx_payload_ready = cfg_cpu_managed_enable_w && cpu_build_active_q;
    assign tx_payload_active = cfg_cpu_managed_enable_w &&
                               (packet_ready_q || (state_q == ST_CPU_BUILD) ||
                                (state_q == ST_CPU_SEND) || (state_q == ST_CPU_POLL));
    assign cpu_builder_fire_w = tx_payload_valid && tx_payload_ready;
    assign cpu_send_valid_w = cfg_cpu_managed_enable_w && (state_q == ST_CPU_SEND);
    assign cpu_send_accept_w = cpu_send_valid_w && phy_tx_ready_w;
    assign cpu_send_last_w = (cpu_send_phase_q == 3'd3);
    assign cpu_build_busy_w = (state_q == ST_CPU_BUILD);
    assign cpu_send_busy_w = (state_q == ST_CPU_SEND);
    assign cpu_busy_w = cfg_cpu_managed_enable_w &&
                        ((state_q == ST_CPU_BUILD) || (state_q == ST_CPU_SEND) ||
                         (state_q == ST_CPU_POLL));
    assign builder_ready_w = cfg_cpu_managed_enable_w ? 1'b0 :
                             (phy_tx_ready_w && !use_ack_byte_q);
    assign cpu_poll_valid_w = cfg_cpu_managed_enable_w && (state_q == ST_CPU_POLL) &&
                              (poll_tx_idx_q < 2'd3) &&
                              ((poll_tx_idx_q < 2'd2) ||
                               (ack_gap_cnt_q >= CPU_POLL_TURNAROUND_CYCLES));
    assign cpu_poll_accept_w = cpu_poll_valid_w && phy_tx_ready_w;
    assign cpu_poll_last_w = (poll_tx_idx_q == 2'd2);
    assign cpu_poll_response_byte_w = (state_q == ST_CPU_POLL) &&
                                      (poll_tx_idx_q == 2'd2) &&
                                      (ack_gap_cnt_q >= CPU_POLL_TURNAROUND_CYCLES);
    assign phy_clock_div_w = FIXED_SPI_CLOCK_DIV;
    assign cpu_poll_data_w = (poll_tx_idx_q == 2'd0) ? POLL_MAGIC :
                             (poll_tx_idx_q == 2'd1) ? POLL_CMD : POLL_DUMMY;
    assign cpu_send_data_w = (cpu_send_phase_q == 3'd0) ?
                             ((cpu_hdr_idx_q == 3'd0) ? 8'hA5 :
                              (cpu_hdr_idx_q == 3'd1) ? 8'h5A :
                              (cpu_hdr_idx_q == 3'd2) ? current_packet_id_q[15:8] :
                              (cpu_hdr_idx_q == 3'd3) ? current_packet_id_q[7:0] :
                             (cpu_hdr_idx_q == 3'd4) ? active_payload_len_q[15:8] :
                             (cpu_hdr_idx_q == 3'd5) ? active_payload_len_q[7:0] :
                                                         active_pattern_type_q) :
                             (cpu_send_phase_q == 3'd1) ? packet_mem_rd_data_q :
                             (cpu_send_phase_q == 3'd2) ? cpu_crc_q[15:8] : cpu_crc_q[7:0];
    assign cpu_crc_data_w = cpu_send_data_w;
    assign cpu_crc_advance_w = cpu_send_accept_w &&
                               ((cpu_send_phase_q == 3'd0) || (cpu_send_phase_q == 3'd1));
    assign phy_tx_valid_w = cfg_cpu_managed_enable_w ?
                            ((state_q == ST_CPU_POLL) ? cpu_poll_valid_w : cpu_send_valid_w) :
                            (use_ack_byte_q ? ack_dummy_valid_w : builder_valid_w);
    assign phy_tx_data_w  = cfg_cpu_managed_enable_w ?
                            ((state_q == ST_CPU_POLL) ? cpu_poll_data_w : cpu_send_data_w) :
                            (use_ack_byte_q ? 8'hFF : builder_data_w);
    assign phy_tx_last_w  = cfg_cpu_managed_enable_w ?
                            ((state_q == ST_CPU_POLL) ? cpu_poll_last_w : cpu_send_last_w) :
                            (use_ack_byte_q ? 1'b1 : 1'b0);
    assign status_w       = {16'h0000, cfg_cpu_managed_enable_w,
                             (state_q == ST_CPU_POLL), cpu_send_busy_w, cpu_build_busy_w,
                             last_invalid_q, last_busy_q, last_timeout_q, last_nack_q,
                             last_ack_ok_q, result_ready_q, packet_sent_q, packet_ready_q,
                             ((state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT) ||
                              (state_q == ST_CPU_POLL)),
                             error_q, test_done_q,
                             cfg_cpu_managed_enable_w ? cpu_busy_w :
                             ((state_q != ST_IDLE) && (state_q != ST_DONE))};
    assign debug_status   = status_w;
    assign tx_buffer_level_w = packet_ready_q ? packet_len_q :
                               ((state_q == ST_CPU_BUILD) ? build_wr_ptr_q : 13'd0);
    assign tx_buffer_space_w = TX_INPUT_BUFFER_DEPTH_COUNT - tx_buffer_level_w;
    assign last_response_code_w = last_rx_status_q[7:0];

    assign ack_sample_en_w = use_ack_byte_q && phy_rx_sample_valid_w;
    assign ack_shift_next_w = {ack_shift_q[6:0], phy_rx_sample_bit_w};
    assign ack_seq_valid_w = ack_sample_en_w && (ack_bit_count_q >= 4'd7);
    assign ack_seq_ack_w = ack_seq_valid_w && (ack_shift_next_w == 8'h79);
    assign ack_seq_nack_w = ack_seq_valid_w && (ack_shift_next_w == 8'h1F);

    assign packet_event_w = (!cfg_cpu_managed_enable_w && (state_q == ST_START_PKT)) ||
                            (cfg_cpu_managed_enable_w && (state_q == ST_CPU_RESULT) &&
                             (accept_packet_pulse_w || drop_packet_pulse_w));
    assign attempt_event_w = (!cfg_cpu_managed_enable_w && (state_q == ST_START_ATT)) ||
                             (cfg_cpu_managed_enable_w && (state_q == ST_CPU_READY) &&
                              send_once_pulse_w) ||
                             (cfg_cpu_managed_enable_w && (state_q == ST_CPU_RESULT) &&
                              retry_packet_pulse_w);
    assign ack_event_w = cfg_cpu_managed_enable_w ?
                         ((state_q == ST_CPU_POLL) && phy_rx_valid_w &&
                          cpu_poll_response_byte_w && (phy_rx_data_w == RESP_ACK)) :
                         ack_seq_ack_w;
    assign nack_event_w = cfg_cpu_managed_enable_w ?
                          ((state_q == ST_CPU_POLL) && phy_rx_valid_w &&
                           cpu_poll_response_byte_w && (phy_rx_data_w == RESP_NACK)) :
                          ack_seq_nack_w;
    assign timeout_event_w = (((state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT) ||
                               (state_q == ST_CPU_ACK_SEND) || (state_q == ST_CPU_ACK_WAIT)) && timeout_hit_w) ||
                             (((state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT) ||
                               (state_q == ST_CPU_ACK_SEND) || (state_q == ST_CPU_ACK_WAIT)) &&
                              use_ack_byte_q && phy_rx_valid_w &&
                              (phy_rx_data_w != 8'h79) && (phy_rx_data_w != 8'h1F)) ||
                             (cfg_cpu_managed_enable_w && (state_q == ST_CPU_POLL) &&
                             (timeout_hit_w ||
                               (phy_rx_valid_w && cpu_poll_response_byte_w &&
                                (phy_rx_data_w != RESP_ACK) &&
                                (phy_rx_data_w != RESP_NACK) &&
                                (phy_rx_data_w != RESP_BUSY))));
    assign retry_event_w = (state_q == ST_RESULT) && active_retry_enable_q &&
                           (last_nack_q || last_timeout_q) && (retry_count_q < active_max_retry_q) ||
                           (cfg_cpu_managed_enable_w && (state_q == ST_CPU_RESULT) &&
                            retry_packet_pulse_w && packet_ready_q);
    assign max_retry_fail_event_w = (state_q == ST_RESULT) && active_retry_enable_q &&
                                    (last_nack_q || last_timeout_q) && (retry_count_q >= active_max_retry_q) ||
                                    (cfg_cpu_managed_enable_w && (state_q == ST_CPU_RESULT) &&
                                     drop_packet_pulse_w &&
                                     (last_nack_q || last_timeout_q || last_invalid_q));
    assign final_fail_event_w = (state_q == ST_RESULT) && (last_nack_q || last_timeout_q) &&
                                (!active_retry_enable_q || (retry_count_q >= active_max_retry_q));

    simple_reg_if #(
        .IS_TX(1),
        .FIXED_SPI_CLOCK_DIV(FIXED_SPI_CLOCK_DIV)
    ) u_reg_if (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(reg_wr_en), .reg_wr_addr(reg_wr_addr), .reg_wr_data(reg_wr_data),
        .reg_rd_en(reg_rd_en), .reg_rd_addr(reg_rd_addr), .reg_rd_data(reg_rd_data),
        .start_test_pulse(start_test_pulse_w),
        .clear_stats_pulse(clear_stats_pulse_w),
        .sw_reset_pulse(sw_reset_pulse_w),
        .build_packet_pulse(build_packet_pulse_w),
        .send_once_pulse(send_once_pulse_w),
        .accept_packet_pulse(accept_packet_pulse_w),
        .retry_packet_pulse(retry_packet_pulse_w),
        .drop_packet_pulse(drop_packet_pulse_w),
        .poll_response_pulse(poll_response_pulse_w),
        .run_start_pulse(run_start_pulse_w),
        .run_abort_pulse(run_abort_pulse_w),
        .rx_ack_commit_pulse(rx_ack_commit_pulse_w),
        .rx_ack_only_pulse(rx_ack_only_pulse_w),
        .rx_nack_drop_pulse(rx_nack_drop_pulse_w),
        .rx_busy_hold_pulse(rx_busy_hold_pulse_w),
        .rx_clear_response_pulse(rx_clear_response_pulse_w),
        .cfg_payload_len(cfg_payload_len_w),
        .cfg_packet_num(cfg_packet_num_w),
        .cfg_pattern_type(cfg_pattern_type_w),
        .cfg_retry_enable(cfg_retry_enable_w),
        .cfg_cpu_managed_enable(cfg_cpu_managed_enable_w),
        .cfg_max_retry(cfg_max_retry_w),
        .cfg_spi_clock_div(cfg_spi_clock_div_w),
        .cfg_timeout_cfg(cfg_timeout_cfg_w),
        .status_value(status_w),
        .stat0(tx_packet_cnt_w), .stat1(tx_attempt_cnt_w), .stat2(ack_cnt_w), .stat3(nack_cnt_w),
        .stat4(timeout_cnt_w), .stat5(retry_cnt_w), .stat6(max_retry_fail_cnt_w),
        .stat7({16'h0000, current_packet_id_q}), .stat8({16'h0000, last_fail_packet_id_q}),
        .stat9(last_rx_status_q), .stat10(last_test_cycles_q), .stat11(max_test_cycles_q),
        .stat12(over_time_limit_cnt_q),
        .stat13({19'h00000, tx_buffer_level_w}),
        .stat14({19'h00000, tx_buffer_space_w}),
        .stat15({24'h000000, last_response_code_w}),
        .stat16(32'h0000_0000), .stat17(32'h0000_0000),
        .stat18(32'h0000_0000), .stat19(32'h0000_0000)
    );

    tx_packet_builder u_builder (
        .clk(clk), .rst_n(rst_core_n_w), .start(builder_start_q),
        .packet_id(current_packet_id_q), .payload_len(active_payload_len_q), .pattern_type(active_pattern_type_q),
        .tx_valid(builder_valid_w), .tx_ready(builder_ready_w), .tx_data(builder_data_w), .tx_last(builder_last_w),
        .busy(builder_busy_w), .done(builder_done_w)
    );

    crc16_ccitt u_cpu_crc_step (
        .crc_in(cpu_crc_q),
        .data_in(cpu_crc_data_w),
        .crc_out(cpu_crc_next_w)
    );

    spi_master_phy #(
        .SPI_CLOCK_DIV(FIXED_SPI_CLOCK_DIV)
    ) u_master_phy (
        .clk(clk), .rst_n(rst_core_n_w), .tx_valid(phy_tx_valid_w), .tx_ready(phy_tx_ready_w),
        .tx_data(phy_tx_data_w), .tx_last(phy_tx_last_w), .tx_done(), .rx_valid(phy_rx_valid_w),
        .rx_data(phy_rx_data_w), .rx_sample_valid(phy_rx_sample_valid_w),
        .rx_sample_bit(phy_rx_sample_bit_w), .clock_div(16'h0000),
        .cs_n(spi_cs_n), .sclk(spi_sclk), .mosi(spi_mosi), .miso(spi_miso)
    );

    tx_stat_counter u_stat (
        .clk(clk), .rst_n(rst_core_n_w), .clear(clear_stats_pulse_w),
        .packet_event(packet_event_w), .attempt_event(attempt_event_w),
        .ack_event(ack_event_w), .nack_event(nack_event_w), .timeout_event(timeout_event_w),
        .retry_event(retry_event_w), .max_retry_fail_event(max_retry_fail_event_w),
        .tx_packet_cnt(tx_packet_cnt_w), .tx_attempt_cnt(tx_attempt_cnt_w), .ack_cnt(ack_cnt_w),
        .nack_cnt(nack_cnt_w), .timeout_cnt(timeout_cnt_w), .retry_cnt(retry_cnt_w),
        .max_retry_fail_cnt(max_retry_fail_cnt_w)
    );

`ifdef TX_ACK_ILA
    (* DONT_TOUCH = "TRUE" *)
    ila_tx_ack u_ila_tx_ack (
        .clk(clk),
        .probe0(spi_cs_n),
        .probe1(spi_sclk),
        .probe2(spi_mosi),
        .probe3(spi_miso),
        .probe4(state_q),
        .probe5(phy_rx_sample_valid_w),
        .probe6(phy_rx_sample_bit_w),
        .probe7(ack_sample_en_w),
        .probe8(ack_shift_q),
        .probe9(ack_bit_count_q),
        .probe10(ack_seq_valid_w),
        .probe11(ack_seq_ack_w),
        .probe12(ack_seq_nack_w),
        .probe13(phy_rx_valid_w),
        .probe14(phy_rx_data_w),
        .probe15(phy_tx_ready_w)
    );
`endif

    always @* begin
        state_d             = state_q;
        auto_result_entry_d = 1'b0;
        cpu_result_entry_d  = 1'b0;
        current_packet_id_d = current_packet_id_q;
        packets_done_d      = packets_done_q;
        packets_left_d      = packets_left_q;
        current_packet_is_last_d = current_packet_is_last_q;
        retry_count_d       = retry_count_q;
        test_done_d         = test_done_q;
        error_d             = error_q;
        builder_start_d     = 1'b0;
        use_ack_byte_d      = use_ack_byte_q;
        last_ack_ok_d       = last_ack_ok_q;
        last_nack_d         = last_nack_q;
        last_busy_d         = last_busy_q;
        last_timeout_d      = last_timeout_q;
        last_invalid_d      = last_invalid_q;
        timeout_cnt_d       = timeout_cnt_q;
        timeout_rem_d       = timeout_rem_q;
        timeout_hit_d       = ((state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT) ||
                               (state_q == ST_CPU_ACK_SEND) || (state_q == ST_CPU_ACK_WAIT) ||
                               (state_q == ST_CPU_POLL)) ? timeout_reached_w : 1'b0;
        last_fail_packet_id_d = last_fail_packet_id_q;
        last_rx_status_d    = last_rx_status_q;
        ack_gap_active_d    = ack_gap_active_q;
        ack_gap_cnt_d       = ack_gap_cnt_q;
        ack_shift_d         = ack_shift_q;
        ack_bit_count_d     = ack_bit_count_q;
        ack_dummy_sent_d    = ack_dummy_sent_q;
        packet_done_is_last_d = packet_done_is_last_q;
        cfg_check_cpu_d     = cfg_check_cpu_q;
        active_payload_len_d = active_payload_len_q;
        active_packet_num_d = active_packet_num_q;
        active_pattern_type_d = active_pattern_type_q;
        active_retry_enable_d = active_retry_enable_q;
        active_max_retry_d = active_max_retry_q;
        active_spi_clock_div_d = active_spi_clock_div_q;
        active_timeout_cfg_d = active_timeout_cfg_q;
        packet_ready_d      = packet_ready_q;
        packet_sent_d       = packet_sent_q;
        result_ready_d      = result_ready_q;
        cpu_build_active_d  = cpu_build_active_q;
        packet_len_d        = packet_len_q;
        build_wr_ptr_d      = build_wr_ptr_q;
        packet_last_wr_idx_d = packet_last_wr_idx_q;
        send_rd_ptr_d       = send_rd_ptr_q;
        cpu_send_phase_d    = cpu_send_phase_q;
        cpu_hdr_idx_d       = cpu_hdr_idx_q;
        cpu_crc_d           = cpu_crc_q;
        poll_tx_idx_d       = poll_tx_idx_q;
        poll_rx_idx_d       = poll_rx_idx_q;
        packet_mem_rd_addr_d = packet_mem_rd_addr_q;
        packet_mem_wr_addr_d = packet_mem_wr_addr_q;

        if (cpu_crc_advance_w) begin
            cpu_crc_d = cpu_crc_next_w;
        end

        if (ack_dummy_accept_w) begin
            ack_dummy_sent_d = 1'b1;
        end

        if (ack_sample_en_w) begin
            ack_shift_d = ack_shift_next_w;
            if (ack_bit_count_q < 4'd8) begin
                ack_bit_count_d = ack_bit_count_q + 4'd1;
            end
        end

        case (state_q)
            ST_IDLE: begin
                use_ack_byte_d = 1'b0;
                timeout_cnt_d  = 32'h0000_0000;
                timeout_rem_d  = timeout_limit_w;
                timeout_hit_d  = 1'b0;
                ack_shift_d    = 8'h00;
                ack_bit_count_d = 4'h0;
                ack_dummy_sent_d = 1'b0;
                cpu_build_active_d = 1'b0;
                if (cfg_cpu_managed_enable_w && build_packet_pulse_w) begin
                    test_done_d = 1'b0;
                    error_d     = 1'b0;
                    result_ready_d = 1'b0;
                    packet_sent_d  = 1'b0;
                    last_ack_ok_d  = 1'b0;
                    last_nack_d    = 1'b0;
                    last_busy_d    = 1'b0;
                    last_timeout_d = 1'b0;
                    last_invalid_d = 1'b0;
                    cfg_check_cpu_d = 1'b1;
                    active_payload_len_d = cfg_payload_len_w;
                    active_packet_num_d = cfg_packet_num_w;
                    packets_left_d = cfg_packet_num_w - packets_done_q;
                    active_pattern_type_d = cfg_pattern_type_w;
                    active_retry_enable_d = cfg_retry_enable_w;
                    active_max_retry_d = cfg_max_retry_w;
                    active_spi_clock_div_d = cfg_spi_clock_div_w;
                    active_timeout_cfg_d = cfg_timeout_cfg_w;
                    state_d = ST_CFG_CHECK;
                end else if (start_test_pulse_w && !cfg_cpu_managed_enable_w) begin
                    test_done_d = 1'b0;
                    error_d     = 1'b0;
                    cfg_check_cpu_d = 1'b0;
                    active_payload_len_d = cfg_payload_len_w;
                    active_packet_num_d = cfg_packet_num_w;
                    packets_left_d = cfg_packet_num_w;
                    current_packet_is_last_d = (cfg_packet_num_w == 16'h0001);
                    active_pattern_type_d = cfg_pattern_type_w;
                    active_retry_enable_d = cfg_retry_enable_w;
                    active_max_retry_d = cfg_max_retry_w;
                    active_spi_clock_div_d = cfg_spi_clock_div_w;
                    active_timeout_cfg_d = cfg_timeout_cfg_w;
                    state_d = ST_CFG_CHECK;
                end
            end
            ST_CFG_CHECK: begin
                if (cfg_check_cpu_q) begin
                    current_packet_is_last_d = (packets_left_q == 16'h0001);
                    if (!cfg_cpu_managed_enable_w) begin
                        cpu_build_active_d = 1'b0;
                        state_d = ST_IDLE;
                    end else if (active_payload_len_q > MAX_ARQ_PAYLOAD_LEN) begin
                        error_d     = 1'b1;
                        test_done_d = 1'b1;
                        cpu_build_active_d = 1'b0;
                        state_d     = ST_IDLE;
                    end else if (!packet_ready_q) begin
                        build_wr_ptr_d  = 13'h0000;
                        send_rd_ptr_d   = 13'h0000;
                        packet_mem_rd_addr_d = 12'h000;
                        packet_mem_wr_addr_d = 12'h000;
                        packet_len_d    = active_payload_len_q[12:0];
                        packet_last_wr_idx_d = active_payload_len_q[12:0] - 13'd1;
                        if (active_payload_len_q == 16'h0000) begin
                            packet_ready_d = 1'b1;
                            cpu_build_active_d = 1'b0;
                            state_d        = ST_CPU_READY;
                        end else begin
                            cpu_build_active_d = 1'b1;
                            state_d        = ST_CPU_BUILD;
                        end
                    end else begin
                        cpu_build_active_d = 1'b0;
                        state_d = ST_IDLE;
                    end
                end else begin
                    if (active_packet_num_q == 16'h0000) begin
                        state_d     = ST_DONE;
                        test_done_d = 1'b1;
                    end else if (active_payload_len_q > 16'd256) begin
                        state_d     = ST_DONE;
                        test_done_d = 1'b1;
                        error_d     = 1'b1;
                    end else begin
                        current_packet_id_d = 16'h0000;
                        packets_done_d      = 16'h0000;
                        packets_left_d      = active_packet_num_q;
                        current_packet_is_last_d = (active_packet_num_q == 16'h0001);
                        retry_count_d       = 4'h0;
                        state_d             = ST_START_PKT;
                    end
                end
            end
            ST_CPU_BUILD: begin
                if (cpu_builder_fire_w) begin
                    packet_mem_wr_addr_d = packet_mem_wr_addr_q + 12'd1;
                    build_wr_ptr_d = build_wr_ptr_q + 13'd1;
                    if (build_wr_ptr_q == packet_last_wr_idx_q) begin
                        packet_ready_d = 1'b1;
                        result_ready_d = 1'b0;
                        cpu_build_active_d = 1'b0;
                        state_d        = ST_CPU_READY;
                    end
                end
            end
            ST_CPU_READY: begin
                use_ack_byte_d = 1'b0;
                ack_dummy_sent_d = 1'b0;
                if (!cfg_cpu_managed_enable_w) begin
                    state_d = ST_IDLE;
                end else if (packet_ready_q && send_once_pulse_w) begin
                    last_ack_ok_d   = 1'b0;
                    last_nack_d     = 1'b0;
                    last_busy_d     = 1'b0;
                    last_timeout_d  = 1'b0;
                    last_invalid_d  = 1'b0;
                    result_ready_d  = 1'b0;
                    packet_sent_d   = 1'b0;
                    timeout_cnt_d   = 32'h0000_0000;
                    timeout_rem_d   = timeout_limit_w;
                    timeout_hit_d   = 1'b0;
                    ack_gap_cnt_d   = 8'h00;
                    ack_shift_d     = 8'h00;
                    ack_bit_count_d = 4'h0;
                    send_rd_ptr_d   = 13'h0000;
                    packet_mem_rd_addr_d = 12'h000;
                    packet_mem_wr_addr_d = 12'h000;
                    cpu_send_phase_d = 3'd0;
                    cpu_hdr_idx_d    = 3'd0;
                    cpu_crc_d        = 16'hFFFF;
                    state_d         = ST_CPU_SEND;
                end
            end
            ST_CPU_SEND: begin
                if (cpu_send_accept_w) begin
                    case (cpu_send_phase_q)
                        3'd0: begin
                            if (cpu_hdr_idx_q == 3'd6) begin
                                if (packet_len_q == 13'd0) begin
                                    cpu_send_phase_d = 3'd2;
                                end else begin
                                    cpu_send_phase_d = 3'd1;
                                    send_rd_ptr_d    = 13'h0000;
                                    packet_mem_rd_addr_d = 12'h000;
                                end
                            end else begin
                                cpu_hdr_idx_d = cpu_hdr_idx_q + 3'd1;
                            end
                        end
                        3'd1: begin
                            if (send_rd_ptr_q == packet_last_wr_idx_q) begin
                                cpu_send_phase_d = 3'd2;
                            end else begin
                                send_rd_ptr_d = send_rd_ptr_q + 13'd1;
                                packet_mem_rd_addr_d = packet_mem_rd_addr_q + 12'd1;
                            end
                        end
                        3'd2: begin
                            cpu_send_phase_d = 3'd3;
                        end
                        default: begin
                            timeout_cnt_d  = 32'h0000_0000;
                            timeout_rem_d  = timeout_limit_w;
                            timeout_hit_d  = 1'b0;
                            ack_gap_cnt_d  = 8'h00;
                            packet_sent_d  = 1'b1;
                            result_ready_d = 1'b0;
                            state_d        = ST_CPU_RESULT;
                            cpu_result_entry_d = 1'b1;
                        end
                    endcase
                end
            end
            ST_CPU_POLL: begin
                timeout_cnt_d = timeout_cnt_q + 32'h0000_0001;
                if (timeout_rem_q != 32'h0000_0000) begin
                    timeout_rem_d = timeout_rem_q - 32'h0000_0001;
                end
                if ((poll_tx_idx_q == 2'd2) && phy_tx_ready_w &&
                    (ack_gap_cnt_q < CPU_POLL_TURNAROUND_CYCLES)) begin
                    ack_gap_cnt_d = ack_gap_cnt_q + 8'h01;
                end
                if (cpu_poll_accept_w && !cpu_poll_last_w) begin
                    poll_tx_idx_d = poll_tx_idx_q + 2'd1;
                    if (poll_tx_idx_q == 2'd1) begin
                        ack_gap_cnt_d = 8'h00;
                    end
                end
                if (phy_rx_valid_w) begin
                    if (cpu_poll_response_byte_w) begin
                        result_ready_d = 1'b1;
                        last_ack_ok_d  = (phy_rx_data_w == RESP_ACK);
                        last_nack_d    = (phy_rx_data_w == RESP_NACK);
                        last_busy_d    = (phy_rx_data_w == RESP_BUSY);
                        last_timeout_d = 1'b0;
                        last_invalid_d = (phy_rx_data_w != RESP_ACK) &&
                                         (phy_rx_data_w != RESP_NACK) &&
                                         (phy_rx_data_w != RESP_BUSY);
                        last_rx_status_d = {20'h00000,
                                            ((phy_rx_data_w != RESP_ACK) &&
                                             (phy_rx_data_w != RESP_NACK) &&
                                             (phy_rx_data_w != RESP_BUSY)),
                                            (phy_rx_data_w == RESP_BUSY),
                                            1'b0, 1'b1, phy_rx_data_w};
                        state_d = ST_CPU_RESULT;
                        cpu_result_entry_d = 1'b1;
                    end else begin
                        poll_rx_idx_d = poll_rx_idx_q + 2'd1;
                    end
                end
                if (timeout_hit_w) begin
                    last_timeout_d = 1'b1;
                    last_ack_ok_d  = 1'b0;
                    last_nack_d    = 1'b0;
                    last_busy_d    = 1'b0;
                    last_invalid_d = 1'b0;
                    last_rx_status_d = 32'h0000_0200;
                    result_ready_d = 1'b1;
                    state_d        = ST_CPU_RESULT;
                    cpu_result_entry_d = 1'b1;
                end
            end
            ST_CPU_RESULT: begin
                if (!cfg_cpu_managed_enable_w) begin
                    state_d = ST_IDLE;
                end else if (poll_response_pulse_w && packet_sent_q) begin
                    result_ready_d  = 1'b0;
                    last_ack_ok_d   = 1'b0;
                    last_nack_d     = 1'b0;
                    last_busy_d     = 1'b0;
                    last_timeout_d  = 1'b0;
                    last_invalid_d  = 1'b0;
                    timeout_cnt_d   = 32'h0000_0000;
                    timeout_rem_d   = timeout_limit_w;
                    timeout_hit_d   = 1'b0;
                    poll_tx_idx_d   = 2'd0;
                    poll_rx_idx_d   = 2'd0;
                    ack_gap_cnt_d   = 8'h00;
                    state_d         = ST_CPU_POLL;
                end else if (retry_packet_pulse_w && packet_ready_q) begin
                    retry_count_d   = retry_count_q + 4'h1;
                    result_ready_d  = 1'b0;
                    packet_sent_d   = 1'b0;
                    last_ack_ok_d   = 1'b0;
                    last_nack_d     = 1'b0;
                    last_busy_d     = 1'b0;
                    last_timeout_d  = 1'b0;
                    last_invalid_d  = 1'b0;
                    timeout_cnt_d   = 32'h0000_0000;
                    timeout_rem_d   = timeout_limit_w;
                    timeout_hit_d   = 1'b0;
                    ack_gap_cnt_d   = 8'h00;
                    ack_shift_d     = 8'h00;
                    ack_bit_count_d = 4'h0;
                    ack_dummy_sent_d = 1'b0;
                    send_rd_ptr_d   = 13'h0000;
                    packet_mem_rd_addr_d = 12'h000;
                    packet_mem_wr_addr_d = 12'h000;
                    cpu_send_phase_d = 3'd0;
                    cpu_hdr_idx_d    = 3'd0;
                    cpu_crc_d        = 16'hFFFF;
                    state_d         = ST_CPU_SEND;
                end else if (accept_packet_pulse_w || drop_packet_pulse_w) begin
                    if (drop_packet_pulse_w && (last_nack_q || last_timeout_q || last_invalid_q)) begin
                        last_fail_packet_id_d = current_packet_id_q;
                    end
                    packet_ready_d = 1'b0;
                    packet_sent_d  = 1'b0;
                    result_ready_d = 1'b0;
                    cpu_build_active_d = 1'b0;
                    packet_len_d   = 13'h0000;
                    build_wr_ptr_d = 13'h0000;
                    packet_last_wr_idx_d = 13'h0000;
                    send_rd_ptr_d  = 13'h0000;
                    packet_mem_rd_addr_d = 12'h000;
                    packet_mem_wr_addr_d = 12'h000;
                    retry_count_d  = 4'h0;
                    packets_done_d = packets_done_q + 16'h0001;
                    if (packets_left_q != 16'h0000) begin
                        packets_left_d = packets_left_q - 16'h0001;
                        current_packet_is_last_d = (packets_left_q == 16'h0002);
                    end
                    current_packet_id_d = current_packet_id_q + 16'h0001;
                    if (packet_done_is_last_q) begin
                        test_done_d = 1'b1;
                    end
                    state_d = ST_IDLE;
                end
            end
            ST_START_PKT: begin
                retry_count_d = 4'h0;
                state_d       = ST_START_ATT;
            end
            ST_START_ATT: begin
                builder_start_d = 1'b1;
                last_ack_ok_d   = 1'b0;
                last_nack_d     = 1'b0;
                last_timeout_d  = 1'b0;
                timeout_cnt_d   = 32'h0000_0000;
                timeout_rem_d   = timeout_limit_w;
                timeout_hit_d   = 1'b0;
                ack_gap_active_d = 1'b0;
                ack_shift_d     = 8'h00;
                ack_bit_count_d = 4'h0;
                ack_dummy_sent_d = 1'b0;
                state_d         = ST_SEND_PKT;
            end
            ST_SEND_PKT: begin
                if (builder_done_w) begin
                    timeout_cnt_d  = 32'h0000_0000;
                    timeout_rem_d  = timeout_limit_w;
                    timeout_hit_d  = 1'b0;
                    ack_gap_active_d = 1'b1;
                    ack_gap_cnt_d  = 8'h00;
                    use_ack_byte_d = 1'b0;
                    ack_shift_d    = 8'h00;
                    ack_bit_count_d = 4'h0;
                    ack_dummy_sent_d = 1'b0;
                    state_d        = ST_ACK_SEND;
                end
            end
            ST_ACK_SEND: begin
                timeout_cnt_d = timeout_cnt_q + 32'h0000_0001;
                if (timeout_rem_q != 32'h0000_0000) begin
                    timeout_rem_d = timeout_rem_q - 32'h0000_0001;
                end
                if (timeout_hit_w) begin
                    last_timeout_d = 1'b1;
                    last_rx_status_d = 32'h0000_0200;
                    use_ack_byte_d = 1'b0;
                    ack_gap_active_d = 1'b0;
                    state_d        = ST_RESULT;
                    auto_result_entry_d = 1'b1;
                end else if (ack_seq_ack_w) begin
                    last_ack_ok_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, 8'h79};
                    use_ack_byte_d = 1'b0;
                    ack_gap_active_d = 1'b0;
                    state_d        = ST_ACK_WAIT;
                end else if (ack_seq_nack_w) begin
                    last_nack_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, 8'h1F};
                    use_ack_byte_d = 1'b0;
                    ack_gap_active_d = 1'b0;
                    state_d        = ST_ACK_WAIT;
                end else if (use_ack_byte_q && phy_rx_valid_w) begin
                    last_timeout_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b1, 1'b0, 1'b1, phy_rx_data_w};
                    use_ack_byte_d = 1'b0;
                    ack_gap_active_d = 1'b0;
                    state_d        = ST_RESULT;
                    auto_result_entry_d = 1'b1;
                end else if (ack_gap_active_q) begin
                    if (phy_tx_ready_w) begin
                        if (ack_gap_cnt_q >= ACK_TURNAROUND_CYCLES) begin
                            use_ack_byte_d = 1'b1;
                            ack_gap_active_d = 1'b0;
                        end else begin
                            ack_gap_cnt_d = ack_gap_cnt_q + 8'h01;
                        end
                    end
                end else if (phy_tx_ready_w) begin
                    state_d = ST_ACK_WAIT;
                end
            end
            ST_ACK_WAIT: begin
                timeout_cnt_d = timeout_cnt_q + 32'h0000_0001;
                if (timeout_rem_q != 32'h0000_0000) begin
                    timeout_rem_d = timeout_rem_q - 32'h0000_0001;
                end
                if (last_ack_ok_q || last_nack_q) begin
                    use_ack_byte_d = 1'b0;
                    if (phy_tx_ready_w) begin
                        state_d = ST_RESULT;
                        auto_result_entry_d = 1'b1;
                    end
                end else if (timeout_hit_w) begin
                    last_timeout_d = 1'b1;
                    last_rx_status_d = 32'h0000_0200;
                    use_ack_byte_d = 1'b0;
                    state_d        = ST_RESULT;
                    auto_result_entry_d = 1'b1;
                end else if (ack_seq_ack_w) begin
                    last_ack_ok_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, 8'h79};
                    use_ack_byte_d = 1'b0;
                end else if (ack_seq_nack_w) begin
                    last_nack_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, 8'h1F};
                    use_ack_byte_d = 1'b0;
                end else if (use_ack_byte_q && phy_rx_valid_w) begin
                    use_ack_byte_d = 1'b0;
                    if (phy_rx_data_w == 8'h79) begin
                        last_ack_ok_d = 1'b1;
                        last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, phy_rx_data_w};
                    end else if (phy_rx_data_w == 8'h1F) begin
                        last_nack_d = 1'b1;
                        last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, phy_rx_data_w};
                    end else begin
                        last_timeout_d = 1'b1;
                        last_rx_status_d = {21'h000000, 1'b1, 1'b0, 1'b1, phy_rx_data_w};
                    end
                    state_d = ST_RESULT;
                    auto_result_entry_d = 1'b1;
                end
            end
            ST_RESULT: begin
                if (final_fail_event_w) begin
                    last_fail_packet_id_d = current_packet_id_q;
                end
                if (active_retry_enable_q && (last_nack_q || last_timeout_q) && (retry_count_q < active_max_retry_q)) begin
                    retry_count_d = retry_count_q + 4'h1;
                    state_d       = ST_START_ATT;
                end else begin
                    packets_done_d = packets_done_q + 16'h0001;
                    if (packet_done_is_last_q) begin
                        test_done_d = 1'b1;
                        state_d     = ST_DONE;
                    end else begin
                        if (packets_left_q != 16'h0000) begin
                            packets_left_d = packets_left_q - 16'h0001;
                            current_packet_is_last_d = (packets_left_q == 16'h0002);
                        end
                        current_packet_id_d = current_packet_id_q + 16'h0001;
                        state_d             = ST_START_PKT;
                    end
                end
            end
            ST_DONE: begin
                if (!start_test_pulse_w) begin
                    state_d = ST_IDLE;
                end
            end
            default: state_d = ST_IDLE;
        endcase
        if (auto_result_entry_d) begin
            packet_done_is_last_d = current_packet_is_last_q;
        end
        if (cpu_result_entry_d) begin
            packet_done_is_last_d = current_packet_is_last_q;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q             <= ST_IDLE;
            current_packet_id_q <= 16'h0000;
            packets_done_q      <= 16'h0000;
            packets_left_q      <= 16'h0000;
            current_packet_is_last_q <= 1'b0;
            retry_count_q       <= 4'h0;
            test_done_q         <= 1'b0;
            error_q             <= 1'b0;
            builder_start_q     <= 1'b0;
            use_ack_byte_q      <= 1'b0;
            last_ack_ok_q       <= 1'b0;
            last_nack_q         <= 1'b0;
            last_busy_q         <= 1'b0;
            last_timeout_q      <= 1'b0;
            last_invalid_q      <= 1'b0;
            timeout_cnt_q       <= 32'h0000_0000;
            timeout_rem_q       <= 32'd1;
            timeout_hit_q       <= 1'b0;
            last_fail_packet_id_q <= 16'h0000;
            last_rx_status_q    <= 32'h0000_0000;
            ack_gap_active_q    <= 1'b0;
            ack_gap_cnt_q       <= 8'h00;
            ack_shift_q         <= 8'h00;
            ack_bit_count_q     <= 4'h0;
            ack_dummy_sent_q    <= 1'b0;
            packet_done_is_last_q <= 1'b0;
            cfg_check_cpu_q     <= 1'b0;
            active_payload_len_q <= 16'd16;
            active_packet_num_q <= 16'd1;
            active_pattern_type_q <= 8'h00;
            active_retry_enable_q <= 1'b0;
            active_max_retry_q  <= 4'd0;
            active_spi_clock_div_q <= 16'd2;
            active_timeout_cfg_q <= 32'd2000;
            elapsed_cycle_cnt_q <= 32'h0000_0000;
            last_test_cycles_q  <= 32'h0000_0000;
            max_test_cycles_q   <= 32'h0000_0000;
            over_time_limit_cnt_q <= 32'h0000_0000;
            test_cycles_captured_q <= 1'b1;
            packet_ready_q      <= 1'b0;
            packet_sent_q       <= 1'b0;
            result_ready_q      <= 1'b0;
            cpu_build_active_q  <= 1'b0;
            packet_len_q        <= 13'h0000;
            build_wr_ptr_q      <= 13'h0000;
            packet_last_wr_idx_q <= 13'h0000;
            send_rd_ptr_q       <= 13'h0000;
            cpu_send_phase_q    <= 3'd0;
            cpu_hdr_idx_q       <= 3'd0;
            cpu_crc_q           <= 16'hFFFF;
            poll_tx_idx_q       <= 2'd0;
            poll_rx_idx_q       <= 2'd0;
        end else if (sw_reset_pulse_w) begin
            state_q             <= ST_IDLE;
            current_packet_id_q <= 16'h0000;
            packets_done_q      <= 16'h0000;
            packets_left_q      <= 16'h0000;
            current_packet_is_last_q <= 1'b0;
            retry_count_q       <= 4'h0;
            test_done_q         <= 1'b0;
            error_q             <= 1'b0;
            builder_start_q     <= 1'b0;
            use_ack_byte_q      <= 1'b0;
            last_ack_ok_q       <= 1'b0;
            last_nack_q         <= 1'b0;
            last_busy_q         <= 1'b0;
            last_timeout_q      <= 1'b0;
            last_invalid_q      <= 1'b0;
            timeout_cnt_q       <= 32'h0000_0000;
            timeout_rem_q       <= 32'd1;
            timeout_hit_q       <= 1'b0;
            last_fail_packet_id_q <= 16'h0000;
            last_rx_status_q    <= 32'h0000_0000;
            ack_gap_active_q    <= 1'b0;
            ack_gap_cnt_q       <= 8'h00;
            ack_shift_q         <= 8'h00;
            ack_bit_count_q     <= 4'h0;
            ack_dummy_sent_q    <= 1'b0;
            packet_done_is_last_q <= 1'b0;
            cfg_check_cpu_q     <= 1'b0;
            active_payload_len_q <= 16'd16;
            active_packet_num_q <= 16'd1;
            active_pattern_type_q <= 8'h00;
            active_retry_enable_q <= 1'b0;
            active_max_retry_q  <= 4'd0;
            active_spi_clock_div_q <= 16'd2;
            active_timeout_cfg_q <= 32'd2000;
            elapsed_cycle_cnt_q <= 32'h0000_0000;
            last_test_cycles_q  <= 32'h0000_0000;
            max_test_cycles_q   <= 32'h0000_0000;
            over_time_limit_cnt_q <= 32'h0000_0000;
            test_cycles_captured_q <= 1'b1;
            packet_ready_q      <= 1'b0;
            packet_sent_q       <= 1'b0;
            result_ready_q      <= 1'b0;
            cpu_build_active_q  <= 1'b0;
            packet_len_q        <= 13'h0000;
            build_wr_ptr_q      <= 13'h0000;
            packet_last_wr_idx_q <= 13'h0000;
            send_rd_ptr_q       <= 13'h0000;
            cpu_send_phase_q    <= 3'd0;
            cpu_hdr_idx_q       <= 3'd0;
            cpu_crc_q           <= 16'hFFFF;
            poll_tx_idx_q       <= 2'd0;
            poll_rx_idx_q       <= 2'd0;
        end else if (clear_stats_pulse_w) begin
            state_q             <= ST_IDLE;
            current_packet_id_q <= 16'h0000;
            packets_done_q      <= 16'h0000;
            packets_left_q      <= 16'h0000;
            current_packet_is_last_q <= 1'b0;
            retry_count_q       <= 4'h0;
            test_done_q         <= 1'b0;
            error_q             <= 1'b0;
            builder_start_q     <= builder_start_d;
            use_ack_byte_q      <= 1'b0;
            last_ack_ok_q       <= 1'b0;
            last_nack_q         <= 1'b0;
            last_busy_q         <= 1'b0;
            last_timeout_q      <= 1'b0;
            last_invalid_q      <= 1'b0;
            timeout_cnt_q       <= 32'h0000_0000;
            timeout_rem_q       <= 32'd1;
            timeout_hit_q       <= 1'b0;
            last_fail_packet_id_q <= 16'h0000;
            last_rx_status_q    <= 32'h0000_0000;
            ack_gap_active_q    <= 1'b0;
            ack_gap_cnt_q       <= 8'h00;
            ack_shift_q         <= 8'h00;
            ack_bit_count_q     <= 4'h0;
            ack_dummy_sent_q    <= 1'b0;
            packet_done_is_last_q <= 1'b0;
            cfg_check_cpu_q     <= 1'b0;
            active_payload_len_q <= 16'd16;
            active_packet_num_q <= 16'd1;
            active_pattern_type_q <= 8'h00;
            active_retry_enable_q <= 1'b0;
            active_max_retry_q  <= 4'd0;
            active_spi_clock_div_q <= 16'd2;
            active_timeout_cfg_q <= 32'd2000;
            elapsed_cycle_cnt_q <= 32'h0000_0000;
            last_test_cycles_q  <= 32'h0000_0000;
            max_test_cycles_q   <= 32'h0000_0000;
            over_time_limit_cnt_q <= 32'h0000_0000;
            test_cycles_captured_q <= 1'b1;
            packet_ready_q      <= 1'b0;
            packet_sent_q       <= 1'b0;
            result_ready_q      <= 1'b0;
            cpu_build_active_q  <= 1'b0;
            packet_len_q        <= 13'h0000;
            build_wr_ptr_q      <= 13'h0000;
            packet_last_wr_idx_q <= 13'h0000;
            send_rd_ptr_q       <= 13'h0000;
            cpu_send_phase_q    <= 3'd0;
            cpu_hdr_idx_q       <= 3'd0;
            cpu_crc_q           <= 16'hFFFF;
            poll_tx_idx_q       <= 2'd0;
            poll_rx_idx_q       <= 2'd0;
        end else begin
            state_q             <= state_d;
            current_packet_id_q <= current_packet_id_d;
            packets_done_q      <= packets_done_d;
            packets_left_q      <= packets_left_d;
            current_packet_is_last_q <= current_packet_is_last_d;
            retry_count_q       <= retry_count_d;
            test_done_q         <= test_done_d;
            error_q             <= error_d;
            builder_start_q     <= builder_start_d;
            use_ack_byte_q      <= use_ack_byte_d;
            last_ack_ok_q       <= last_ack_ok_d;
            last_nack_q         <= last_nack_d;
            last_busy_q         <= last_busy_d;
            last_timeout_q      <= last_timeout_d;
            last_invalid_q      <= last_invalid_d;
            timeout_cnt_q       <= timeout_cnt_d;
            timeout_rem_q       <= timeout_rem_d;
            timeout_hit_q       <= timeout_hit_d;
            last_fail_packet_id_q <= last_fail_packet_id_d;
            last_rx_status_q    <= last_rx_status_d;
            ack_gap_active_q    <= ack_gap_active_d;
            ack_gap_cnt_q       <= ack_gap_cnt_d;
            ack_shift_q         <= ack_shift_d;
            ack_bit_count_q     <= ack_bit_count_d;
            ack_dummy_sent_q    <= ack_dummy_sent_d;
            packet_done_is_last_q <= packet_done_is_last_d;
            cfg_check_cpu_q     <= cfg_check_cpu_d;
            active_payload_len_q <= active_payload_len_d;
            active_packet_num_q <= active_packet_num_d;
            active_pattern_type_q <= active_pattern_type_d;
            active_retry_enable_q <= active_retry_enable_d;
            active_max_retry_q  <= active_max_retry_d;
            active_spi_clock_div_q <= active_spi_clock_div_d;
            active_timeout_cfg_q <= active_timeout_cfg_d;
            packet_ready_q      <= packet_ready_d;
            packet_sent_q       <= packet_sent_d;
            result_ready_q      <= result_ready_d;
            cpu_build_active_q  <= cpu_build_active_d;
            packet_len_q        <= packet_len_d;
            build_wr_ptr_q      <= build_wr_ptr_d;
            packet_last_wr_idx_q <= packet_last_wr_idx_d;
            send_rd_ptr_q       <= send_rd_ptr_d;
            cpu_send_phase_q    <= cpu_send_phase_d;
            cpu_hdr_idx_q       <= cpu_hdr_idx_d;
            cpu_crc_q           <= cpu_crc_d;
            poll_tx_idx_q       <= poll_tx_idx_d;
            poll_rx_idx_q       <= poll_rx_idx_d;
            if (test_start_event_w) begin
                elapsed_cycle_cnt_q <= 32'd1;
                test_cycles_captured_q <= 1'b0;
            end else if ((state_q != ST_IDLE) && (state_q != ST_DONE)) begin
                elapsed_cycle_cnt_q <= elapsed_cycle_cnt_q + 32'd1;
            end
            if (test_done_q && !test_cycles_captured_q) begin
                last_test_cycles_q <= elapsed_cycle_cnt_q;
                if (elapsed_cycle_cnt_q > max_test_cycles_q) begin
                    max_test_cycles_q <= elapsed_cycle_cnt_q;
                end
                if (elapsed_cycle_cnt_q > TEST_TIME_LIMIT_CYCLES) begin
                    over_time_limit_cnt_q <= over_time_limit_cnt_q + 32'd1;
                end
                elapsed_cycle_cnt_q <= 32'h0000_0000;
                test_cycles_captured_q <= 1'b1;
            end
        end
    end

    always @(posedge clk) begin
        if (!rst_n || sw_reset_pulse_w || clear_stats_pulse_w) begin
            packet_mem_rd_addr_q      <= 12'h000;
            packet_mem_wr_addr_q      <= 12'h000;
            packet_mem_wr_addr_pipe_q <= 12'h000;
            packet_mem_wr_data_q      <= 8'h00;
            packet_mem_we_q           <= 1'b0;
        end else begin
            packet_mem_rd_addr_q      <= packet_mem_rd_addr_d;
            packet_mem_wr_addr_q      <= packet_mem_wr_addr_d;
            packet_mem_wr_addr_pipe_q <= packet_mem_wr_addr_q;
            packet_mem_wr_data_q      <= tx_payload_data;
            packet_mem_we_q           <= cpu_builder_fire_w;
        end
    end

    always @(posedge clk) begin
        if (packet_mem_we_q) begin
            packet_mem_q[packet_mem_wr_addr_pipe_q] <= packet_mem_wr_data_q;
        end
        packet_mem_rd_data_q <= packet_mem_q[packet_mem_rd_addr_q];
    end

endmodule
