//------------------------------------------------------------------------------
// spi_link_tx_top.v
//
// FPGA-A SPI master link-test top. It builds deterministic packets, sends them
// over SPI, receives ACK/NACK bytes, and counts link-test events.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_link_tx_top (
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
    output     [31:0] debug_status
);
    localparam ST_IDLE        = 3'd0;
    localparam ST_START_PKT   = 3'd1;
    localparam ST_START_ATT   = 3'd2;
    localparam ST_SEND_PKT    = 3'd3;
    localparam ST_ACK_SEND    = 3'd4;
    localparam ST_ACK_WAIT    = 3'd5;
    localparam ST_RESULT      = 3'd6;
    localparam ST_DONE        = 3'd7;
    localparam ACK_TURNAROUND_CYCLES = 8'd64;
    localparam TEST_TIME_LIMIT_CYCLES = 32'd2600000;

    reg [2:0]  state_q, state_d;
    reg [15:0] current_packet_id_q, current_packet_id_d;
    reg [15:0] packets_done_q, packets_done_d;
    reg [3:0]  retry_count_q, retry_count_d;
    reg        test_done_q, test_done_d;
    reg        error_q, error_d;
    reg        builder_start_q, builder_start_d;
    reg        use_ack_byte_q, use_ack_byte_d;
    reg        last_ack_ok_q, last_ack_ok_d;
    reg        last_nack_q, last_nack_d;
    reg        last_timeout_q, last_timeout_d;
    reg [31:0] timeout_cnt_q, timeout_cnt_d;
    reg [15:0] last_fail_packet_id_q, last_fail_packet_id_d;
    reg [31:0] last_rx_status_q, last_rx_status_d;
    reg [7:0]  ack_gap_cnt_q, ack_gap_cnt_d;
    reg [7:0]  ack_shift_q, ack_shift_d;
    reg [3:0]  ack_bit_count_q, ack_bit_count_d;
    reg        ack_dummy_sent_q, ack_dummy_sent_d;
    reg [31:0] elapsed_cycle_cnt_q;
    reg [31:0] last_test_cycles_q;
    reg [31:0] max_test_cycles_q;
    reg [31:0] over_time_limit_cnt_q;

    wire start_test_pulse_w, clear_stats_pulse_w, sw_reset_pulse_w;
    wire [15:0] cfg_payload_len_w, cfg_packet_num_w, cfg_spi_clock_div_w;
    wire [7:0]  cfg_pattern_type_w;
    wire        cfg_retry_enable_w;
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
    wire timeout_hit_w;
    wire ack_sample_en_w, ack_seq_valid_w, ack_seq_ack_w, ack_seq_nack_w;
    wire ack_dummy_valid_w, ack_dummy_accept_w;
    wire [7:0] ack_shift_next_w;
    wire packet_event_w, attempt_event_w, ack_event_w, nack_event_w;
    wire timeout_event_w, retry_event_w, max_retry_fail_event_w, final_fail_event_w;
    wire test_start_event_w, test_complete_event_w;
    wire [31:0] completed_test_cycles_w;
    wire [31:0] tx_packet_cnt_w, tx_attempt_cnt_w, ack_cnt_w, nack_cnt_w;
    wire [31:0] timeout_cnt_w, retry_cnt_w, max_retry_fail_cnt_w;
    wire [31:0] status_w;

    assign rst_core_n_w = rst_n && !sw_reset_pulse_w;
    assign timeout_hit_w = (timeout_cnt_q >= ((cfg_timeout_cfg_w == 32'h0) ? 32'd1 : cfg_timeout_cfg_w));
    assign test_start_event_w = (state_q == ST_IDLE) && start_test_pulse_w;
    assign test_complete_event_w = test_start_event_w && ((cfg_packet_num_w == 16'h0000) || (cfg_payload_len_w > 16'd256)) ||
                                   ((state_q == ST_RESULT) &&
                                    !(cfg_retry_enable_w && (last_nack_q || last_timeout_q) && (retry_count_q < cfg_max_retry_w)) &&
                                    ((packets_done_q + 16'h0001) >= cfg_packet_num_w));
    assign completed_test_cycles_w = test_start_event_w ? 32'd1 : (elapsed_cycle_cnt_q + 32'd1);
    assign ack_dummy_valid_w = use_ack_byte_q && !ack_dummy_sent_q;
    assign ack_dummy_accept_w = ack_dummy_valid_w && phy_tx_ready_w;
    assign builder_ready_w = phy_tx_ready_w && !use_ack_byte_q;
    assign phy_tx_valid_w = use_ack_byte_q ? ack_dummy_valid_w : builder_valid_w;
    assign phy_tx_data_w  = use_ack_byte_q ? 8'hFF : builder_data_w;
    assign phy_tx_last_w  = use_ack_byte_q ? 1'b1 : 1'b0;
    assign status_w       = {28'h0000000, (state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT), error_q, test_done_q, (state_q != ST_IDLE) && (state_q != ST_DONE)};
    assign debug_status   = status_w;

    assign ack_sample_en_w = ((state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT)) &&
                             use_ack_byte_q && phy_rx_sample_valid_w;
    assign ack_shift_next_w = {ack_shift_q[6:0], phy_rx_sample_bit_w};
    assign ack_seq_valid_w = ack_sample_en_w && (ack_bit_count_q >= 4'd7);
    assign ack_seq_ack_w = ack_seq_valid_w && (ack_shift_next_w == 8'h79);
    assign ack_seq_nack_w = ack_seq_valid_w && (ack_shift_next_w == 8'h1F);

    assign packet_event_w = (state_q == ST_START_PKT);
    assign attempt_event_w = (state_q == ST_START_ATT);
    assign ack_event_w = ack_seq_ack_w;
    assign nack_event_w = ack_seq_nack_w;
    assign timeout_event_w = (((state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT)) && timeout_hit_w) ||
                             (((state_q == ST_ACK_SEND) || (state_q == ST_ACK_WAIT)) &&
                              use_ack_byte_q && phy_rx_valid_w &&
                              (phy_rx_data_w != 8'h79) && (phy_rx_data_w != 8'h1F));
    assign retry_event_w = (state_q == ST_RESULT) && cfg_retry_enable_w &&
                           (last_nack_q || last_timeout_q) && (retry_count_q < cfg_max_retry_w);
    assign max_retry_fail_event_w = (state_q == ST_RESULT) && cfg_retry_enable_w &&
                                    (last_nack_q || last_timeout_q) && (retry_count_q >= cfg_max_retry_w);
    assign final_fail_event_w = (state_q == ST_RESULT) && (last_nack_q || last_timeout_q) &&
                                (!cfg_retry_enable_w || (retry_count_q >= cfg_max_retry_w));

    simple_reg_if #(.IS_TX(1)) u_reg_if (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(reg_wr_en), .reg_wr_addr(reg_wr_addr), .reg_wr_data(reg_wr_data),
        .reg_rd_en(reg_rd_en), .reg_rd_addr(reg_rd_addr), .reg_rd_data(reg_rd_data),
        .start_test_pulse(start_test_pulse_w),
        .clear_stats_pulse(clear_stats_pulse_w),
        .sw_reset_pulse(sw_reset_pulse_w),
        .cfg_payload_len(cfg_payload_len_w),
        .cfg_packet_num(cfg_packet_num_w),
        .cfg_pattern_type(cfg_pattern_type_w),
        .cfg_retry_enable(cfg_retry_enable_w),
        .cfg_max_retry(cfg_max_retry_w),
        .cfg_spi_clock_div(cfg_spi_clock_div_w),
        .cfg_timeout_cfg(cfg_timeout_cfg_w),
        .status_value(status_w),
        .stat0(tx_packet_cnt_w), .stat1(tx_attempt_cnt_w), .stat2(ack_cnt_w), .stat3(nack_cnt_w),
        .stat4(timeout_cnt_w), .stat5(retry_cnt_w), .stat6(max_retry_fail_cnt_w),
        .stat7({16'h0000, current_packet_id_q}), .stat8({16'h0000, last_fail_packet_id_q}),
        .stat9(last_rx_status_q), .stat10(last_test_cycles_q), .stat11(max_test_cycles_q),
        .stat12(over_time_limit_cnt_q)
    );

    tx_packet_builder u_builder (
        .clk(clk), .rst_n(rst_core_n_w), .start(builder_start_q),
        .packet_id(current_packet_id_q), .payload_len(cfg_payload_len_w), .pattern_type(cfg_pattern_type_w),
        .tx_valid(builder_valid_w), .tx_ready(builder_ready_w), .tx_data(builder_data_w), .tx_last(builder_last_w),
        .busy(builder_busy_w), .done(builder_done_w)
    );

    spi_master_phy u_master_phy (
        .clk(clk), .rst_n(rst_core_n_w), .tx_valid(phy_tx_valid_w), .tx_ready(phy_tx_ready_w),
        .tx_data(phy_tx_data_w), .tx_last(phy_tx_last_w), .tx_done(), .rx_valid(phy_rx_valid_w),
        .rx_data(phy_rx_data_w), .rx_sample_valid(phy_rx_sample_valid_w),
        .rx_sample_bit(phy_rx_sample_bit_w), .clock_div(cfg_spi_clock_div_w),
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

    always @* begin
        state_d             = state_q;
        current_packet_id_d = current_packet_id_q;
        packets_done_d      = packets_done_q;
        retry_count_d       = retry_count_q;
        test_done_d         = test_done_q;
        error_d             = error_q;
        builder_start_d     = 1'b0;
        use_ack_byte_d      = use_ack_byte_q;
        last_ack_ok_d       = last_ack_ok_q;
        last_nack_d         = last_nack_q;
        last_timeout_d      = last_timeout_q;
        timeout_cnt_d       = timeout_cnt_q;
        last_fail_packet_id_d = last_fail_packet_id_q;
        last_rx_status_d    = last_rx_status_q;
        ack_gap_cnt_d       = ack_gap_cnt_q;
        ack_shift_d         = ack_shift_q;
        ack_bit_count_d     = ack_bit_count_q;
        ack_dummy_sent_d    = ack_dummy_sent_q;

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
                ack_shift_d    = 8'h00;
                ack_bit_count_d = 4'h0;
                ack_dummy_sent_d = 1'b0;
                if (start_test_pulse_w) begin
                    test_done_d = 1'b0;
                    error_d     = 1'b0;
                    if (cfg_packet_num_w == 16'h0000) begin
                        state_d     = ST_DONE;
                        test_done_d = 1'b1;
                    end else if (cfg_payload_len_w > 16'd256) begin
                        state_d     = ST_DONE;
                        test_done_d = 1'b1;
                        error_d     = 1'b1;
                    end else begin
                        current_packet_id_d = 16'h0000;
                        packets_done_d      = 16'h0000;
                        retry_count_d       = 4'h0;
                        state_d             = ST_START_PKT;
                    end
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
                ack_shift_d     = 8'h00;
                ack_bit_count_d = 4'h0;
                ack_dummy_sent_d = 1'b0;
                state_d         = ST_SEND_PKT;
            end
            ST_SEND_PKT: begin
                if (builder_done_w) begin
                    timeout_cnt_d  = 32'h0000_0000;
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
                if (timeout_hit_w) begin
                    last_timeout_d = 1'b1;
                    last_rx_status_d = 32'h0000_0200;
                    use_ack_byte_d = 1'b0;
                    state_d        = ST_RESULT;
                end else if (ack_seq_ack_w) begin
                    last_ack_ok_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, 8'h79};
                    use_ack_byte_d = 1'b0;
                    state_d        = ST_ACK_WAIT;
                end else if (ack_seq_nack_w) begin
                    last_nack_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b0, 1'b0, 1'b1, 8'h1F};
                    use_ack_byte_d = 1'b0;
                    state_d        = ST_ACK_WAIT;
                end else if (use_ack_byte_q && phy_rx_valid_w) begin
                    last_timeout_d = 1'b1;
                    last_rx_status_d = {21'h000000, 1'b1, 1'b0, 1'b1, phy_rx_data_w};
                    use_ack_byte_d = 1'b0;
                    state_d        = ST_RESULT;
                end else if (!use_ack_byte_q) begin
                    if (phy_tx_ready_w) begin
                        if (ack_gap_cnt_q >= ACK_TURNAROUND_CYCLES) begin
                            use_ack_byte_d = 1'b1;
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
                if (last_ack_ok_q || last_nack_q) begin
                    use_ack_byte_d = 1'b0;
                    if (phy_tx_ready_w) begin
                        state_d = ST_RESULT;
                    end
                end else if (timeout_hit_w) begin
                    last_timeout_d = 1'b1;
                    last_rx_status_d = 32'h0000_0200;
                    use_ack_byte_d = 1'b0;
                    state_d        = ST_RESULT;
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
                end
            end
            ST_RESULT: begin
                if (final_fail_event_w) begin
                    last_fail_packet_id_d = current_packet_id_q;
                end
                if (cfg_retry_enable_w && (last_nack_q || last_timeout_q) && (retry_count_q < cfg_max_retry_w)) begin
                    retry_count_d = retry_count_q + 4'h1;
                    state_d       = ST_START_ATT;
                end else begin
                    packets_done_d = packets_done_q + 16'h0001;
                    if ((packets_done_q + 16'h0001) >= cfg_packet_num_w) begin
                        test_done_d = 1'b1;
                        state_d     = ST_DONE;
                    end else begin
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
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q             <= ST_IDLE;
            current_packet_id_q <= 16'h0000;
            packets_done_q      <= 16'h0000;
            retry_count_q       <= 4'h0;
            test_done_q         <= 1'b0;
            error_q             <= 1'b0;
            builder_start_q     <= 1'b0;
            use_ack_byte_q      <= 1'b0;
            last_ack_ok_q       <= 1'b0;
            last_nack_q         <= 1'b0;
            last_timeout_q      <= 1'b0;
            timeout_cnt_q       <= 32'h0000_0000;
            last_fail_packet_id_q <= 16'h0000;
            last_rx_status_q    <= 32'h0000_0000;
            ack_gap_cnt_q       <= 8'h00;
            ack_shift_q         <= 8'h00;
            ack_bit_count_q     <= 4'h0;
            ack_dummy_sent_q    <= 1'b0;
            elapsed_cycle_cnt_q <= 32'h0000_0000;
            last_test_cycles_q  <= 32'h0000_0000;
            max_test_cycles_q   <= 32'h0000_0000;
            over_time_limit_cnt_q <= 32'h0000_0000;
        end else if (sw_reset_pulse_w) begin
            state_q             <= ST_IDLE;
            current_packet_id_q <= 16'h0000;
            packets_done_q      <= 16'h0000;
            retry_count_q       <= 4'h0;
            test_done_q         <= 1'b0;
            error_q             <= 1'b0;
            builder_start_q     <= 1'b0;
            use_ack_byte_q      <= 1'b0;
            last_ack_ok_q       <= 1'b0;
            last_nack_q         <= 1'b0;
            last_timeout_q      <= 1'b0;
            timeout_cnt_q       <= 32'h0000_0000;
            last_fail_packet_id_q <= 16'h0000;
            last_rx_status_q    <= 32'h0000_0000;
            ack_gap_cnt_q       <= 8'h00;
            ack_shift_q         <= 8'h00;
            ack_bit_count_q     <= 4'h0;
            ack_dummy_sent_q    <= 1'b0;
            elapsed_cycle_cnt_q <= 32'h0000_0000;
            last_test_cycles_q  <= 32'h0000_0000;
            max_test_cycles_q   <= 32'h0000_0000;
            over_time_limit_cnt_q <= 32'h0000_0000;
        end else if (clear_stats_pulse_w) begin
            state_q             <= state_d;
            current_packet_id_q <= current_packet_id_d;
            packets_done_q      <= packets_done_d;
            retry_count_q       <= retry_count_d;
            test_done_q         <= test_done_d;
            error_q             <= error_d;
            builder_start_q     <= builder_start_d;
            use_ack_byte_q      <= use_ack_byte_d;
            last_ack_ok_q       <= last_ack_ok_d;
            last_nack_q         <= last_nack_d;
            last_timeout_q      <= last_timeout_d;
            timeout_cnt_q       <= timeout_cnt_d;
            last_fail_packet_id_q <= 16'h0000;
            last_rx_status_q    <= 32'h0000_0000;
            ack_gap_cnt_q       <= ack_gap_cnt_d;
            ack_shift_q         <= ack_shift_d;
            ack_bit_count_q     <= ack_bit_count_d;
            ack_dummy_sent_q    <= ack_dummy_sent_d;
            elapsed_cycle_cnt_q <= 32'h0000_0000;
            last_test_cycles_q  <= 32'h0000_0000;
            max_test_cycles_q   <= 32'h0000_0000;
            over_time_limit_cnt_q <= 32'h0000_0000;
        end else begin
            state_q             <= state_d;
            current_packet_id_q <= current_packet_id_d;
            packets_done_q      <= packets_done_d;
            retry_count_q       <= retry_count_d;
            test_done_q         <= test_done_d;
            error_q             <= error_d;
            builder_start_q     <= builder_start_d;
            use_ack_byte_q      <= use_ack_byte_d;
            last_ack_ok_q       <= last_ack_ok_d;
            last_nack_q         <= last_nack_d;
            last_timeout_q      <= last_timeout_d;
            timeout_cnt_q       <= timeout_cnt_d;
            last_fail_packet_id_q <= last_fail_packet_id_d;
            last_rx_status_q    <= last_rx_status_d;
            ack_gap_cnt_q       <= ack_gap_cnt_d;
            ack_shift_q         <= ack_shift_d;
            ack_bit_count_q     <= ack_bit_count_d;
            ack_dummy_sent_q    <= ack_dummy_sent_d;
            if (test_start_event_w) begin
                elapsed_cycle_cnt_q <= 32'd1;
            end else if ((state_q != ST_IDLE) && (state_q != ST_DONE) && !test_complete_event_w) begin
                elapsed_cycle_cnt_q <= elapsed_cycle_cnt_q + 32'd1;
            end else if (test_complete_event_w) begin
                elapsed_cycle_cnt_q <= 32'h0000_0000;
            end
            if (test_complete_event_w) begin
                last_test_cycles_q <= completed_test_cycles_w;
                if (completed_test_cycles_w > max_test_cycles_q) begin
                    max_test_cycles_q <= completed_test_cycles_w;
                end
                if (completed_test_cycles_w > TEST_TIME_LIMIT_CYCLES) begin
                    over_time_limit_cnt_q <= over_time_limit_cnt_q + 32'd1;
                end
            end
        end
    end

endmodule
