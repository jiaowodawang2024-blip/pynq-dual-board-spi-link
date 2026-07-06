//------------------------------------------------------------------------------
// tb_spi_link_dual_rx_dma.v
//
// Dual TX boards to one hardware-managed RX with AXI-Stream DDR record output.
// The default clock model matches the AXU4EVP PL0-only design: RX/core and
// DMA-side AXIS use one PL clock while the two TX boards remain asynchronous.
// Optional plusargs can re-enable the older mixed-DMA-clock stress model.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_spi_link_dual_rx_dma;
    localparam TX_CTRL       = 8'h00;
    localparam TX_CFG0       = 8'h04;
    localparam TX_CFG1       = 8'h08;
    localparam TX_CFG2       = 8'h0C;
    localparam TX_SPI_CFG    = 8'h10;
    localparam TX_TIMEOUT    = 8'h14;
    localparam TX_STATUS     = 8'h18;
    localparam TX_PKT_CNT    = 8'h20;
    localparam TX_ATT_CNT    = 8'h24;
    localparam TX_ACK_CNT    = 8'h28;
    localparam TX_NACK_CNT   = 8'h2C;
    localparam TX_LAST_RESP  = 8'h5C;

    localparam TX_CTRL_CLEAR_STATS = 32'h0000_0002;
    localparam TX_CTRL_BUILD       = 32'h0000_0008;
    localparam TX_CTRL_SEND        = 32'h0000_0010;
    localparam TX_CTRL_ACCEPT      = 32'h0000_0020;
    localparam TX_CTRL_RETRY       = 32'h0000_0040;
    localparam TX_CTRL_POLL        = 32'h0000_0100;

    localparam TX_STATUS_PACKET_READY = 4;
    localparam TX_STATUS_PACKET_SENT  = 5;
    localparam TX_STATUS_RESULT_READY = 6;
    localparam TX_STATUS_ACK          = 7;
    localparam TX_STATUS_NACK         = 8;
    localparam TX_STATUS_BUSY_RESP    = 10;
    localparam TX_STATUS_POLL_BUSY    = 14;

    localparam RX_CTRL             = 8'h00;
    localparam RX_STATUS           = 8'h04;
    localparam RX_EXPECTED_RECORDS = 8'h08;
    localparam RX_CAPTURED_RECORDS = 8'h0C;
    localparam RX_AXIS_WORDS       = 8'h10;
    localparam RX_LANE0_RX_PKT     = 8'h30;
    localparam RX_LANE1_RX_PKT     = 8'h34;
    localparam RX_LANE0_ACCEPTED   = 8'h38;
    localparam RX_LANE1_ACCEPTED   = 8'h3C;
    localparam RX_LANE0_NACK       = 8'h48;
    localparam RX_LANE1_NACK       = 8'h4C;
    localparam RX_LANE0_BUSY       = 8'h50;
    localparam RX_LANE1_BUSY       = 8'h54;
    localparam RX_LANE0_CRC_ERR    = 8'h58;
    localparam RX_LANE1_CRC_ERR    = 8'h5C;
    localparam RX_LANE0_HDR_ERR    = 8'h60;
    localparam RX_LANE1_HDR_ERR    = 8'h64;
    localparam RX_LANE0_PAY_ERR    = 8'h68;
    localparam RX_LANE1_PAY_ERR    = 8'h6C;

    localparam RX_CTRL_CLEAR = 32'h0000_0001;
    localparam RX_CTRL_START = 32'h0000_0004;

    localparam RESP_ACK  = 8'h79;
    localparam RESP_BUSY = 8'h3C;
    localparam RECORD_MAGIC = 32'h5258_504B;
    localparam FAULT_REGION_HEADER  = 0;
    localparam FAULT_REGION_PAYLOAD = 1;
    localparam FAULT_REGION_TAIL    = 2;

    reg tx0_clk, tx1_clk, rx_core_clk, dma_clk;
    reg tx0_rst_n, tx1_rst_n, rx_core_rst_n, dma_rst_n;
    reg tx0_wr_en, tx0_rd_en, tx1_wr_en, tx1_rd_en, rx_wr_en, rx_rd_en;
    reg [7:0] tx0_addr, tx1_addr, rx_addr;
    reg [31:0] tx0_wr_data, tx1_wr_data, rx_wr_data;
    wire [31:0] tx0_rd_data, tx1_rd_data, rx_rd_data;
    wire [31:0] tx0_debug_status, tx1_debug_status;
    wire tx0_cs_n, tx0_sclk, tx0_mosi, tx0_miso;
    wire tx1_cs_n, tx1_sclk, tx1_mosi, tx1_miso;
    wire tx0_mosi_to_rx, tx1_mosi_to_rx;
    wire tx0_fault_match, tx1_fault_match;
    reg [7:0] tx0_payload_data, tx1_payload_data;
    wire tx0_payload_ready, tx0_payload_active;
    wire tx1_payload_ready, tx1_payload_active;

    wire rx_axis_tvalid, rx_axis_tready, rx_axis_tlast;
    wire [31:0] rx_axis_tdata;
    wire [3:0] rx_axis_tkeep;
    wire dma_axis_tvalid, dma_axis_tready, dma_axis_tlast;
    wire [31:0] dma_axis_tdata;
    wire [3:0] dma_axis_tkeep;
    wire cdc_overflow, cdc_underflow, cdc_error;
    reg dma_axis_ready_q;

    integer dma_ready_count;
    integer error_count;
    integer packets_per_lane;
    integer payload_len;
    integer total_records;
    integer words_per_record;
    integer expected_words;
    integer axis_word_count;
    integer source_axis_word_count;
    integer cdc_output_word_count;
    integer source_axis_tlast_count;
    integer axis_tlast_count;
    integer lane0_busy_seen;
    integer lane1_busy_seen;
    integer tx0_phase_ps, tx1_phase_ps, rx_phase_ps, dma_phase_ps;
    integer tx0_half_period_ps, tx1_half_period_ps;
    integer rx_half_period_ps, dma_half_period_ps;
    integer enable_backpressure;
    integer enable_busy_stress;
    integer enable_axis_cdc_stress;
    integer tx0_sclk_period_checks;
    integer tx1_sclk_period_checks;
    integer sclk_error_count;
    integer tx0_sclk_period_ok;
    integer tx1_sclk_period_ok;
    integer inject_spi_fault_once;
    integer allow_nack_retry;
    integer fault_lane;
    integer fault_packet;
    integer fault_region;
    integer fault_bit_index;
    integer expected_lane0_fault_nacks;
    integer expected_lane1_fault_nacks;
    integer seen_lane0_fault_nacks;
    integer seen_lane1_fault_nacks;
    integer expected_lane0_crc_errors;
    integer expected_lane1_crc_errors;
    integer expected_lane0_hdr_errors;
    integer expected_lane1_hdr_errors;
    integer expected_lane0_attempts;
    integer expected_lane1_attempts;
    integer expected_lane0_rx_packets;
    integer expected_lane1_rx_packets;
    realtime tx0_sclk_last_rise_ns;
    realtime tx1_sclk_last_rise_ns;
    reg tx0_sclk_have_last;
    reg tx1_sclk_have_last;
    reg [127:0] fault_region_arg;
    reg tx0_fault_arm;
    reg tx1_fault_arm;
    reg tx0_fault_frame_active;
    reg tx1_fault_frame_active;
    reg tx0_fault_consumed;
    reg tx1_fault_consumed;
    reg tx0_fault_missed;
    reg tx1_fault_missed;
    integer tx0_fault_bit_count;
    integer tx1_fault_bit_count;
    reg [31:0] axis_mem [0:262143];

    reg source_hold_valid;
    reg [31:0] source_hold_data;
    reg [3:0] source_hold_keep;
    reg source_hold_last;
    reg dma_hold_valid;
    reg [31:0] dma_hold_data;
    reg [3:0] dma_hold_keep;
    reg dma_hold_last;

