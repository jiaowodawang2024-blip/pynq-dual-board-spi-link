//------------------------------------------------------------------------------
// spi_link_tx_fifo_auto_top.v
//
// FIFO-only TX timing variant. The only implemented datapath is:
// internal byte FIFO -> packet staging buffer -> SPI packet send -> response
// poll -> retry/drop/advance. Legacy pattern generation and CPU-managed packet
// build/send branches are intentionally not instantiated here.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_link_tx_fifo_auto_top #(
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
    localparam ST_IDLE       = 4'd0;
    localparam ST_WAIT_FIFO  = 4'd1;
    localparam ST_STAGE      = 4'd2;
    localparam ST_SEND_HDR   = 4'd3;
    localparam ST_SEND_PAY   = 4'd4;
    localparam ST_SEND_CRC_H = 4'd5;
    localparam ST_SEND_CRC_L = 4'd6;
    localparam ST_POLL_START = 4'd7;
    localparam ST_POLL       = 4'd8;
    localparam ST_RETRY_DROP = 4'd9;
    localparam ST_ADVANCE    = 4'd10;
    localparam ST_DONE       = 4'd11;
    localparam ST_STAGE_WRITE = 4'd12;
    localparam ST_SEND_PAY_PREFETCH = 4'd13;

    localparam FIFO_DEPTH = 4096;
    localparam [12:0] FIFO_DEPTH_COUNT = 13'd4096;
    localparam STAGE_DEPTH = 1024;
    localparam [15:0] MAX_PAYLOAD_LEN = 16'd1024;
    localparam [7:0] POLL_MAGIC = 8'hC3;
    localparam [7:0] POLL_CMD   = 8'hA7;
    localparam [7:0] POLL_DUMMY = 8'h00;
    localparam [7:0] RESP_ACK   = 8'h79;
    localparam [7:0] RESP_NACK  = 8'h1F;
    localparam [7:0] RESP_BUSY  = 8'h3C;
    localparam [7:0] POLL_TURNAROUND_CYCLES = 8'd64;
    localparam [31:0] TEST_TIME_LIMIT_CYCLES = 32'd2600000;

    reg [3:0]  state_q;
    reg [15:0] current_packet_id_q;
    reg [15:0] packets_done_q;
    reg [3:0]  retry_count_q;
    reg        test_done_q;
    reg        error_q;
    reg        last_ack_ok_q;
    reg        last_nack_q;
    reg        last_busy_q;
    reg        last_timeout_q;
    reg        last_invalid_q;
    reg [31:0] timeout_countdown_q;
    reg        timeout_terminal_q;
    reg [15:0] last_fail_packet_id_q;
    reg [31:0] last_rx_status_q;
    reg [15:0] active_payload_len_q;
    reg [15:0] active_packet_num_q;
    reg [7:0]  active_pattern_type_q;
    reg [3:0]  active_max_retry_q;
    reg [31:0] active_timeout_cfg_q;
    reg [31:0] elapsed_cycle_cnt_q;
    reg [31:0] last_test_cycles_q;
    reg [31:0] max_test_cycles_q;
    reg [31:0] over_time_limit_cnt_q;
    reg        test_cycles_captured_q;
    reg [10:0] stage_idx_q;
    reg [10:0] send_payload_idx_q;
    reg [2:0]  hdr_idx_q;
    reg [1:0]  poll_tx_idx_q;
    reg [7:0]  poll_gap_cnt_q;
    reg [15:0] crc_q;
    reg        packet_ready_q;
    reg        packet_sent_q;
    reg        result_ready_q;

    reg [11:0] fifo_wr_ptr_q;
    reg [11:0] fifo_rd_ptr_q;
    reg [12:0] fifo_level_q;
    reg [7:0]  source_byte_q;

    reg packet_event_q;
    reg attempt_event_q;
    reg ack_event_q;
    reg nack_event_q;
    reg timeout_event_q;
    reg retry_event_q;
    reg max_retry_fail_event_q;

    wire start_test_pulse_w;
    wire clear_stats_pulse_w;
    wire sw_reset_pulse_w;
    wire build_packet_pulse_w;
    wire send_once_pulse_w;
    wire accept_packet_pulse_w;
    wire retry_packet_pulse_w;
    wire drop_packet_pulse_w;
    wire poll_response_pulse_w;
    wire run_start_pulse_w;
    wire run_abort_pulse_w;
    wire rx_ack_commit_pulse_w;
    wire rx_ack_only_pulse_w;
    wire rx_nack_drop_pulse_w;
    wire rx_busy_hold_pulse_w;
    wire rx_clear_response_pulse_w;
    wire [15:0] cfg_payload_len_w;
    wire [15:0] cfg_packet_num_w;
    wire [7:0]  cfg_pattern_type_w;
    wire        cfg_retry_enable_w;
    wire        cfg_cpu_managed_enable_w;
    wire [3:0]  cfg_max_retry_w;
    wire [15:0] cfg_spi_clock_div_w;
    wire [31:0] cfg_timeout_cfg_w;
    wire rst_core_n_w;
    wire phy_tx_valid_w;
    wire phy_tx_ready_w;
    wire phy_tx_last_w;
    wire [7:0] phy_tx_data_w;
    wire phy_rx_valid_w;
    wire [7:0] phy_rx_data_w;
    wire [15:0] crc_next_w;
    wire crc_advance_w;
    wire fifo_wr_fire_w;
    wire fifo_rd_req_w;
    wire fifo_rd_commit_w;
    wire stage_wr_en_w;
    wire stage_rd_req_w;
    wire [7:0] fifo_rd_data_w;
    wire [7:0] stage_rd_data_w;
    wire [12:0] fifo_space_w;
    wire [31:0] tx_packet_cnt_w;
    wire [31:0] tx_attempt_cnt_w;
    wire [31:0] ack_cnt_w;
    wire [31:0] nack_cnt_w;
    wire [31:0] timeout_cnt_w;
    wire [31:0] retry_cnt_w;
    wire [31:0] max_retry_fail_cnt_w;
    wire [31:0] status_w;
    wire [7:0] header_byte_w;
    wire [7:0] payload_send_byte_w;
    wire [7:0] poll_byte_w;
    wire poll_response_window_w;
    wire can_retry_w;

    assign rst_core_n_w = rst_n && !sw_reset_pulse_w;
    assign fifo_wr_fire_w = (fifo_level_q < FIFO_DEPTH_COUNT);
    assign fifo_rd_req_w = (state_q == ST_STAGE) && (stage_idx_q < active_payload_len_q);
    assign fifo_rd_commit_w = (state_q == ST_STAGE_WRITE) &&
                              (stage_idx_q < active_payload_len_q);
    assign stage_wr_en_w = fifo_rd_commit_w;
    assign stage_rd_req_w = (state_q == ST_SEND_PAY_PREFETCH);
    assign fifo_space_w = FIFO_DEPTH_COUNT - fifo_level_q;
    assign tx_payload_ready = fifo_wr_fire_w;
    assign tx_payload_active = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign payload_send_byte_w = stage_rd_data_w;
    assign poll_byte_w = (poll_tx_idx_q == 2'd0) ? POLL_MAGIC :
                         (poll_tx_idx_q == 2'd1) ? POLL_CMD : POLL_DUMMY;
    assign poll_response_window_w = (state_q == ST_POLL) &&
                                    (poll_tx_idx_q == 2'd2) &&
                                    (poll_gap_cnt_q >= POLL_TURNAROUND_CYCLES);
    assign can_retry_w = (retry_count_q < active_max_retry_q);

    assign phy_tx_valid_w = ((state_q == ST_SEND_HDR) ||
                             (state_q == ST_SEND_PAY) ||
                             (state_q == ST_SEND_CRC_H) ||
                             (state_q == ST_SEND_CRC_L) ||
                             ((state_q == ST_POLL) &&
                              (poll_tx_idx_q < 2'd2 ||
                               (poll_gap_cnt_q >= POLL_TURNAROUND_CYCLES))));
    assign phy_tx_data_w = (state_q == ST_SEND_HDR)   ? header_byte_w :
                           (state_q == ST_SEND_PAY)   ? payload_send_byte_w :
                           (state_q == ST_SEND_CRC_H) ? crc_q[15:8] :
                           (state_q == ST_SEND_CRC_L) ? crc_q[7:0] :
                                                        poll_byte_w;
    assign phy_tx_last_w = (state_q == ST_SEND_CRC_L) ||
                           ((state_q == ST_POLL) && (poll_tx_idx_q == 2'd2));
    assign crc_advance_w = phy_tx_valid_w && phy_tx_ready_w &&
                           ((state_q == ST_SEND_HDR) || (state_q == ST_SEND_PAY));

    assign status_w = {1'b1, 1'b0,
                       (state_q == ST_POLL), (state_q == ST_SEND_HDR) ||
                       (state_q == ST_SEND_PAY) || (state_q == ST_SEND_CRC_H) ||
                       (state_q == ST_SEND_CRC_L),
                       (state_q == ST_STAGE), last_invalid_q, last_busy_q,
                       last_timeout_q, last_nack_q, last_ack_ok_q,
                       result_ready_q, packet_sent_q, packet_ready_q,
                       (state_q == ST_POLL), error_q, test_done_q,
                       ((state_q != ST_IDLE) && (state_q != ST_DONE))};
    assign debug_status = status_w;

    function [7:0] header_byte;
        input [2:0] index;
        input [15:0] packet_id;
        input [15:0] payload_len;
        input [7:0] pattern_type;
        begin
            case (index)
                3'd0: header_byte = 8'hA5;
                3'd1: header_byte = 8'h5A;
                3'd2: header_byte = packet_id[15:8];
                3'd3: header_byte = packet_id[7:0];
                3'd4: header_byte = payload_len[15:8];
                3'd5: header_byte = payload_len[7:0];
                default: header_byte = pattern_type;
            endcase
        end
    endfunction

    assign header_byte_w = header_byte(hdr_idx_q, current_packet_id_q,
                                       active_payload_len_q, active_pattern_type_q);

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
        .stat13({19'h00000, fifo_level_q}),
        .stat14({19'h00000, fifo_space_w}),
        .stat15({24'h000000, last_rx_status_q[7:0]}),
        .stat16(32'h0000_0000), .stat17(32'h0000_0000),
        .stat18(32'h0000_0000), .stat19(32'h0000_0000)
    );

    crc16_ccitt u_crc_step (
        .crc_in(crc_q),
        .data_in(phy_tx_data_w),
        .crc_out(crc_next_w)
    );

    spi_master_phy #(
        .SPI_CLOCK_DIV(FIXED_SPI_CLOCK_DIV)
    ) u_master_phy (
        .clk(clk), .rst_n(rst_core_n_w),
        .tx_valid(phy_tx_valid_w), .tx_ready(phy_tx_ready_w),
        .tx_data(phy_tx_data_w), .tx_last(phy_tx_last_w), .tx_done(),
        .rx_valid(phy_rx_valid_w), .rx_data(phy_rx_data_w),
        .rx_sample_valid(), .rx_sample_bit(), .clock_div(16'h0000),
        .cs_n(spi_cs_n), .sclk(spi_sclk), .mosi(spi_mosi), .miso(spi_miso)
    );

    tx_stat_counter u_stat (
        .clk(clk), .rst_n(rst_core_n_w), .clear(clear_stats_pulse_w),
        .packet_event(packet_event_q), .attempt_event(attempt_event_q),
        .ack_event(ack_event_q), .nack_event(nack_event_q),
        .timeout_event(timeout_event_q), .retry_event(retry_event_q),
        .max_retry_fail_event(max_retry_fail_event_q),
        .tx_packet_cnt(tx_packet_cnt_w), .tx_attempt_cnt(tx_attempt_cnt_w),
        .ack_cnt(ack_cnt_w), .nack_cnt(nack_cnt_w), .timeout_cnt(timeout_cnt_w),
        .retry_cnt(retry_cnt_w), .max_retry_fail_cnt(max_retry_fail_cnt_w)
    );

    // The FIFO and retry staging store are deliberately synchronous BRAMs.
    // ST_STAGE requests a FIFO byte; ST_STAGE_WRITE commits the registered
    // result to staging. Payload sends likewise prefetch before presenting a
    // byte to the SPI PHY.
    sync_sdp_byte_ram #(.ADDR_WIDTH(12)) u_fifo_ram (
        .clk(clk),
        .wr_en(fifo_wr_fire_w), .wr_addr(fifo_wr_ptr_q), .wr_data(source_byte_q),
        .rd_en(fifo_rd_req_w), .rd_addr(fifo_rd_ptr_q), .rd_data(fifo_rd_data_w)
    );

    sync_sdp_byte_ram #(.ADDR_WIDTH(10)) u_stage_ram (
        .clk(clk),
        .wr_en(stage_wr_en_w), .wr_addr(stage_idx_q[9:0]), .wr_data(fifo_rd_data_w),
        .rd_en(stage_rd_req_w), .rd_addr(send_payload_idx_q[9:0]), .rd_data(stage_rd_data_w)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q <= ST_IDLE;
            current_packet_id_q <= 16'h0000;
            packets_done_q <= 16'h0000;
            retry_count_q <= 4'h0;
            test_done_q <= 1'b0;
            error_q <= 1'b0;
            last_ack_ok_q <= 1'b0;
            last_nack_q <= 1'b0;
            last_busy_q <= 1'b0;
            last_timeout_q <= 1'b0;
            last_invalid_q <= 1'b0;
            timeout_countdown_q <= 32'h0000_0000;
            timeout_terminal_q <= 1'b0;
            last_fail_packet_id_q <= 16'h0000;
            last_rx_status_q <= 32'h0000_0000;
            active_payload_len_q <= 16'd16;
            active_packet_num_q <= 16'd1;
            active_pattern_type_q <= 8'h00;
            active_max_retry_q <= 4'd0;
            active_timeout_cfg_q <= 32'd2000;
            elapsed_cycle_cnt_q <= 32'h0000_0000;
            last_test_cycles_q <= 32'h0000_0000;
            max_test_cycles_q <= 32'h0000_0000;
            over_time_limit_cnt_q <= 32'h0000_0000;
            test_cycles_captured_q <= 1'b1;
            stage_idx_q <= 11'h000;
            send_payload_idx_q <= 11'h000;
            hdr_idx_q <= 3'h0;
            poll_tx_idx_q <= 2'h0;
            poll_gap_cnt_q <= 8'h00;
            crc_q <= 16'hFFFF;
            packet_ready_q <= 1'b0;
            packet_sent_q <= 1'b0;
            result_ready_q <= 1'b0;
            fifo_wr_ptr_q <= 12'h000;
            fifo_rd_ptr_q <= 12'h000;
            fifo_level_q <= 13'h0000;
            source_byte_q <= 8'h00;
            packet_event_q <= 1'b0;
            attempt_event_q <= 1'b0;
            ack_event_q <= 1'b0;
            nack_event_q <= 1'b0;
            timeout_event_q <= 1'b0;
            retry_event_q <= 1'b0;
            max_retry_fail_event_q <= 1'b0;
        end else begin
            packet_event_q <= 1'b0;
            attempt_event_q <= 1'b0;
            ack_event_q <= 1'b0;
            nack_event_q <= 1'b0;
            timeout_event_q <= 1'b0;
            retry_event_q <= 1'b0;
            max_retry_fail_event_q <= 1'b0;

            if (fifo_wr_fire_w) begin
                fifo_wr_ptr_q <= fifo_wr_ptr_q + 12'h001;
                source_byte_q <= source_byte_q + 8'h01;
            end
            if (fifo_rd_commit_w) begin
                fifo_rd_ptr_q <= fifo_rd_ptr_q + 12'h001;
            end
            case ({fifo_wr_fire_w, fifo_rd_commit_w})
                2'b10: fifo_level_q <= fifo_level_q + 13'h0001;
                2'b01: fifo_level_q <= fifo_level_q - 13'h0001;
                default: fifo_level_q <= fifo_level_q;
            endcase

            if (sw_reset_pulse_w || clear_stats_pulse_w) begin
                state_q <= ST_IDLE;
                current_packet_id_q <= 16'h0000;
                packets_done_q <= 16'h0000;
                retry_count_q <= 4'h0;
                test_done_q <= 1'b0;
                error_q <= 1'b0;
                last_ack_ok_q <= 1'b0;
                last_nack_q <= 1'b0;
                last_busy_q <= 1'b0;
                last_timeout_q <= 1'b0;
                last_invalid_q <= 1'b0;
                timeout_countdown_q <= 32'h0000_0000;
                timeout_terminal_q <= 1'b0;
                last_fail_packet_id_q <= 16'h0000;
                last_rx_status_q <= 32'h0000_0000;
                active_payload_len_q <= 16'd16;
                active_packet_num_q <= 16'd1;
                active_pattern_type_q <= 8'h00;
                active_max_retry_q <= 4'd0;
                active_timeout_cfg_q <= 32'd2000;
                elapsed_cycle_cnt_q <= 32'h0000_0000;
                last_test_cycles_q <= 32'h0000_0000;
                max_test_cycles_q <= 32'h0000_0000;
                over_time_limit_cnt_q <= 32'h0000_0000;
                test_cycles_captured_q <= 1'b1;
                stage_idx_q <= 11'h000;
                send_payload_idx_q <= 11'h000;
                hdr_idx_q <= 3'h0;
                poll_tx_idx_q <= 2'h0;
                poll_gap_cnt_q <= 8'h00;
                crc_q <= 16'hFFFF;
                packet_ready_q <= 1'b0;
                packet_sent_q <= 1'b0;
                result_ready_q <= 1'b0;
            end else begin
                if ((state_q != ST_IDLE) && (state_q != ST_DONE)) begin
                    elapsed_cycle_cnt_q <= elapsed_cycle_cnt_q + 32'h0000_0001;
                end

                case (state_q)
                    ST_IDLE: begin
                        if (start_test_pulse_w) begin
                            current_packet_id_q <= 16'h0000;
                            packets_done_q <= 16'h0000;
                            retry_count_q <= 4'h0;
                            test_done_q <= 1'b0;
                            error_q <= 1'b0;
                            result_ready_q <= 1'b0;
                            packet_ready_q <= 1'b0;
                            packet_sent_q <= 1'b0;
                            last_ack_ok_q <= 1'b0;
                            last_nack_q <= 1'b0;
                            last_busy_q <= 1'b0;
                            last_timeout_q <= 1'b0;
                            last_invalid_q <= 1'b0;
                            last_rx_status_q <= 32'h0000_0000;
                            active_payload_len_q <= cfg_payload_len_w;
                            active_packet_num_q <= cfg_packet_num_w;
                            active_pattern_type_q <= cfg_pattern_type_w;
                            active_max_retry_q <= cfg_max_retry_w;
                            active_timeout_cfg_q <= (cfg_timeout_cfg_w == 32'h0000_0000) ?
                                                    32'h0000_0001 : cfg_timeout_cfg_w;
                            elapsed_cycle_cnt_q <= 32'h0000_0001;
                            test_cycles_captured_q <= 1'b0;
                            if (cfg_packet_num_w == 16'h0000) begin
                                test_done_q <= 1'b1;
                                state_q <= ST_DONE;
                            end else if (cfg_payload_len_w > MAX_PAYLOAD_LEN) begin
                                error_q <= 1'b1;
                                test_done_q <= 1'b1;
                                state_q <= ST_DONE;
                            end else begin
                                state_q <= ST_WAIT_FIFO;
                            end
                        end
                    end

                    ST_WAIT_FIFO: begin
                        if (fifo_level_q >= {1'b0, active_payload_len_q[11:0]}) begin
                            stage_idx_q <= 11'h000;
                            packet_ready_q <= (active_payload_len_q == 16'h0000);
                            packet_sent_q <= 1'b0;
                            result_ready_q <= 1'b0;
                            packet_event_q <= 1'b1;
                            if (active_payload_len_q == 16'h0000) begin
                                hdr_idx_q <= 3'h0;
                                crc_q <= 16'hFFFF;
                                attempt_event_q <= 1'b1;
                                state_q <= ST_SEND_HDR;
                            end else begin
                                state_q <= ST_STAGE;
                            end
                        end
                    end

                    ST_STAGE: begin
                        if (fifo_rd_req_w) begin
                            state_q <= ST_STAGE_WRITE;
                        end
                    end

                    ST_STAGE_WRITE: begin
                        if (fifo_rd_commit_w) begin
                            if ((stage_idx_q + 11'h001) >= active_payload_len_q[10:0]) begin
                                packet_ready_q <= 1'b1;
                                hdr_idx_q <= 3'h0;
                                send_payload_idx_q <= 11'h000;
                                crc_q <= 16'hFFFF;
                                attempt_event_q <= 1'b1;
                                state_q <= ST_SEND_HDR;
                            end else begin
                                state_q <= ST_STAGE;
                            end
                            stage_idx_q <= stage_idx_q + 11'h001;
                        end
                    end

                    ST_SEND_HDR: begin
                        if (crc_advance_w) begin
                            crc_q <= crc_next_w;
                            if (hdr_idx_q == 3'd6) begin
                                if (active_payload_len_q == 16'h0000) begin
                                    state_q <= ST_SEND_CRC_H;
                                end else begin
                                    send_payload_idx_q <= 11'h000;
                                    state_q <= ST_SEND_PAY_PREFETCH;
                                end
                            end else begin
                                hdr_idx_q <= hdr_idx_q + 3'h1;
                            end
                        end
                    end

                    ST_SEND_PAY_PREFETCH: begin
                        // The BRAM captures this address at the edge ending
                        // this state; the following send state sees rd_data.
                        state_q <= ST_SEND_PAY;
                    end

                    ST_SEND_PAY: begin
                        if (crc_advance_w) begin
                            crc_q <= crc_next_w;
                            if ((send_payload_idx_q + 11'h001) >= active_payload_len_q[10:0]) begin
                                state_q <= ST_SEND_CRC_H;
                            end else begin
                                send_payload_idx_q <= send_payload_idx_q + 11'h001;
                                state_q <= ST_SEND_PAY_PREFETCH;
                            end
                        end
                    end

                    ST_SEND_CRC_H: begin
                        if (phy_tx_valid_w && phy_tx_ready_w) begin
                            state_q <= ST_SEND_CRC_L;
                        end
                    end

                    ST_SEND_CRC_L: begin
                        if (phy_tx_valid_w && phy_tx_ready_w) begin
                            packet_sent_q <= 1'b1;
                            state_q <= ST_POLL_START;
                        end
                    end

                    ST_POLL_START: begin
                        poll_tx_idx_q <= 2'h0;
                        poll_gap_cnt_q <= 8'h00;
                        // Load before entering ST_POLL.  The terminal flag is
                        // asserted when the count reaches zero, so expiry is
                        // observed on the same poll cycle as the legacy
                        // count-before-compare implementation.
                        timeout_countdown_q <= active_timeout_cfg_q;
                        timeout_terminal_q <= 1'b0;
                        result_ready_q <= 1'b0;
                        last_ack_ok_q <= 1'b0;
                        last_nack_q <= 1'b0;
                        last_busy_q <= 1'b0;
                        last_timeout_q <= 1'b0;
                        last_invalid_q <= 1'b0;
                        state_q <= ST_POLL;
                    end

                    ST_POLL: begin
                        if (timeout_countdown_q != 32'h0000_0000) begin
                            timeout_countdown_q <= timeout_countdown_q - 32'h0000_0001;
                        end
                        timeout_terminal_q <= (timeout_countdown_q == 32'h0000_0001);
                        if ((poll_tx_idx_q == 2'd2) &&
                            (poll_gap_cnt_q < POLL_TURNAROUND_CYCLES) &&
                            phy_tx_ready_w) begin
                            poll_gap_cnt_q <= poll_gap_cnt_q + 8'h01;
                        end
                        if (phy_tx_valid_w && phy_tx_ready_w && (poll_tx_idx_q < 2'd2)) begin
                            poll_tx_idx_q <= poll_tx_idx_q + 2'h1;
                        end

                        // Preserve timeout priority if a response lands on
                        // the terminal poll cycle.
                        if (timeout_terminal_q) begin
                            last_timeout_q <= 1'b1;
                            last_rx_status_q <= 32'h0000_0200;
                            result_ready_q <= 1'b1;
                            timeout_event_q <= 1'b1;
                            state_q <= ST_RETRY_DROP;
                        end else if (phy_rx_valid_w && poll_response_window_w) begin
                            result_ready_q <= 1'b1;
                            last_rx_status_q <= {20'h00000,
                                                 ((phy_rx_data_w != RESP_ACK) &&
                                                  (phy_rx_data_w != RESP_NACK) &&
                                                  (phy_rx_data_w != RESP_BUSY)),
                                                 (phy_rx_data_w == RESP_BUSY),
                                                 1'b0, 1'b1, phy_rx_data_w};
                            if (phy_rx_data_w == RESP_ACK) begin
                                last_ack_ok_q <= 1'b1;
                                ack_event_q <= 1'b1;
                                state_q <= ST_ADVANCE;
                            end else if (phy_rx_data_w == RESP_BUSY) begin
                                last_busy_q <= 1'b1;
                                state_q <= ST_POLL_START;
                            end else begin
                                last_nack_q <= (phy_rx_data_w == RESP_NACK);
                                last_invalid_q <= (phy_rx_data_w != RESP_NACK);
                                if (phy_rx_data_w == RESP_NACK) begin
                                    nack_event_q <= 1'b1;
                                end
                                state_q <= ST_RETRY_DROP;
                            end
                        end
                    end

                    ST_RETRY_DROP: begin
                        if (can_retry_w) begin
                            retry_count_q <= retry_count_q + 4'h1;
                            retry_event_q <= 1'b1;
                            hdr_idx_q <= 3'h0;
                            send_payload_idx_q <= 11'h000;
                            crc_q <= 16'hFFFF;
                            packet_sent_q <= 1'b0;
                            attempt_event_q <= 1'b1;
                            state_q <= ST_SEND_HDR;
                        end else begin
                            max_retry_fail_event_q <= 1'b1;
                            last_fail_packet_id_q <= current_packet_id_q;
                            error_q <= 1'b1;
                            state_q <= ST_ADVANCE;
                        end
                    end

                    ST_ADVANCE: begin
                        packet_ready_q <= 1'b0;
                        packet_sent_q <= 1'b0;
                        retry_count_q <= 4'h0;
                        packets_done_q <= packets_done_q + 16'h0001;
                        if ((packets_done_q + 16'h0001) >= active_packet_num_q) begin
                            test_done_q <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            current_packet_id_q <= current_packet_id_q + 16'h0001;
                            state_q <= ST_WAIT_FIFO;
                        end
                    end

                    ST_DONE: begin
                        if (!test_cycles_captured_q) begin
                            last_test_cycles_q <= elapsed_cycle_cnt_q;
                            if (elapsed_cycle_cnt_q > max_test_cycles_q) begin
                                max_test_cycles_q <= elapsed_cycle_cnt_q;
                            end
                            if (elapsed_cycle_cnt_q > TEST_TIME_LIMIT_CYCLES) begin
                                over_time_limit_cnt_q <= over_time_limit_cnt_q + 32'h0000_0001;
                            end
                            elapsed_cycle_cnt_q <= 32'h0000_0000;
                            test_cycles_captured_q <= 1'b1;
                        end
                        if (!start_test_pulse_w) begin
                            state_q <= ST_IDLE;
                        end
                    end

                    default: begin
                        state_q <= ST_IDLE;
                    end
                endcase
            end
        end
    end

endmodule