`ifdef FSDB_KNOB
    initial begin
        if ("on" == `FSDB_KNOB) begin
            if (`FSDB_TIME_BGN > 0) begin
                #(`FSDB_TIME_BGN);
            end
            $fsdbDumpfile("simul_data/wave_form.fsdb");
            $fsdbDumpvars(0, tb_spi_link_dual_rx_dma);
        end
    end
`endif

    assign dma_axis_tready = dma_axis_ready_q;
    assign tx0_fault_match = tx0_fault_frame_active &&
                             !tx0_fault_consumed &&
                             (tx0_fault_bit_count == fault_bit_index);
    assign tx1_fault_match = tx1_fault_frame_active &&
                             !tx1_fault_consumed &&
                             (tx1_fault_bit_count == fault_bit_index);
    assign tx0_mosi_to_rx = tx0_mosi ^ tx0_fault_match;
    assign tx1_mosi_to_rx = tx1_mosi ^ tx1_fault_match;

    initial begin
        tx0_phase_ps = 0;
        if (!$value$plusargs("TX0_PHASE_PS=%d", tx0_phase_ps)) begin
            tx0_phase_ps = 0;
        end
        tx0_half_period_ps = 2500;
        if (!$value$plusargs("TX0_HALF_PERIOD_PS=%d", tx0_half_period_ps)) begin
            tx0_half_period_ps = 2500;
        end
        tx0_clk = 1'b0;
        #(tx0_phase_ps / 1000.0);
        forever #(tx0_half_period_ps / 1000.0) tx0_clk = ~tx0_clk;
    end

    initial begin
        tx1_phase_ps = 500;
        if (!$value$plusargs("TX1_PHASE_PS=%d", tx1_phase_ps)) begin
            tx1_phase_ps = 500;
        end
        tx1_half_period_ps = 2500;
        if (!$value$plusargs("TX1_HALF_PERIOD_PS=%d", tx1_half_period_ps)) begin
            tx1_half_period_ps = 2500;
        end
        tx1_clk = 1'b0;
        #(tx1_phase_ps / 1000.0);
        forever #(tx1_half_period_ps / 1000.0) tx1_clk = ~tx1_clk;
    end

    initial begin
        rx_phase_ps = 1000;
        if (!$value$plusargs("RX_PHASE_PS=%d", rx_phase_ps)) begin
            rx_phase_ps = 1000;
        end
        rx_half_period_ps = 2500;
        if (!$value$plusargs("RX_HALF_PERIOD_PS=%d", rx_half_period_ps)) begin
            rx_half_period_ps = 2500;
        end
        rx_core_clk = 1'b0;
        #(rx_phase_ps / 1000.0);
        forever #(rx_half_period_ps / 1000.0) rx_core_clk = ~rx_core_clk;
    end

    initial begin
        enable_axis_cdc_stress = $test$plusargs("AXIS_CDC_STRESS") ||
                                 $test$plusargs("LEGACY_MIXED_DMA_CLK");

        dma_phase_ps = 1000;
        if (!$value$plusargs("DMA_PHASE_PS=%d", dma_phase_ps)) begin
            if (enable_axis_cdc_stress) begin
                dma_phase_ps = 1500;
            end else if (!$value$plusargs("RX_PHASE_PS=%d", dma_phase_ps)) begin
                dma_phase_ps = 1000;
            end
        end
        dma_half_period_ps = 2500;
        if (!$value$plusargs("DMA_HALF_PERIOD_PS=%d", dma_half_period_ps)) begin
            if (enable_axis_cdc_stress) begin
                dma_half_period_ps = 3500;
            end else if (!$value$plusargs("RX_HALF_PERIOD_PS=%d", dma_half_period_ps)) begin
                dma_half_period_ps = 2500;
            end
        end
        dma_clk = 1'b0;
        #(dma_phase_ps / 1000.0);
        forever #(dma_half_period_ps / 1000.0) dma_clk = ~dma_clk;
    end

    spi_link_tx_top u_tx0 (
        .clk(tx0_clk),
        .rst_n(tx0_rst_n),
        .reg_wr_en(tx0_wr_en),
        .reg_wr_addr(tx0_addr),
        .reg_wr_data(tx0_wr_data),
        .reg_rd_en(tx0_rd_en),
        .reg_rd_addr(tx0_addr),
        .reg_rd_data(tx0_rd_data),
        .spi_cs_n(tx0_cs_n),
        .spi_sclk(tx0_sclk),
        .spi_mosi(tx0_mosi),
        .spi_miso(tx0_miso),
        .tx_payload_data(tx0_payload_data),
        .tx_payload_valid(1'b1),
        .tx_payload_ready(tx0_payload_ready),
        .tx_payload_active(tx0_payload_active),
        .debug_status(tx0_debug_status)
    );

    spi_link_tx_top u_tx1 (
        .clk(tx1_clk),
        .rst_n(tx1_rst_n),
        .reg_wr_en(tx1_wr_en),
        .reg_wr_addr(tx1_addr),
        .reg_wr_data(tx1_wr_data),
        .reg_rd_en(tx1_rd_en),
        .reg_rd_addr(tx1_addr),
        .reg_rd_data(tx1_rd_data),
        .spi_cs_n(tx1_cs_n),
        .spi_sclk(tx1_sclk),
        .spi_mosi(tx1_mosi),
        .spi_miso(tx1_miso),
        .tx_payload_data(tx1_payload_data),
        .tx_payload_valid(1'b1),
        .tx_payload_ready(tx1_payload_ready),
        .tx_payload_active(tx1_payload_active),
        .debug_status(tx1_debug_status)
    );

    spi_link_rx_dual_top u_rx (
        .clk(rx_core_clk),
        .rst_n(rx_core_rst_n),
        .reg_wr_en(rx_wr_en),
        .reg_wr_addr(rx_addr),
        .reg_wr_data(rx_wr_data),
        .reg_rd_en(rx_rd_en),
        .reg_rd_addr(rx_addr),
        .reg_rd_data(rx_rd_data),
        .spi0_cs_n(tx0_cs_n),
        .spi0_sclk(tx0_sclk),
        .spi0_mosi(tx0_mosi_to_rx),
        .spi0_miso(tx0_miso),
        .spi1_cs_n(tx1_cs_n),
        .spi1_sclk(tx1_sclk),
        .spi1_mosi(tx1_mosi_to_rx),
        .spi1_miso(tx1_miso),
        .m_axis_tvalid(rx_axis_tvalid),
        .m_axis_tready(rx_axis_tready),
        .m_axis_tdata(rx_axis_tdata),
        .m_axis_tkeep(rx_axis_tkeep),
        .m_axis_tlast(rx_axis_tlast),
        .dbg0_rx_valid(),
        .dbg0_rx_data(),
        .dbg0_packet_done(),
        .dbg0_ack_valid(),
        .dbg0_ack_data(),
        .dbg1_rx_valid(),
        .dbg1_rx_data(),
        .dbg1_packet_done(),
        .dbg1_ack_valid(),
        .dbg1_ack_data(),
        .capture_active_status(),
        .capture_done_status(),
        .lane0_active_status(),
        .lane1_active_status()
    );

    axis_async_fifo_model #(
        .DATA_W(32),
        .KEEP_W(4),
        .DEPTH(16)
    ) u_axis_cdc (
        .s_axis_aclk(rx_core_clk),
        .s_axis_aresetn(rx_core_rst_n),
        .s_axis_tvalid(rx_axis_tvalid),
        .s_axis_tready(rx_axis_tready),
        .s_axis_tdata(rx_axis_tdata),
        .s_axis_tkeep(rx_axis_tkeep),
        .s_axis_tlast(rx_axis_tlast),
        .m_axis_aclk(dma_clk),
        .m_axis_aresetn(dma_rst_n),
        .m_axis_tvalid(dma_axis_tvalid),
        .m_axis_tready(dma_axis_tready),
        .m_axis_tdata(dma_axis_tdata),
        .m_axis_tkeep(dma_axis_tkeep),
        .m_axis_tlast(dma_axis_tlast),
        .overflow(cdc_overflow),
        .underflow(cdc_underflow),
        .error(cdc_error)
    );

    always @(posedge tx0_clk or negedge tx0_rst_n) begin
        if (!tx0_rst_n) begin
            tx0_payload_data <= 8'h00;
        end else if (tx0_payload_ready) begin
            tx0_payload_data <= tx0_payload_data + 8'h01;
        end
    end

    always @(posedge tx1_clk or negedge tx1_rst_n) begin
        if (!tx1_rst_n) begin
            tx1_payload_data <= 8'h00;
        end else if (tx1_payload_ready) begin
            tx1_payload_data <= tx1_payload_data + 8'h01;
        end
    end

    always @(negedge tx0_cs_n or negedge tx0_rst_n) begin
        if (!tx0_rst_n) begin
            tx0_fault_frame_active <= 1'b0;
            tx0_fault_bit_count <= 0;
        end else if (tx0_fault_arm && !tx0_fault_consumed) begin
            tx0_fault_frame_active <= 1'b1;
            tx0_fault_bit_count <= 0;
            $display("FAULT_INJECT: lane0 frame armed target_bit=%0d", fault_bit_index);
        end
    end

    always @(posedge tx0_sclk or negedge tx0_rst_n) begin
        if (!tx0_rst_n) begin
            tx0_fault_consumed <= 1'b0;
        end else if (tx0_fault_frame_active && !tx0_cs_n) begin
            if (tx0_fault_match) begin
                tx0_fault_consumed <= 1'b1;
                $display("FAULT_INJECT: lane0 flipped MOSI bit %0d at t=%0t",
                         tx0_fault_bit_count, $time);
            end
            tx0_fault_bit_count <= tx0_fault_bit_count + 1;
        end
    end

    always @(posedge tx0_cs_n or negedge tx0_rst_n) begin
        if (!tx0_rst_n) begin
            tx0_fault_arm <= 1'b0;
            tx0_fault_missed <= 1'b0;
        end else begin
            if (tx0_fault_frame_active && !tx0_fault_consumed) begin
                tx0_fault_missed <= 1'b1;
                $display("ERROR: lane0 fault target bit %0d was not reached",
                         fault_bit_index);
                error_count = error_count + 1;
            end
            tx0_fault_frame_active <= 1'b0;
            tx0_fault_arm <= 1'b0;
        end
    end

    always @(negedge tx1_cs_n or negedge tx1_rst_n) begin
        if (!tx1_rst_n) begin
            tx1_fault_frame_active <= 1'b0;
            tx1_fault_bit_count <= 0;
        end else if (tx1_fault_arm && !tx1_fault_consumed) begin
            tx1_fault_frame_active <= 1'b1;
            tx1_fault_bit_count <= 0;
            $display("FAULT_INJECT: lane1 frame armed target_bit=%0d", fault_bit_index);
        end
    end

    always @(posedge tx1_sclk or negedge tx1_rst_n) begin
        if (!tx1_rst_n) begin
            tx1_fault_consumed <= 1'b0;
        end else if (tx1_fault_frame_active && !tx1_cs_n) begin
            if (tx1_fault_match) begin
                tx1_fault_consumed <= 1'b1;
                $display("FAULT_INJECT: lane1 flipped MOSI bit %0d at t=%0t",
                         tx1_fault_bit_count, $time);
            end
            tx1_fault_bit_count <= tx1_fault_bit_count + 1;
        end
    end

    always @(posedge tx1_cs_n or negedge tx1_rst_n) begin
        if (!tx1_rst_n) begin
            tx1_fault_arm <= 1'b0;
            tx1_fault_missed <= 1'b0;
        end else begin
            if (tx1_fault_frame_active && !tx1_fault_consumed) begin
                tx1_fault_missed <= 1'b1;
                $display("ERROR: lane1 fault target bit %0d was not reached",
                         fault_bit_index);
                error_count = error_count + 1;
            end
            tx1_fault_frame_active <= 1'b0;
            tx1_fault_arm <= 1'b0;
        end
    end

    always @(posedge rx_core_clk or negedge rx_core_rst_n) begin
        if (!rx_core_rst_n) begin
            source_axis_word_count <= 0;
            source_axis_tlast_count <= 0;
        end else if (rx_axis_tvalid && rx_axis_tready) begin
            source_axis_word_count <= source_axis_word_count + 1;
            if (rx_axis_tlast) begin
                source_axis_tlast_count <= source_axis_tlast_count + 1;
                if (source_axis_word_count != (expected_words - 1)) begin
                    $display("ERROR: source TLAST at word %0d expected %0d",
                             source_axis_word_count, expected_words - 1);
                    error_count = error_count + 1;
                end
            end
        end
    end

    always @(posedge dma_clk or negedge dma_rst_n) begin
        if (!dma_rst_n) begin
            axis_word_count <= 0;
            cdc_output_word_count <= 0;
            axis_tlast_count <= 0;
        end else if (dma_axis_tvalid && dma_axis_tready) begin
            axis_mem[axis_word_count] <= dma_axis_tdata;
            axis_word_count <= axis_word_count + 1;
            cdc_output_word_count <= cdc_output_word_count + 1;
            if (dma_axis_tlast) begin
                axis_tlast_count <= axis_tlast_count + 1;
                if (axis_word_count != (expected_words - 1)) begin
                    $display("ERROR: DMA TLAST at word %0d expected %0d",
                             axis_word_count, expected_words - 1);
                    error_count = error_count + 1;
                end
            end
        end
    end

    always @(posedge dma_clk or negedge dma_rst_n) begin
        if (!dma_rst_n) begin
            dma_axis_ready_q <= 1'b1;
            dma_ready_count <= 0;
        end else begin
            dma_ready_count <= dma_ready_count + 1;
            if (enable_busy_stress) begin
                dma_axis_ready_q <= (dma_ready_count[6:4] != 3'b010) &&
                                    (dma_ready_count[6:4] != 3'b011);
            end else if (enable_backpressure) begin
                dma_axis_ready_q <= (dma_ready_count[2:0] != 3'd0);
            end else begin
                dma_axis_ready_q <= 1'b1;
            end
        end
    end

    task automatic check_sclk_period;
        input integer lane;
        input realtime last_rise_ns;
        input integer half_period_ps;
        output integer period_ok;
        realtime expected_ns;
        realtime actual_ns;
        realtime delta_ns;
        begin
            period_ok = 0;
            expected_ns = (half_period_ps * 8) / 1000.0;
            actual_ns = $realtime - last_rise_ns;
            delta_ns = actual_ns - expected_ns;
            if (delta_ns < 0.0) begin
                delta_ns = -delta_ns;
            end
            if (delta_ns <= 0.025) begin
                period_ok = 1;
            end else if (actual_ns < (expected_ns - 0.025)) begin
                $display("ERROR: lane%0d SCLK period got %0.3f ns expected %0.3f ns",
                         lane, actual_ns, expected_ns);
                sclk_error_count = sclk_error_count + 1;
                error_count = error_count + 1;
            end
        end
    endtask

    always @(posedge tx0_sclk or negedge tx0_rst_n) begin
        if (!tx0_rst_n) begin
            tx0_sclk_have_last <= 1'b0;
            tx0_sclk_last_rise_ns <= 0.0;
            tx0_sclk_period_ok <= 0;
        end else if (!tx0_cs_n) begin
            if (tx0_sclk_have_last) begin
                check_sclk_period(0, tx0_sclk_last_rise_ns,
                                  tx0_half_period_ps, tx0_sclk_period_ok);
                if (tx0_sclk_period_ok) begin
                    tx0_sclk_period_checks = tx0_sclk_period_checks + 1;
                end
            end
            tx0_sclk_last_rise_ns <= $realtime;
            tx0_sclk_have_last <= 1'b1;
        end
    end

    always @(posedge tx0_cs_n or negedge tx0_rst_n) begin
        if (!tx0_rst_n) begin
            tx0_sclk_have_last <= 1'b0;
        end else begin
            tx0_sclk_have_last <= 1'b0;
        end
    end

    always @(posedge tx1_sclk or negedge tx1_rst_n) begin
        if (!tx1_rst_n) begin
            tx1_sclk_have_last <= 1'b0;
            tx1_sclk_last_rise_ns <= 0.0;
            tx1_sclk_period_ok <= 0;
        end else if (!tx1_cs_n) begin
            if (tx1_sclk_have_last) begin
                check_sclk_period(1, tx1_sclk_last_rise_ns,
                                  tx1_half_period_ps, tx1_sclk_period_ok);
                if (tx1_sclk_period_ok) begin
                    tx1_sclk_period_checks = tx1_sclk_period_checks + 1;
                end
            end
            tx1_sclk_last_rise_ns <= $realtime;
            tx1_sclk_have_last <= 1'b1;
        end
    end

    always @(posedge tx1_cs_n or negedge tx1_rst_n) begin
        if (!tx1_rst_n) begin
            tx1_sclk_have_last <= 1'b0;
        end else begin
            tx1_sclk_have_last <= 1'b0;
        end
    end

    always @(posedge rx_core_clk or negedge rx_core_rst_n) begin
        if (!rx_core_rst_n) begin
            source_hold_valid <= 1'b0;
            source_hold_data <= 32'h0;
            source_hold_keep <= 4'h0;
            source_hold_last <= 1'b0;
        end else begin
            check_axis_protocol("source", rx_axis_tvalid, rx_axis_tready,
                                rx_axis_tdata, rx_axis_tkeep, rx_axis_tlast,
                                source_hold_valid, source_hold_data,
                                source_hold_keep, source_hold_last);
        end
    end

    always @(posedge dma_clk or negedge dma_rst_n) begin
        if (!dma_rst_n) begin
            dma_hold_valid <= 1'b0;
            dma_hold_data <= 32'h0;
            dma_hold_keep <= 4'h0;
            dma_hold_last <= 1'b0;
        end else begin
            check_axis_protocol("dma", dma_axis_tvalid, dma_axis_tready,
                                dma_axis_tdata, dma_axis_tkeep, dma_axis_tlast,
                                dma_hold_valid, dma_hold_data,
                                dma_hold_keep, dma_hold_last);
        end
    end

    task automatic check_axis_protocol;
        input [80*8-1:0] name;
        input valid;
        input ready;
        input [31:0] data;
        input [3:0] keep;
        input last;
        inout hold_valid;
        inout [31:0] hold_data;
        inout [3:0] hold_keep;
        inout hold_last;
        begin
            if ((valid !== 1'b0) && (valid !== 1'b1)) begin
                $display("ERROR: %0s AXIS TVALID is X/Z", name);
                error_count = error_count + 1;
            end
            if ((ready !== 1'b0) && (ready !== 1'b1)) begin
                $display("ERROR: %0s AXIS TREADY is X/Z", name);
                error_count = error_count + 1;
            end
            if (valid) begin
                if ((^data === 1'bx) || (^keep === 1'bx) ||
                    ((last !== 1'b0) && (last !== 1'b1))) begin
                    $display("ERROR: %0s AXIS payload contains X/Z data=0x%08x keep=0x%x last=%b",
                             name, data, keep, last);
                    error_count = error_count + 1;
                end
                if (keep !== 4'hF) begin
                    $display("ERROR: %0s AXIS TKEEP got 0x%x expected 0xf", name, keep);
                    error_count = error_count + 1;
                end
            end
            if (hold_valid && valid) begin
                if ((data !== hold_data) || (keep !== hold_keep) ||
                    (last !== hold_last)) begin
                    $display("ERROR: %0s AXIS changed while stalled old=0x%08x/%x/%b new=0x%08x/%x/%b",
                             name, hold_data, hold_keep, hold_last, data, keep, last);
                    error_count = error_count + 1;
                end
            end
            hold_valid = valid && !ready;
            hold_data = data;
            hold_keep = keep;
            hold_last = last;
        end
    endtask

    task automatic wait_lane_cycles;
        input integer lane;
        input integer cycles;
        integer i;
        begin
            for (i = 0; i < cycles; i = i + 1) begin
                if (lane == 0) begin
                    @(posedge tx0_clk);
                end else begin
                    @(posedge tx1_clk);
                end
            end
        end
    endtask

    task automatic tx_write;
        input integer lane;
        input [7:0] addr;
        input [31:0] data;
        begin
            if (lane == 0) begin
                @(posedge tx0_clk);
                tx0_addr = addr;
                tx0_wr_data = data;
                tx0_wr_en = 1'b1;
                @(posedge tx0_clk);
                tx0_wr_en = 1'b0;
            end else begin
                @(posedge tx1_clk);
                tx1_addr = addr;
                tx1_wr_data = data;
                tx1_wr_en = 1'b1;
                @(posedge tx1_clk);
                tx1_wr_en = 1'b0;
            end
        end
    endtask

    task automatic tx_read;
        input integer lane;
        input [7:0] addr;
        output [31:0] data;
        begin
            if (lane == 0) begin
                @(posedge tx0_clk);
                tx0_addr = addr;
                tx0_rd_en = 1'b1;
                @(posedge tx0_clk);
                tx0_rd_en = 1'b0;
                @(posedge tx0_clk);
                data = tx0_rd_data;
            end else begin
                @(posedge tx1_clk);
                tx1_addr = addr;
                tx1_rd_en = 1'b1;
                @(posedge tx1_clk);
                tx1_rd_en = 1'b0;
                @(posedge tx1_clk);
                data = tx1_rd_data;
            end
        end
    endtask

    task automatic rx_write;
        input [7:0] addr;
        input [31:0] data;
        begin
            @(posedge rx_core_clk);
            rx_addr = addr;
            rx_wr_data = data;
            rx_wr_en = 1'b1;
            @(posedge rx_core_clk);
            rx_wr_en = 1'b0;
        end
    endtask

    task automatic rx_read;
        input [7:0] addr;
        output [31:0] data;
        begin
            @(posedge rx_core_clk);
            rx_addr = addr;
            rx_rd_en = 1'b1;
            @(posedge rx_core_clk);
            rx_rd_en = 1'b0;
            @(posedge rx_core_clk);
            data = rx_rd_data;
        end
    endtask

    task automatic wait_tx_bit;
        input integer lane;
        input integer bit_index;
        input [160*8-1:0] name;
        reg [31:0] status;
        integer i;
        begin
            status = 32'h0;
            for (i = 0; i < 2000000; i = i + 1) begin
                tx_read(lane, TX_STATUS, status);
                if (status[bit_index]) begin
                    i = 2000000;
                end
            end
            if (!status[bit_index]) begin
                $display("ERROR: lane%0d timeout waiting TX %0s status=0x%08x",
                         lane, name, status);
                error_count = error_count + 1;
            end
        end
    endtask

    task automatic wait_rx_done;
        reg [31:0] status;
        integer i;
        begin
            status = 32'h0;
            for (i = 0; i < 20000000; i = i + 1) begin
                rx_read(RX_STATUS, status);
                if (status[1]) begin
                    i = 20000000;
                end
            end
            if (!status[1]) begin
                $display("ERROR: timeout waiting RX capture done status=0x%08x",
                         status);
                error_count = error_count + 1;
            end
        end
    endtask

    task automatic arm_fault_if_selected;
        input integer lane;
        input integer pkt_idx;
        begin
            if (inject_spi_fault_once &&
                (lane == fault_lane) &&
                (pkt_idx == fault_packet) &&
                !tx0_fault_consumed &&
                !tx1_fault_consumed) begin
                if (lane == 0) begin
                    tx0_fault_arm = 1'b1;
                end else begin
                    tx1_fault_arm = 1'b1;
                end
                $display("FAULT_INJECT: arming lane%0d packet%0d region=%0d bit=%0d",
                         lane, pkt_idx, fault_region, fault_bit_index);
            end
        end
    endtask

    function automatic is_expected_fault_nack;
        input integer lane;
        input integer pkt_idx;
        begin
            is_expected_fault_nack =
                allow_nack_retry &&
                inject_spi_fault_once &&
                (lane == fault_lane) &&
                (pkt_idx == fault_packet) &&
                (((lane == 0) && (seen_lane0_fault_nacks == 0)) ||
                 ((lane == 1) && (seen_lane1_fault_nacks == 0)));
        end
    endfunction

    task automatic tx_build_send_poll_accept;
        input integer lane;
        input integer pkt_idx;
        reg [31:0] status;
        reg [31:0] last_resp;
        integer poll_iter;
        integer done;
        begin
            tx_write(lane, TX_CTRL, TX_CTRL_BUILD);
            wait_tx_bit(lane, TX_STATUS_PACKET_READY, "packet ready");
            arm_fault_if_selected(lane, pkt_idx);
            tx_write(lane, TX_CTRL, TX_CTRL_SEND);
            wait_tx_bit(lane, TX_STATUS_PACKET_SENT, "packet sent");
            done = 0;
            for (poll_iter = 0; poll_iter < 512; poll_iter = poll_iter + 1) begin
                tx_poll_fresh(lane, status, last_resp);
                if (status[TX_STATUS_ACK] && (last_resp[7:0] == RESP_ACK)) begin
                    tx_write(lane, TX_CTRL, TX_CTRL_ACCEPT);
                    done = 1;
                    poll_iter = 512;
                end else if (status[TX_STATUS_BUSY_RESP] && (last_resp[7:0] == RESP_BUSY)) begin
                    if (lane == 0) begin
                        lane0_busy_seen = lane0_busy_seen + 1;
                    end else begin
                        lane1_busy_seen = lane1_busy_seen + 1;
                    end
                    wait_lane_cycles(lane, 16);
                end else if (status[TX_STATUS_NACK]) begin
                    if (is_expected_fault_nack(lane, pkt_idx)) begin
                        $display("FAULT_RECOVERY: lane%0d packet%0d observed expected NACK resp=0x%02x, retrying",
                                 lane, pkt_idx, last_resp[7:0]);
                        if (lane == 0) begin
                            seen_lane0_fault_nacks = seen_lane0_fault_nacks + 1;
                        end else begin
                            seen_lane1_fault_nacks = seen_lane1_fault_nacks + 1;
                        end
                    end else begin
                        $display("ERROR: lane%0d packet%0d unexpected NACK status=0x%08x resp=0x%02x",
                                 lane, pkt_idx, status, last_resp[7:0]);
                        error_count = error_count + 1;
                    end
                    tx_write(lane, TX_CTRL, TX_CTRL_RETRY);
                    wait_tx_bit(lane, TX_STATUS_PACKET_SENT, "retry packet sent");
                end else begin
                    $display("ERROR: lane%0d packet%0d unexpected poll status=0x%08x resp=0x%02x",
                             lane, pkt_idx, status, last_resp[7:0]);
                    error_count = error_count + 1;
                    poll_iter = 512;
                end
            end
            if (!done) begin
                $display("ERROR: lane%0d packet%0d did not receive ACK", lane, pkt_idx);
                error_count = error_count + 1;
            end
        end
    endtask

    task automatic tx_poll_fresh;
        input integer lane;
        output [31:0] status;
        output [31:0] last_resp;
        reg [31:0] initial_status;
        integer i;
        integer saw_clear_or_busy;
        integer got_fresh;
        begin
            tx_read(lane, TX_STATUS, initial_status);
            tx_write(lane, TX_CTRL, TX_CTRL_POLL);
            saw_clear_or_busy = !initial_status[TX_STATUS_RESULT_READY];
            got_fresh = 0;

            for (i = 0; i < 20000; i = i + 1) begin
                tx_read(lane, TX_STATUS, status);
                if (!status[TX_STATUS_RESULT_READY] || status[TX_STATUS_POLL_BUSY]) begin
                    saw_clear_or_busy = 1;
                end
                if (saw_clear_or_busy && status[TX_STATUS_RESULT_READY] &&
                    !status[TX_STATUS_POLL_BUSY]) begin
                    got_fresh = 1;
                    i = 20000;
                end
            end

            if (!got_fresh) begin
                $display("ERROR: lane%0d timeout waiting fresh poll status=0x%08x",
                         lane, status);
                error_count = error_count + 1;
            end
            tx_read(lane, TX_LAST_RESP, last_resp);
        end
    endtask

    task automatic run_tx_lane;
        input integer lane;
        integer pkt;
        begin
            for (pkt = 0; pkt < packets_per_lane; pkt = pkt + 1) begin
                tx_build_send_poll_accept(lane, pkt);
            end
        end
    endtask

    function [7:0] payload_byte_from_word;
        input [31:0] word;
        input integer byte_index;
        begin
            case (byte_index[1:0])
                2'd0: payload_byte_from_word = word[31:24];
                2'd1: payload_byte_from_word = word[23:16];
                2'd2: payload_byte_from_word = word[15:8];
                default: payload_byte_from_word = word[7:0];
            endcase
        end
    endfunction

    task automatic verify_axis_records;
        integer idx;
        integer rec;
        integer lane;
        integer flags;
        integer packet_id;
        integer got_payload_len;
        integer got_words;
        integer lane0_expected_id;
        integer lane1_expected_id;
        integer payload_idx;
        integer payload_word_idx;
        reg [31:0] word;
        reg [7:0] got_byte;
        reg [7:0] exp_byte;
        begin
            idx = 0;
            lane0_expected_id = 0;
            lane1_expected_id = 0;
            for (rec = 0; rec < total_records; rec = rec + 1) begin
                if (axis_mem[idx] !== RECORD_MAGIC) begin
                    $display("ERROR: record%0d bad magic word_idx=%0d got=0x%08x",
                             rec, idx, axis_mem[idx]);
                    error_count = error_count + 1;
                end
                lane = axis_mem[idx + 1][31:24];
                flags = axis_mem[idx + 1][23:16];
                packet_id = axis_mem[idx + 1][15:0];
                got_payload_len = axis_mem[idx + 2][31:16];
                got_words = axis_mem[idx + 2][15:0];
                if (got_payload_len != payload_len) begin
                    $display("ERROR: record%0d lane%0d payload_len got %0d expected %0d",
                             rec, lane, got_payload_len, payload_len);
                    error_count = error_count + 1;
                end
                if (got_words != words_per_record) begin
                    $display("ERROR: record%0d lane%0d words got %0d expected %0d",
                             rec, lane, got_words, words_per_record);
                    error_count = error_count + 1;
                end
                if (lane == 0) begin
                    if (packet_id != lane0_expected_id) begin
                        $display("ERROR: lane0 packet id got %0d expected %0d",
                                 packet_id, lane0_expected_id);
                        error_count = error_count + 1;
                    end
                    lane0_expected_id = lane0_expected_id + 1;
                end else if (lane == 1) begin
                    if (packet_id != lane1_expected_id) begin
                        $display("ERROR: lane1 packet id got %0d expected %0d",
                                 packet_id, lane1_expected_id);
                        error_count = error_count + 1;
                    end
                    lane1_expected_id = lane1_expected_id + 1;
                end else begin
                    $display("ERROR: record%0d invalid lane %0d", rec, lane);
                    error_count = error_count + 1;
                end
                if ((flags & 8'h07) != 8'h07) begin
                    $display("ERROR: record%0d lane%0d flags=0x%02x", rec, lane, flags);
                    error_count = error_count + 1;
                end
                for (payload_idx = 0; payload_idx < payload_len; payload_idx = payload_idx + 1) begin
                    payload_word_idx = idx + 4 + (payload_idx / 4);
                    word = axis_mem[payload_word_idx];
                    got_byte = payload_byte_from_word(word, payload_idx);
                    exp_byte = ((packet_id * payload_len) + payload_idx) & 8'hFF;
                    if (got_byte !== exp_byte) begin
                        $display("ERROR: record%0d lane%0d packet%0d payload[%0d] got=0x%02x expected=0x%02x",
                                 rec, lane, packet_id, payload_idx, got_byte, exp_byte);
                        error_count = error_count + 1;
                        payload_idx = payload_len;
                    end
                end
                idx = idx + got_words;
            end
            if (lane0_expected_id != packets_per_lane) begin
                $display("ERROR: lane0 record count got %0d expected %0d",
                         lane0_expected_id, packets_per_lane);
                error_count = error_count + 1;
            end
            if (lane1_expected_id != packets_per_lane) begin
                $display("ERROR: lane1 record count got %0d expected %0d",
                         lane1_expected_id, packets_per_lane);
                error_count = error_count + 1;
            end
        end
    endtask

    task automatic expect_reg;
        input [7:0] addr;
        input [31:0] exp;
        input [160*8-1:0] name;
        reg [31:0] got;
        begin
            rx_read(addr, got);
            if (got !== exp) begin
                $display("ERROR: %0s expected %0d got %0d (0x%08x)",
                         name, exp, got, got);
                error_count = error_count + 1;
            end
        end
    endtask

    task automatic expect_tx_reg;
        input integer lane;
        input [7:0] addr;
        input [31:0] exp;
        input [160*8-1:0] name;
        reg [31:0] got;
        begin
            tx_read(lane, addr, got);
            if (got !== exp) begin
                $display("ERROR: lane%0d %0s expected %0d got %0d (0x%08x)",
                         lane, name, exp, got, got);
                error_count = error_count + 1;
            end
        end
    endtask

    initial begin
        tx0_rst_n = 1'b0; tx1_rst_n = 1'b0;
        rx_core_rst_n = 1'b0; dma_rst_n = 1'b0;
        tx0_wr_en = 1'b0; tx0_rd_en = 1'b0; tx1_wr_en = 1'b0; tx1_rd_en = 1'b0;
        rx_wr_en = 1'b0; rx_rd_en = 1'b0;
        tx0_addr = 8'h00; tx1_addr = 8'h00; rx_addr = 8'h00;
        tx0_wr_data = 32'h0; tx1_wr_data = 32'h0; rx_wr_data = 32'h0;
        tx0_payload_data = 8'h00; tx1_payload_data = 8'h00;
        dma_axis_ready_q = 1'b1;
        dma_ready_count = 0;
        error_count = 0;
        lane0_busy_seen = 0;
        lane1_busy_seen = 0;
        payload_len = 90;
        packets_per_lane = 8;
        source_axis_word_count = 0;
        cdc_output_word_count = 0;
        axis_word_count = 0;
        source_axis_tlast_count = 0;
        axis_tlast_count = 0;
        tx0_sclk_period_checks = 0;
        tx1_sclk_period_checks = 0;
        sclk_error_count = 0;
        tx0_sclk_period_ok = 0;
        tx1_sclk_period_ok = 0;
        tx0_sclk_have_last = 1'b0;
        tx1_sclk_have_last = 1'b0;
        tx0_sclk_last_rise_ns = 0.0;
        tx1_sclk_last_rise_ns = 0.0;
        inject_spi_fault_once = 0;
        allow_nack_retry = 0;
        fault_lane = 0;
        fault_packet = 1;
        fault_region = FAULT_REGION_PAYLOAD;
        fault_bit_index = -1;
        fault_region_arg = "PAYLOAD";
        expected_lane0_fault_nacks = 0;
        expected_lane1_fault_nacks = 0;
        seen_lane0_fault_nacks = 0;
        seen_lane1_fault_nacks = 0;
        expected_lane0_crc_errors = 0;
        expected_lane1_crc_errors = 0;
        expected_lane0_hdr_errors = 0;
        expected_lane1_hdr_errors = 0;
        expected_lane0_attempts = 0;
        expected_lane1_attempts = 0;
        expected_lane0_rx_packets = 0;
        expected_lane1_rx_packets = 0;
        tx0_fault_arm = 1'b0;
        tx1_fault_arm = 1'b0;
        tx0_fault_frame_active = 1'b0;
        tx1_fault_frame_active = 1'b0;
        tx0_fault_consumed = 1'b0;
        tx1_fault_consumed = 1'b0;
        tx0_fault_missed = 1'b0;
        tx1_fault_missed = 1'b0;
        tx0_fault_bit_count = 0;
        tx1_fault_bit_count = 0;
        source_hold_valid = 1'b0;
        dma_hold_valid = 1'b0;
        enable_backpressure = $test$plusargs("AXIS_BACKPRESSURE");
        enable_busy_stress = $test$plusargs("CDC_STRESS_BUSY");
        enable_axis_cdc_stress = $test$plusargs("AXIS_CDC_STRESS") ||
                                 $test$plusargs("LEGACY_MIXED_DMA_CLK");

        if ($test$plusargs("FULL_720X4")) begin
            packets_per_lane = 720 * 4;
        end
        if (!$value$plusargs("PACKETS_PER_LANE=%d", packets_per_lane)) begin
            packets_per_lane = packets_per_lane;
        end
        if (!$value$plusargs("PAYLOAD_LEN=%d", payload_len)) begin
            payload_len = payload_len;
        end
        if (packets_per_lane < 2) begin
            fault_packet = 0;
        end
        inject_spi_fault_once = $test$plusargs("INJECT_SPI_FAULT_ONCE");
        allow_nack_retry = $test$plusargs("ALLOW_NACK_RETRY") || inject_spi_fault_once;
        if (!$value$plusargs("FAULT_LANE=%d", fault_lane)) begin
            fault_lane = 0;
        end
        if (!$value$plusargs("FAULT_PACKET=%d", fault_packet)) begin
            fault_packet = fault_packet;
        end
        if ($value$plusargs("FAULT_REGION=%s", fault_region_arg)) begin
            if (fault_region_arg == "HEADER") begin
                fault_region = FAULT_REGION_HEADER;
            end else if (fault_region_arg == "PAYLOAD") begin
                fault_region = FAULT_REGION_PAYLOAD;
            end else if (fault_region_arg == "TAIL") begin
                fault_region = FAULT_REGION_TAIL;
            end else begin
                $display("ERROR: unsupported FAULT_REGION=%0s", fault_region_arg);
                error_count = error_count + 1;
            end
        end
        if (!$value$plusargs("FAULT_BIT_INDEX=%d", fault_bit_index)) begin
            case (fault_region)
                FAULT_REGION_HEADER: fault_bit_index = 16;
                FAULT_REGION_PAYLOAD: fault_bit_index = (7 * 8) + 3;
                default: fault_bit_index = (7 + payload_len) * 8;
            endcase
        end
        if (inject_spi_fault_once) begin
            if ((fault_lane != 0) && (fault_lane != 1)) begin
                $display("ERROR: FAULT_LANE must be 0 or 1, got %0d", fault_lane);
                error_count = error_count + 1;
            end
            if ((fault_packet < 0) || (fault_packet >= packets_per_lane)) begin
                $display("ERROR: FAULT_PACKET %0d outside packet range 0..%0d",
                         fault_packet, packets_per_lane - 1);
                error_count = error_count + 1;
            end
            if ((fault_region == FAULT_REGION_PAYLOAD) && (payload_len <= 0)) begin
                $display("ERROR: PAYLOAD fault requires PAYLOAD_LEN > 0");
                error_count = error_count + 1;
            end
            if (fault_bit_index < 0) begin
                $display("ERROR: FAULT_BIT_INDEX must be non-negative, got %0d",
                         fault_bit_index);
                error_count = error_count + 1;
            end

            if (fault_lane == 0) begin
                expected_lane0_fault_nacks = 1;
                expected_lane0_crc_errors = 1;
            end else begin
                expected_lane1_fault_nacks = 1;
                expected_lane1_crc_errors = 1;
            end
        end
        if (!$value$plusargs("TX0_PHASE_PS=%d", tx0_phase_ps)) begin
            tx0_phase_ps = 0;
        end
        if (!$value$plusargs("TX1_PHASE_PS=%d", tx1_phase_ps)) begin
            tx1_phase_ps = 500;
        end
        if (!$value$plusargs("RX_PHASE_PS=%d", rx_phase_ps)) begin
            rx_phase_ps = 1000;
        end
        if (!$value$plusargs("DMA_PHASE_PS=%d", dma_phase_ps)) begin
            if (enable_axis_cdc_stress) begin
                dma_phase_ps = 1500;
            end else if (!$value$plusargs("RX_PHASE_PS=%d", dma_phase_ps)) begin
                dma_phase_ps = 1000;
            end
        end
        if (!$value$plusargs("TX0_HALF_PERIOD_PS=%d", tx0_half_period_ps)) begin
            tx0_half_period_ps = 2500;
        end
        if (!$value$plusargs("TX1_HALF_PERIOD_PS=%d", tx1_half_period_ps)) begin
            tx1_half_period_ps = 2500;
        end
        if (!$value$plusargs("RX_HALF_PERIOD_PS=%d", rx_half_period_ps)) begin
            rx_half_period_ps = 2500;
        end
        if (!$value$plusargs("DMA_HALF_PERIOD_PS=%d", dma_half_period_ps)) begin
            if (enable_axis_cdc_stress) begin
                dma_half_period_ps = 3500;
            end else if (!$value$plusargs("RX_HALF_PERIOD_PS=%d", dma_half_period_ps)) begin
                dma_half_period_ps = 2500;
            end
        end

        words_per_record = 4 + ((payload_len + 3) / 4);
        total_records = packets_per_lane * 2;
        expected_words = total_records * words_per_record;
        expected_lane0_attempts = packets_per_lane + expected_lane0_fault_nacks;
        expected_lane1_attempts = packets_per_lane + expected_lane1_fault_nacks;
        expected_lane0_rx_packets = packets_per_lane + expected_lane0_fault_nacks;
        expected_lane1_rx_packets = packets_per_lane + expected_lane1_fault_nacks;

        $display("CONFIG: tx0_half_period_ps=%0d tx1_half_period_ps=%0d rx_half_period_ps=%0d dma_half_period_ps=%0d",
                 tx0_half_period_ps, tx1_half_period_ps,
                 rx_half_period_ps, dma_half_period_ps);
        $display("CONFIG: tx0_phase_ps=%0d tx1_phase_ps=%0d rx_phase_ps=%0d dma_phase_ps=%0d",
                 tx0_phase_ps, tx1_phase_ps, rx_phase_ps, dma_phase_ps);
        $display("CONFIG: packets_per_lane=%0d payload_len=%0d total_records=%0d expected_words=%0d backpressure=%0d busy_stress=%0d axis_cdc_stress=%0d",
                 packets_per_lane, payload_len, total_records, expected_words,
                 enable_backpressure, enable_busy_stress, enable_axis_cdc_stress);
        $display("CONFIG: inject_spi_fault_once=%0d allow_nack_retry=%0d fault_lane=%0d fault_packet=%0d fault_region=%0s fault_bit_index=%0d",
                 inject_spi_fault_once, allow_nack_retry, fault_lane,
                 fault_packet, fault_region_arg, fault_bit_index);
        $fflush();

        repeat (20) @(posedge tx0_clk);
        tx0_rst_n = 1'b1;
        repeat (2) @(posedge tx1_clk);
        tx1_rst_n = 1'b1;
        repeat (2) @(posedge rx_core_clk);
        rx_core_rst_n = 1'b1;
        repeat (2) @(posedge dma_clk);
        dma_rst_n = 1'b1;
        repeat (20) @(posedge rx_core_clk);

        tx_write(0, TX_CFG0, payload_len);
        tx_write(0, TX_CFG1, packets_per_lane);
        tx_write(0, TX_CFG2, 32'h0000_0200);
        tx_write(0, TX_SPI_CFG, 32'd1);
        tx_write(0, TX_TIMEOUT, 32'd100000);
        tx_write(0, TX_CTRL, TX_CTRL_CLEAR_STATS);

        tx_write(1, TX_CFG0, payload_len);
        tx_write(1, TX_CFG1, packets_per_lane);
        tx_write(1, TX_CFG2, 32'h0000_0200);
        tx_write(1, TX_SPI_CFG, 32'd1);
        tx_write(1, TX_TIMEOUT, 32'd100000);
        tx_write(1, TX_CTRL, TX_CTRL_CLEAR_STATS);

        rx_write(RX_CTRL, RX_CTRL_CLEAR);
        rx_write(RX_EXPECTED_RECORDS, total_records);
        rx_write(RX_CTRL, RX_CTRL_START);

        fork
            run_tx_lane(0);
            run_tx_lane(1);
        join

        wait_rx_done();
        repeat (100) @(posedge dma_clk);

        if (source_axis_word_count != expected_words) begin
            $display("ERROR: source AXIS words got %0d expected %0d",
                     source_axis_word_count, expected_words);
            error_count = error_count + 1;
        end
        if (cdc_output_word_count != expected_words) begin
            $display("ERROR: CDC output words got %0d expected %0d",
                     cdc_output_word_count, expected_words);
            error_count = error_count + 1;
        end
        if (axis_word_count != expected_words) begin
            $display("ERROR: DMA AXIS words got %0d expected %0d",
                     axis_word_count, expected_words);
            error_count = error_count + 1;
        end
        if (source_axis_tlast_count != 1) begin
            $display("ERROR: source AXIS TLAST count got %0d expected 1",
                     source_axis_tlast_count);
            error_count = error_count + 1;
        end
        if (axis_tlast_count != 1) begin
            $display("ERROR: DMA AXIS TLAST count got %0d expected 1", axis_tlast_count);
            error_count = error_count + 1;
        end
        if (cdc_error) begin
            $display("ERROR: CDC FIFO flags overflow=%0d underflow=%0d",
                     cdc_overflow, cdc_underflow);
            error_count = error_count + 1;
        end
        if (enable_busy_stress && ((lane0_busy_seen + lane1_busy_seen) == 0)) begin
            $display("NOTE: CDC_STRESS_BUSY did not observe BUSY polls in this CPU-managed traffic pattern");
        end

        verify_axis_records();

        if (seen_lane0_fault_nacks != expected_lane0_fault_nacks) begin
            $display("ERROR: lane0 expected fault NACKs got %0d expected %0d",
                     seen_lane0_fault_nacks, expected_lane0_fault_nacks);
            error_count = error_count + 1;
        end
        if (seen_lane1_fault_nacks != expected_lane1_fault_nacks) begin
            $display("ERROR: lane1 expected fault NACKs got %0d expected %0d",
                     seen_lane1_fault_nacks, expected_lane1_fault_nacks);
            error_count = error_count + 1;
        end
        if (inject_spi_fault_once && !tx0_fault_consumed && !tx1_fault_consumed) begin
            $display("ERROR: configured SPI fault was never consumed");
            error_count = error_count + 1;
        end

        expect_tx_reg(0, TX_PKT_CNT, packets_per_lane, "tx packet count");
        expect_tx_reg(1, TX_PKT_CNT, packets_per_lane, "tx packet count");
        expect_tx_reg(0, TX_ATT_CNT, expected_lane0_attempts, "tx attempt count");
        expect_tx_reg(1, TX_ATT_CNT, expected_lane1_attempts, "tx attempt count");
        expect_tx_reg(0, TX_ACK_CNT, packets_per_lane, "tx ack count");
        expect_tx_reg(1, TX_ACK_CNT, packets_per_lane, "tx ack count");
        expect_tx_reg(0, TX_NACK_CNT, expected_lane0_fault_nacks, "tx nack count");
        expect_tx_reg(1, TX_NACK_CNT, expected_lane1_fault_nacks, "tx nack count");

        expect_reg(RX_CAPTURED_RECORDS, total_records, "captured records");
        expect_reg(RX_AXIS_WORDS, expected_words, "rx source axis word count");
        expect_reg(RX_LANE0_RX_PKT, expected_lane0_rx_packets, "lane0 rx packets");
        expect_reg(RX_LANE1_RX_PKT, expected_lane1_rx_packets, "lane1 rx packets");
        expect_reg(RX_LANE0_ACCEPTED, packets_per_lane, "lane0 accepted");
        expect_reg(RX_LANE1_ACCEPTED, packets_per_lane, "lane1 accepted");
        expect_reg(RX_LANE0_NACK, expected_lane0_fault_nacks, "lane0 nack");
        expect_reg(RX_LANE1_NACK, expected_lane1_fault_nacks, "lane1 nack");
        expect_reg(RX_LANE0_CRC_ERR, expected_lane0_crc_errors, "lane0 crc");
        expect_reg(RX_LANE1_CRC_ERR, expected_lane1_crc_errors, "lane1 crc");
        expect_reg(RX_LANE0_HDR_ERR, expected_lane0_hdr_errors, "lane0 header");
        expect_reg(RX_LANE1_HDR_ERR, expected_lane1_hdr_errors, "lane1 header");
        if (tx0_sclk_period_checks < 4) begin
            $display("ERROR: lane0 SCLK period checks got %0d expected at least 4",
                     tx0_sclk_period_checks);
            error_count = error_count + 1;
        end
        if (tx1_sclk_period_checks < 4) begin
            $display("ERROR: lane1 SCLK period checks got %0d expected at least 4",
                     tx1_sclk_period_checks);
            error_count = error_count + 1;
        end

        $display("RESULT: source_words=%0d cdc_words=%0d dma_words=%0d lane0_busy_polls=%0d lane1_busy_polls=%0d expected_nacks=%0d/%0d seen_nacks=%0d/%0d sclk_checks=%0d/%0d sclk_errors=%0d",
                 source_axis_word_count, cdc_output_word_count, axis_word_count,
                 lane0_busy_seen, lane1_busy_seen,
                 expected_lane0_fault_nacks, expected_lane1_fault_nacks,
                 seen_lane0_fault_nacks, seen_lane1_fault_nacks,
                 tx0_sclk_period_checks, tx1_sclk_period_checks, sclk_error_count);
        if (error_count == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL error_count=%0d", error_count);
        end
        #100;
        $finish;
    end

endmodule
