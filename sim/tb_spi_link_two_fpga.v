//------------------------------------------------------------------------------
// tb_spi_link_two_fpga.v
//
// Two-FPGA SPI link testbench. Instantiates TX master and RX slave tops,
// connects SPI pins, injects link faults, and checks counters.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_spi_link_two_fpga;
    localparam TX_CTRL      = 8'h00;
    localparam TX_CFG0      = 8'h04;
    localparam TX_CFG1      = 8'h08;
    localparam TX_CFG2      = 8'h0C;
    localparam TX_SPI_CFG   = 8'h10;
    localparam TX_TIMEOUT   = 8'h14;
    localparam TX_STATUS    = 8'h18;
    localparam TX_PKT_CNT   = 8'h20;
    localparam TX_ATT_CNT   = 8'h24;
    localparam TX_ACK_CNT   = 8'h28;
    localparam TX_NACK_CNT  = 8'h2C;
    localparam TX_TO_CNT    = 8'h30;
    localparam TX_RETRY_CNT = 8'h34;
    localparam TX_FAIL_CNT  = 8'h38;
    localparam TX_CUR_ID    = 8'h3C;
    localparam TX_LAST_FAIL = 8'h40;
    localparam TX_LAST_RX   = 8'h44;
    localparam CTRL_START_TEST    = 32'h0000_0001;
    localparam CTRL_CLEAR_STATS   = 32'h0000_0002;
    localparam CTRL_BUILD_PACKET  = 32'h0000_0008;
    localparam CTRL_SEND_ONCE     = 32'h0000_0010;
    localparam CTRL_ACCEPT_PACKET = 32'h0000_0020;
    localparam CTRL_RETRY_PACKET  = 32'h0000_0040;
    localparam CTRL_DROP_PACKET   = 32'h0000_0080;
    localparam CTRL_POLL_RESPONSE = 32'h0000_0100;
    localparam STATUS_PACKET_READY = 4;
    localparam STATUS_PACKET_SENT  = 5;
    localparam STATUS_RESULT_READY = 6;
    localparam STATUS_ACK_OK       = 7;
    localparam STATUS_NACK         = 8;
    localparam STATUS_TIMEOUT      = 9;

    localparam RX_CTRL      = 8'h00;
    localparam RX_STATUS    = 8'h04;
    localparam RX_PKT_CNT   = 8'h20;
    localparam RX_ACK_CNT   = 8'h24;
    localparam RX_NACK_CNT  = 8'h28;
    localparam RX_CRC_ERR   = 8'h2C;
    localparam RX_HDR_ERR   = 8'h30;
    localparam RX_SEQ_ERR   = 8'h34;
    localparam RX_PAY_ERR   = 8'h38;
    localparam RX_PER_RUN_CNT = 8'h50;
    localparam RX_LIFETIME_CNT = 8'h54;
    localparam RX_RUN_STATE = 8'h58;
    localparam RX_LAST_ACKED = 8'h5C;
    localparam RX_CTRL_CLEAR_STATS = 32'h0000_0001;
    localparam RX_CTRL_SW_RESET    = 32'h0000_0002;
    localparam RX_CTRL_RUN_START   = 32'h0000_0004;
    localparam RX_CTRL_RUN_ABORT   = 32'h0000_0008;
    localparam RX_STATUS_RUN_ACTIVE = 4;
    localparam RX_STATUS_RUN_DONE   = 5;
    localparam RX_STATUS_RUN_ERROR  = 6;
    localparam RX_RUN_STATE_ACTIVE  = 16;
    localparam RX_RUN_STATE_DONE    = 17;
    localparam RX_RUN_STATE_ERROR   = 18;

    reg clk;
    reg rst_n;
    reg tx_wr_en, tx_rd_en, rx_wr_en, rx_rd_en;
    reg [7:0] tx_addr, rx_addr;
    reg [31:0] tx_wr_data, rx_wr_data;
    wire [31:0] tx_rd_data, rx_rd_data;
    wire [31:0] tx_debug_status;
    wire spi_cs_n, spi_sclk, spi_mosi_raw, spi_miso_raw;
    wire spi_mosi_to_rx, spi_miso_to_tx;
    wire rx_dbg_rx_valid;
    wire [7:0] rx_dbg_rx_data;
    wire rx_dbg_packet_done;
    wire rx_dbg_ack_valid;
    wire [7:0] rx_dbg_ack_data;
    wire tx_payload_ready_unused, tx_payload_active_unused;
    wire [7:0] rx_payload_data_unused;
    wire rx_payload_valid_unused, rx_payload_last_unused;
    reg force_mosi_flip;
    reg inject_flip_enable;
    reg drop_miso;
    reg spi_miso_delayed;
    reg [7:0] miso_delay_pipe;
    reg [3:0] miso_delay_cycles;
    reg ack_diag_enable;
    reg [7:0] ack_diag_shift;
    reg dump_360_full;
    reg dump_all;
    integer ack_diag_bit_count;
    integer ack_diag_case_id;
    integer spi_edge_count;
    integer error_count;
    integer cycle_count;
    integer continuous_run_count;
    reg prev_phy_ready;
    reg prev_builder_done;
    reg [7:0] prev_ack_gap_cnt;

    assign spi_mosi_to_rx = force_mosi_flip ? ~spi_mosi_raw : spi_mosi_raw;
    assign spi_miso_to_tx = drop_miso ? 1'b0 : spi_miso_delayed;

    spi_link_tx_top u_tx (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(tx_wr_en), .reg_wr_addr(tx_addr), .reg_wr_data(tx_wr_data),
        .reg_rd_en(tx_rd_en), .reg_rd_addr(tx_addr), .reg_rd_data(tx_rd_data),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi_raw), .spi_miso(spi_miso_to_tx),
        .tx_payload_data(8'h00), .tx_payload_valid(1'b0),
        .tx_payload_ready(tx_payload_ready_unused),
        .tx_payload_active(tx_payload_active_unused),
        .debug_status(tx_debug_status)
    );

    spi_link_rx_top u_rx (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(rx_wr_en), .reg_wr_addr(rx_addr), .reg_wr_data(rx_wr_data),
        .reg_rd_en(rx_rd_en), .reg_rd_addr(rx_addr), .reg_rd_data(rx_rd_data),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi_to_rx), .spi_miso(spi_miso_raw),
        .dbg_rx_valid(rx_dbg_rx_valid), .dbg_rx_data(rx_dbg_rx_data),
        .dbg_packet_done(rx_dbg_packet_done), .dbg_ack_valid(rx_dbg_ack_valid),
        .dbg_ack_data(rx_dbg_ack_data),
        .rx_payload_data(rx_payload_data_unused),
        .rx_payload_valid(rx_payload_valid_unused),
        .rx_payload_ready(1'b1),
        .rx_payload_last(rx_payload_last_unused)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge spi_sclk or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            spi_edge_count <= 0;
            force_mosi_flip <= 1'b0;
        end else begin
            spi_edge_count <= spi_edge_count + 1;
            if (inject_flip_enable && (spi_edge_count == 96)) begin
                force_mosi_flip <= 1'b1;
                inject_flip_enable <= 1'b0;
            end else begin
                force_mosi_flip <= 1'b0;
            end
        end
    end

    always @* begin
        case (miso_delay_cycles)
            4'd0: spi_miso_delayed = spi_miso_raw;
            4'd1: spi_miso_delayed = miso_delay_pipe[0];
            4'd2: spi_miso_delayed = miso_delay_pipe[1];
            4'd3: spi_miso_delayed = miso_delay_pipe[2];
            4'd4: spi_miso_delayed = miso_delay_pipe[3];
            4'd5: spi_miso_delayed = miso_delay_pipe[4];
            4'd6: spi_miso_delayed = miso_delay_pipe[5];
            4'd7: spi_miso_delayed = miso_delay_pipe[6];
            default: spi_miso_delayed = miso_delay_pipe[7];
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            miso_delay_pipe <= 8'h00;
        end else begin
            miso_delay_pipe <= {miso_delay_pipe[6:0], spi_miso_raw};
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cycle_count <= 0;
            prev_phy_ready <= 1'b0;
            prev_builder_done <= 1'b0;
            prev_ack_gap_cnt <= 8'h00;
        end else begin
            cycle_count <= cycle_count + 1;
            prev_phy_ready <= u_tx.phy_tx_ready_w;
            prev_builder_done <= u_tx.builder_done_w;
            prev_ack_gap_cnt <= u_tx.ack_gap_cnt_q;

            if ((u_tx.ack_gap_cnt_q > prev_ack_gap_cnt) && !u_tx.phy_tx_ready_w) begin
                $display("ERROR: ACK gap changed while PHY busy at cycle=%0d old=%0d new=%0d state=%0d",
                         cycle_count, prev_ack_gap_cnt, u_tx.ack_gap_cnt_q, u_tx.state_q);
                error_count = error_count + 1;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ack_diag_shift = 8'h00;
            ack_diag_bit_count = 0;
        end else if (!ack_diag_enable) begin
            ack_diag_shift = 8'h00;
            ack_diag_bit_count = 0;
        end else begin
            if (rx_dbg_ack_valid) begin
                $display("ACK_DIAG case=%0d t=%0t RX_ACK valid data=0x%02x raw_miso=%b tx_miso=%b",
                         ack_diag_case_id, $time, rx_dbg_ack_data, spi_miso_raw, spi_miso_to_tx);
            end
            if (u_tx.ack_sample_en_w) begin
                ack_diag_shift = {ack_diag_shift[6:0], u_tx.phy_rx_sample_bit_w};
                ack_diag_bit_count = ack_diag_bit_count + 1;
                $display("ACK_DIAG case=%0d t=%0t TX_SAMPLE bit=%0d value=%b shift=0x%02x raw_miso=%b tx_miso=%b",
                         ack_diag_case_id, $time, ack_diag_bit_count,
                         u_tx.phy_rx_sample_bit_w, ack_diag_shift,
                         spi_miso_raw, spi_miso_to_tx);
                if (ack_diag_bit_count == 8) begin
                    $display("ACK_DIAG case=%0d t=%0t TX_SAMPLE_BYTE first8=0x%02x",
                             ack_diag_case_id, $time, ack_diag_shift);
                end
            end
            if (u_tx.ack_seq_ack_w || u_tx.ack_seq_nack_w) begin
                $display("ACK_DIAG case=%0d t=%0t TX_DETECT ack=%b nack=%b shift=0x%02x state=%0d",
                         ack_diag_case_id, $time, u_tx.ack_seq_ack_w,
                         u_tx.ack_seq_nack_w, u_tx.ack_shift_next_w, u_tx.state_q);
            end
            if (u_tx.phy_rx_valid_w && ((u_tx.state_q == 3'd4) || (u_tx.state_q == 3'd5))) begin
                $display("ACK_DIAG case=%0d t=%0t TX_RX_BYTE data=0x%02x state=%0d use_ack=%b",
                         ack_diag_case_id, $time, u_tx.phy_rx_data_w,
                         u_tx.state_q, u_tx.use_ack_byte_q);
            end
        end
    end

    task tx_write;
        input [7:0] addr;
        input [31:0] data;
        begin
            @(negedge clk);
            tx_addr = addr; tx_wr_data = data; tx_wr_en = 1'b1; tx_rd_en = 1'b0;
            @(negedge clk);
            tx_wr_en = 1'b0; tx_wr_data = 32'h0;
        end
    endtask

    task rx_write;
        input [7:0] addr;
        input [31:0] data;
        begin
            @(negedge clk);
            rx_addr = addr; rx_wr_data = data; rx_wr_en = 1'b1; rx_rd_en = 1'b0;
            @(negedge clk);
            rx_wr_en = 1'b0; rx_wr_data = 32'h0;
        end
    endtask

    task tx_read;
        input [7:0] addr;
        output [31:0] data;
        begin
            @(negedge clk);
            tx_addr = addr; tx_rd_en = 1'b1; tx_wr_en = 1'b0;
            @(posedge clk); #1 data = tx_rd_data;
            @(negedge clk);
            tx_rd_en = 1'b0;
        end
    endtask

    task rx_read;
        input [7:0] addr;
        output [31:0] data;
        begin
            @(negedge clk);
            rx_addr = addr; rx_rd_en = 1'b1; rx_wr_en = 1'b0;
            @(posedge clk); #1 data = rx_rd_data;
            @(negedge clk);
            rx_rd_en = 1'b0;
        end
    endtask

    task clear_all;
        begin
            tx_write(TX_CTRL, CTRL_CLEAR_STATS);
            rx_write(RX_CTRL, RX_CTRL_CLEAR_STATS);
            repeat (5) @(posedge clk);
        end
    endtask

    task rx_run_start;
        begin
            rx_write(RX_CTRL, RX_CTRL_RUN_START);
            repeat (5) @(posedge clk);
            expect_reg(1'b0, RX_PER_RUN_CNT, 32'd0, "rx run_start per_run_count");
            expect_reg(1'b0, RX_RUN_STATE, 32'h0001_0000, "rx run_start expected0 active");
        end
    endtask

    task rx_run_abort;
        begin
            rx_write(RX_CTRL, RX_CTRL_RUN_ABORT);
            repeat (5) @(posedge clk);
            expect_reg(1'b0, RX_PER_RUN_CNT, 32'd0, "rx run_abort per_run_count");
            expect_reg(1'b0, RX_RUN_STATE, 32'h0000_0000, "rx run_abort state");
        end
    endtask

    task configure_tx;
        input [15:0] payload_len;
        input [15:0] packet_num;
        input [7:0] pattern_type;
        input retry_enable;
        input [3:0] max_retry;
        begin
            tx_write(TX_CFG0, {16'h0000, payload_len});
            tx_write(TX_CFG1, {16'h0000, packet_num});
            tx_write(TX_CFG2, {16'h0000, max_retry, 3'b000, retry_enable, pattern_type});
            tx_write(TX_SPI_CFG, 32'd2);
            tx_write(TX_TIMEOUT, 32'd700);
        end
    endtask

    task configure_tx_full;
        input [15:0] payload_len;
        input [15:0] packet_num;
        input [7:0] pattern_type;
        input retry_enable;
        input [3:0] max_retry;
        input [15:0] spi_clock_div;
        input [31:0] timeout_cfg;
        begin
            tx_write(TX_CFG0, {16'h0000, payload_len});
            tx_write(TX_CFG1, {16'h0000, packet_num});
            tx_write(TX_CFG2, {16'h0000, max_retry, 3'b000, retry_enable, pattern_type});
            tx_write(TX_SPI_CFG, {16'h0000, spi_clock_div});
            tx_write(TX_TIMEOUT, timeout_cfg);
        end
    endtask

    task configure_tx_cpu;
        input [15:0] payload_len;
        input [15:0] packet_num;
        input [7:0] pattern_type;
        input [3:0] max_retry;
        input [15:0] spi_clock_div;
        input [31:0] timeout_cfg;
        begin
            tx_write(TX_CFG0, {16'h0000, payload_len});
            tx_write(TX_CFG1, {16'h0000, packet_num});
            tx_write(TX_CFG2, {16'h0000, max_retry, 2'b00, 1'b1, 1'b0, pattern_type});
            tx_write(TX_SPI_CFG, {16'h0000, spi_clock_div});
            tx_write(TX_TIMEOUT, timeout_cfg);
            tx_write(TX_CTRL, CTRL_CLEAR_STATS);
            repeat (5) @(posedge clk);
        end
    endtask

    task wait_tx_status_bit;
        input integer bit_index;
        input [160*8-1:0] name;
        reg [31:0] status;
        integer i;
        begin
            status = 32'h0;
            for (i = 0; i < 2000000; i = i + 1) begin
                tx_read(TX_STATUS, status);
                if (status[bit_index]) i = 2000000;
            end
            if (!status[bit_index]) begin
                $display("ERROR: timeout waiting for TX status bit %0d in %0s, status=0x%08x",
                         bit_index, name, status);
                error_count = error_count + 1;
            end
        end
    endtask

    task cpu_build_packet;
        begin
            tx_write(TX_CTRL, CTRL_BUILD_PACKET);
            wait_tx_status_bit(STATUS_PACKET_READY, "cpu_build_packet");
        end
    endtask

    task cpu_send_once;
        begin
            tx_write(TX_CTRL, CTRL_SEND_ONCE);
            wait_tx_status_bit(STATUS_PACKET_SENT, "cpu_send_once");
        end
    endtask

    task cpu_retry_once;
        begin
            tx_write(TX_CTRL, CTRL_RETRY_PACKET);
            wait_tx_status_bit(STATUS_PACKET_SENT, "cpu_retry_once");
        end
    endtask

    task cpu_poll_response;
        begin
            tx_write(TX_CTRL, CTRL_POLL_RESPONSE);
            wait_tx_status_bit(STATUS_RESULT_READY, "cpu_poll_response");
        end
    endtask

    task run_cpu_managed_clean_case;
        integer pkt;
        reg [31:0] status;
        begin
            $display("TEST: CPU-managed BRAM clean ACK/accept");
            clear_all();
            configure_tx_cpu(16'd16, 16'd3, 8'h00, 4'd3, 16'd2, 32'd700);
            for (pkt = 0; pkt < 3; pkt = pkt + 1) begin
                cpu_build_packet();
                cpu_send_once();
                cpu_poll_response();
                tx_read(TX_STATUS, status);
                if (!status[STATUS_ACK_OK] || status[STATUS_NACK] || status[STATUS_TIMEOUT]) begin
                    $display("ERROR: cpu clean packet %0d expected ACK status=0x%08x", pkt, status);
                    error_count = error_count + 1;
                end
                tx_write(TX_CTRL, CTRL_ACCEPT_PACKET);
                repeat (10) @(posedge clk);
            end
            expect_reg(1'b1, TX_PKT_CNT, 32'd3, "cpu clean tx_packet_cnt");
            expect_reg(1'b1, TX_ATT_CNT, 32'd3, "cpu clean tx_attempt_cnt");
            expect_reg(1'b1, TX_ACK_CNT, 32'd3, "cpu clean tx_ack_cnt");
            expect_reg(1'b1, TX_RETRY_CNT, 32'd0, "cpu clean tx_retry_cnt");
            expect_reg(1'b0, RX_PKT_CNT, 32'd3, "cpu clean rx_packet_cnt");
            expect_reg(1'b0, RX_ACK_CNT, 32'd3, "cpu clean rx_ack_cnt");
        end
    endtask

    task run_cpu_managed_retry_case;
        reg [31:0] status;
        begin
            $display("TEST: CPU-managed BRAM retry same packet after NACK");
            clear_all();
            configure_tx_cpu(16'd32, 16'd1, 8'h00, 4'd3, 16'd2, 32'd700);
            cpu_build_packet();
            inject_flip_enable = 1'b1;
            cpu_send_once();
            cpu_poll_response();
            tx_read(TX_STATUS, status);
            if (!status[STATUS_NACK]) begin
                $display("ERROR: cpu retry expected first attempt NACK status=0x%08x", status);
                error_count = error_count + 1;
            end
            cpu_retry_once();
            cpu_poll_response();
            tx_read(TX_STATUS, status);
            if (!status[STATUS_ACK_OK]) begin
                $display("ERROR: cpu retry expected second attempt ACK status=0x%08x", status);
                error_count = error_count + 1;
            end
            tx_write(TX_CTRL, CTRL_ACCEPT_PACKET);
            repeat (10) @(posedge clk);
            expect_reg(1'b1, TX_PKT_CNT, 32'd1, "cpu retry tx_packet_cnt");
            expect_reg(1'b1, TX_ATT_CNT, 32'd2, "cpu retry tx_attempt_cnt");
            expect_reg(1'b1, TX_NACK_CNT, 32'd1, "cpu retry tx_nack_cnt");
            expect_reg(1'b1, TX_ACK_CNT, 32'd1, "cpu retry tx_ack_cnt");
            expect_reg(1'b1, TX_RETRY_CNT, 32'd1, "cpu retry tx_retry_cnt");
            expect_reg(1'b1, TX_FAIL_CNT, 32'd0, "cpu retry fail_cnt");
        end
    endtask

    task run_cpu_managed_timeout_drop_case;
        reg [31:0] status;
        begin
            $display("TEST: CPU-managed BRAM timeout/drop");
            clear_all();
            configure_tx_cpu(16'd16, 16'd1, 8'h02, 4'd1, 16'd2, 32'd700);
            cpu_build_packet();
            drop_miso = 1'b1;
            cpu_send_once();
            cpu_poll_response();
            tx_read(TX_STATUS, status);
            drop_miso = 1'b0;
            if (!status[STATUS_TIMEOUT]) begin
                $display("ERROR: cpu timeout expected timeout status=0x%08x", status);
                error_count = error_count + 1;
            end
            tx_write(TX_CTRL, CTRL_DROP_PACKET);
            repeat (10) @(posedge clk);
            expect_reg(1'b1, TX_PKT_CNT, 32'd1, "cpu timeout tx_packet_cnt");
            expect_reg(1'b1, TX_ATT_CNT, 32'd1, "cpu timeout tx_attempt_cnt");
            expect_ge(1'b1, TX_TO_CNT, 32'd1, "cpu timeout timeout_cnt");
            expect_reg(1'b1, TX_FAIL_CNT, 32'd1, "cpu timeout fail_cnt");
        end
    endtask

    task set_miso_delay;
        input [3:0] delay_cycles;
        begin
            miso_delay_cycles = delay_cycles;
            miso_delay_pipe = 8'h00;
            repeat (4) @(posedge clk);
        end
    endtask

    task start_and_wait_done;
        reg [31:0] status;
        integer i;
        begin
            tx_write(TX_CTRL, 32'h0000_0001);
            status = 32'h0;
            for (i = 0; i < 200000; i = i + 1) begin
                tx_read(TX_STATUS, status);
                if (status[1]) i = 200000;
            end
            if (!status[1]) begin
                $display("ERROR: timeout waiting for test_done");
                error_count = error_count + 1;
            end
        end
    endtask

    task start_and_wait_done_long;
        input integer max_cycles;
        input [160*8-1:0] name;
        reg [31:0] status;
        integer i;
        begin
            tx_write(TX_CTRL, 32'h0000_0001);
            status = 32'h0;
            for (i = 0; i < max_cycles; i = i + 1) begin
                @(posedge clk);
                if ((i % 1000) == 0) begin
                    tx_read(TX_STATUS, status);
                    if (status[1]) i = max_cycles;
                end
            end
            if (!status[1]) begin
                $display("ERROR: timeout waiting for test_done in %0s status=0x%08x",
                         name, status);
                error_count = error_count + 1;
            end
        end
    endtask

    task run_ack_gap_boundary_case;
        input [15:0] spi_clock_div;
        reg [31:0] status;
        integer i;
        integer builder_done_cycle;
        integer phy_ready_cycle;
        integer ack_gap_start_cycle;
        integer ack_dummy_start_cycle;
        integer seen_builder_done;
        integer seen_phy_ready_after_builder;
        integer seen_ack_gap_start;
        integer seen_ack_dummy_start;
        begin
            $display("TEST: ACK gap physical boundary spi_clock_div=%0d", spi_clock_div);
            clear_all();
            set_miso_delay(4'd0);
            configure_tx_full(16'd16, 16'd1, 8'h00, 1'b0, 4'd0, spi_clock_div, 32'd100000);
            seen_builder_done = 0;
            seen_phy_ready_after_builder = 0;
            seen_ack_gap_start = 0;
            seen_ack_dummy_start = 0;
            builder_done_cycle = -1;
            phy_ready_cycle = -1;
            ack_gap_start_cycle = -1;
            ack_dummy_start_cycle = -1;

            tx_write(TX_CTRL, 32'h0000_0001);
            status = 32'h0;
            for (i = 0; i < 5000000; i = i + 1) begin
                @(posedge clk);
                if (!seen_builder_done && u_tx.builder_done_w) begin
                    seen_builder_done = 1;
                    builder_done_cycle = cycle_count;
                end
                if (seen_builder_done && !seen_phy_ready_after_builder &&
                    !prev_phy_ready && u_tx.phy_tx_ready_w) begin
                    seen_phy_ready_after_builder = 1;
                    phy_ready_cycle = cycle_count;
                end
                if (seen_builder_done && !seen_ack_gap_start &&
                    (u_tx.ack_gap_cnt_q > prev_ack_gap_cnt)) begin
                    seen_ack_gap_start = 1;
                    ack_gap_start_cycle = cycle_count;
                end
                if (!seen_ack_dummy_start && u_tx.ack_dummy_accept_w) begin
                    seen_ack_dummy_start = 1;
                    ack_dummy_start_cycle = cycle_count;
                end
                if ((i % 50) == 0) begin
                    tx_read(TX_STATUS, status);
                    if (status[1]) i = 5000000;
                end
            end
            $display("ACK_BOUNDARY div=%0d builder_done=%0d phy_ready=%0d gap_start=%0d dummy_start=%0d",
                     spi_clock_div, builder_done_cycle, phy_ready_cycle,
                     ack_gap_start_cycle, ack_dummy_start_cycle);
            if (!status[1]) begin
                $display("ERROR: ACK boundary case div=%0d timed out status=0x%08x", spi_clock_div, status);
                error_count = error_count + 1;
            end
            if (!seen_builder_done || !seen_phy_ready_after_builder ||
                !seen_ack_gap_start || !seen_ack_dummy_start) begin
                $display("ERROR: ACK boundary missing event div=%0d seen_builder=%0d seen_phy=%0d seen_gap=%0d seen_dummy=%0d",
                         spi_clock_div, seen_builder_done, seen_phy_ready_after_builder,
                         seen_ack_gap_start, seen_ack_dummy_start);
                error_count = error_count + 1;
            end
            if (seen_ack_gap_start && seen_phy_ready_after_builder &&
                (ack_gap_start_cycle < phy_ready_cycle)) begin
                $display("ERROR: ACK gap started before PHY idle div=%0d gap=%0d phy=%0d",
                         spi_clock_div, ack_gap_start_cycle, phy_ready_cycle);
                error_count = error_count + 1;
            end
            if (seen_ack_gap_start && seen_builder_done && !seen_phy_ready_after_builder) begin
                $display("ERROR: ACK gap started with no post-builder PHY ready div=%0d", spi_clock_div);
                error_count = error_count + 1;
            end
        end
    endtask

    task run_ack_delay_case;
        input [3:0] delay_cycles;
        input [160*8-1:0] name;
        reg [31:0] tx_ack_cnt;
        reg [31:0] tx_timeout_cnt;
        reg [31:0] tx_last_rx;
        reg [31:0] rx_ack_cnt;
        begin
            $display("TEST: ACK delay diagnostic %0s delay=%0d clk", name, delay_cycles);
            clear_all();
            set_miso_delay(delay_cycles);
            configure_tx(16'd16, 16'd1, 8'h00, 1'b0, 4'd0);
            ack_diag_case_id = delay_cycles;
            ack_diag_enable = 1'b1;
            start_and_wait_done();
            ack_diag_enable = 1'b0;
            tx_read(TX_ACK_CNT, tx_ack_cnt);
            tx_read(TX_TO_CNT, tx_timeout_cnt);
            tx_read(TX_LAST_RX, tx_last_rx);
            rx_read(RX_ACK_CNT, rx_ack_cnt);
            $display("ACK_DIAG_RESULT delay=%0d rx_ack=%0d tx_ack=%0d tx_timeout=%0d tx_last_rx=0x%08x",
                     delay_cycles, rx_ack_cnt, tx_ack_cnt, tx_timeout_cnt, tx_last_rx);
            if (rx_ack_cnt !== 32'd1) begin
                $display("ERROR: ACK diagnostic delay=%0d RX did not generate exactly one ACK", delay_cycles);
                error_count = error_count + 1;
            end
            if ((delay_cycles == 4'd0) && (tx_ack_cnt !== 32'd1)) begin
                $display("ERROR: ACK diagnostic baseline delay=0 expected TX to capture ACK");
                error_count = error_count + 1;
            end
            set_miso_delay(4'd0);
        end
    endtask

    task wait_360_script_done;
        reg [31:0] status;
        reg [31:0] current_id;
        integer i;
        integer checkpoint_seen;
        begin
            tx_write(TX_CTRL, 32'h0000_0001);
            status = 32'h0;
            current_id = 32'h0;
            checkpoint_seen = 0;
            for (i = 0; i < 50000000; i = i + 1) begin
                @(posedge clk);
                if ((i % 1000) == 0) begin
                    tx_read(TX_CUR_ID, current_id);
                    tx_read(TX_STATUS, status);
                    if (!checkpoint_seen && ((current_id & 32'h0000ffff) >= 32'd260)) begin
                        checkpoint_seen = 1;
                        $display("SCRIPT_360_CHECKPOINT t=%0t current_packet_id=%0d", $time, current_id[15:0]);
                    end
                    if (status[1]) begin
                        i = 50000000;
                    end
                end
            end
            if (!status[1]) begin
                $display("ERROR: script_360 timeout waiting for test_done current_packet_id=%0d", current_id[15:0]);
                error_count = error_count + 1;
            end
            if (!checkpoint_seen) begin
                $display("ERROR: script_360 checkpoint current_packet_id >= 260 was not observed");
                error_count = error_count + 1;
            end
        end
    endtask

    task run_script_360_retry_case;
        reg [31:0] tx_packet_cnt;
        reg [31:0] tx_attempt_cnt;
        reg [31:0] tx_ack_cnt;
        reg [31:0] tx_nack_cnt;
        reg [31:0] tx_timeout_cnt;
        reg [31:0] tx_retry_cnt;
        reg [31:0] tx_fail_cnt;
        reg [31:0] tx_last_rx;
        reg [31:0] rx_packet_cnt;
        reg [31:0] rx_ack_cnt;
        reg [31:0] rx_nack_cnt;
        begin
            $display("TEST: script-equivalent 360-frame retry timing");
            $display("SCRIPT_360_CONFIG payload_len=15 total_frame_bytes=24 packet_num=360 retry_enable=1 max_retry=3 spi_clock_div=200 timeout_cfg=100000");
            clear_all();
            set_miso_delay(4'd0);
            configure_tx_full(16'd15, 16'd360, 8'h00, 1'b1, 4'd3, 16'd200, 32'd100000);
            if (!dump_360_full) begin
                $display("SCRIPT_360_WAVE dump=off use +DUMP_360_FULL to dump this long case");
                $dumpoff;
            end else begin
                $display("SCRIPT_360_WAVE dump=on");
            end
            wait_360_script_done();
            if (!dump_360_full) begin
                if (dump_all) begin
                    $dumpon;
                end
            end

            tx_read(TX_PKT_CNT, tx_packet_cnt);
            tx_read(TX_ATT_CNT, tx_attempt_cnt);
            tx_read(TX_ACK_CNT, tx_ack_cnt);
            tx_read(TX_NACK_CNT, tx_nack_cnt);
            tx_read(TX_TO_CNT, tx_timeout_cnt);
            tx_read(TX_RETRY_CNT, tx_retry_cnt);
            tx_read(TX_FAIL_CNT, tx_fail_cnt);
            tx_read(TX_LAST_RX, tx_last_rx);
            rx_read(RX_PKT_CNT, rx_packet_cnt);
            rx_read(RX_ACK_CNT, rx_ack_cnt);
            rx_read(RX_NACK_CNT, rx_nack_cnt);

            $display("SCRIPT_360_SUMMARY tx_packets=%0d tx_attempts=%0d tx_ack=%0d tx_nack=%0d tx_timeout=%0d tx_retry=%0d tx_fail=%0d rx_packets=%0d rx_ack=%0d rx_nack=%0d last_rx_status=0x%08x",
                     tx_packet_cnt, tx_attempt_cnt, tx_ack_cnt, tx_nack_cnt,
                     tx_timeout_cnt, tx_retry_cnt, tx_fail_cnt,
                     rx_packet_cnt, rx_ack_cnt, rx_nack_cnt, tx_last_rx);
            expect_reg(1'b1, TX_PKT_CNT, 32'd360, "script_360 tx_packet_cnt");
            expect_reg(1'b1, TX_ATT_CNT, 32'd360, "script_360 tx_attempt_cnt");
            expect_reg(1'b1, TX_ACK_CNT, 32'd360, "script_360 tx_ack_cnt");
            expect_reg(1'b1, TX_NACK_CNT, 32'd0, "script_360 tx_nack_cnt");
            expect_reg(1'b1, TX_TO_CNT, 32'd0, "script_360 tx_timeout_cnt");
            expect_reg(1'b1, TX_RETRY_CNT, 32'd0, "script_360 tx_retry_cnt");
            expect_reg(1'b1, TX_FAIL_CNT, 32'd0, "script_360 tx_fail_cnt");
            expect_reg(1'b1, TX_LAST_RX, 32'h0000_0179, "script_360 tx_last_rx");
            expect_reg(1'b0, RX_PKT_CNT, 32'd360, "script_360 rx_packet_cnt");
            expect_reg(1'b0, RX_ACK_CNT, 32'd360, "script_360 rx_ack_cnt");
            expect_reg(1'b0, RX_NACK_CNT, 32'd0, "script_360 rx_nack_cnt");
        end
    endtask

    task run_explicit_360_run;
        input integer run_index;
        reg [31:0] lifetime;
        reg [31:0] lifetime_before;
        reg [31:0] run_state;
        begin
            $display("TEST: explicit RUN_START 360-packet run index=%0d", run_index);
            rx_read(RX_LIFETIME_CNT, lifetime_before);
            rx_run_start();
            configure_tx_full(16'd15, 16'd360, 8'h00, 1'b1, 4'd3, 16'd200, 32'd100000);
            start_and_wait_done_long(50000000, "explicit RUN_START 360-packet run");
            expect_reg(1'b0, RX_PER_RUN_CNT, 32'd360, "explicit run per_run_count");
            rx_read(RX_RUN_STATE, run_state);
            if (run_state !== 32'h0002_0168) begin
                $display("ERROR: explicit run expected run_done expected_id=360, got 0x%08x", run_state);
                error_count = error_count + 1;
            end
            rx_read(RX_LIFETIME_CNT, lifetime);
            if (lifetime !== (lifetime_before + 32'd360)) begin
                $display("ERROR: lifetime count after run %0d expected %0d got %0d",
                         run_index, lifetime_before + 32'd360, lifetime);
                error_count = error_count + 1;
            end
        end
    endtask

    task run_continuous_explicit_runs;
        integer run_idx;
        begin
            $display("TEST: continuous explicit run lifecycle count=%0d", continuous_run_count);
            clear_all();
            for (run_idx = 0; run_idx < continuous_run_count; run_idx = run_idx + 1) begin
                run_explicit_360_run(run_idx);
            end
        end
    endtask

    task run_ack_loss_duplicate_count_case;
        reg [31:0] per_run_count;
        begin
            $display("TEST: ACK loss retry must not double-count accepted packet");
            clear_all();
            rx_run_start();
            configure_tx(16'd16, 16'd1, 8'h00, 1'b1, 4'd1);
            drop_miso = 1'b1;
            start_and_wait_done();
            drop_miso = 1'b0;
            rx_read(RX_PER_RUN_CNT, per_run_count);
            if (per_run_count !== 32'd1) begin
                $display("ERROR: ACK-loss duplicate retry expected per_run_count=1 got %0d", per_run_count);
                error_count = error_count + 1;
            end
            expect_ge(1'b1, TX_RETRY_CNT, 32'd1, "ack loss retry cnt");
            rx_run_abort();
        end
    endtask

    task run_tx_only_reset_illegal_partial_case;
        reg [31:0] run_state;
        begin
            $display("TEST: TX-only reset after partial run must not silently resync");
            clear_all();
            rx_run_start();
            configure_tx_full(16'd15, 16'd292, 8'h00, 1'b0, 4'd0, 16'd2, 32'd100000);
            start_and_wait_done();
            expect_reg(1'b0, RX_PER_RUN_CNT, 32'd292, "partial run count before illegal reset");
            rx_read(RX_RUN_STATE, run_state);
            if (run_state[15:0] !== 16'd292 || run_state[RX_RUN_STATE_DONE] !== 1'b0) begin
                $display("ERROR: partial run expected expected_id=292 not done, run_state=0x%08x", run_state);
                error_count = error_count + 1;
            end

            tx_write(TX_CTRL, 32'h0000_0004);
            repeat (20) @(posedge clk);
            configure_tx_full(16'd15, 16'd1, 8'h00, 1'b0, 4'd0, 16'd2, 32'd100000);
            start_and_wait_done();
            rx_read(RX_RUN_STATE, run_state);
            if (run_state[RX_RUN_STATE_ERROR] !== 1'b1) begin
                $display("ERROR: TX-only reset illegal restart did not set RX run_error, run_state=0x%08x",
                         run_state);
                error_count = error_count + 1;
            end
            expect_ge(1'b1, TX_NACK_CNT, 32'd1, "tx-only reset illegal nack");

            rx_run_abort();
            run_explicit_360_run(0);
        end
    endtask

    task expect_reg;
        input is_tx;
        input [7:0] addr;
        input [31:0] exp;
        input [160*8-1:0] name;
        reg [31:0] got;
        begin
            if (is_tx) tx_read(addr, got); else rx_read(addr, got);
            if (got !== exp) begin
                $display("ERROR: %0s expected %0d (0x%08x), got %0d (0x%08x)", name, exp, exp, got, got);
                error_count = error_count + 1;
            end
        end
    endtask

    task expect_ge;
        input is_tx;
        input [7:0] addr;
        input [31:0] exp_min;
        input [160*8-1:0] name;
        reg [31:0] got;
        begin
            if (is_tx) tx_read(addr, got); else rx_read(addr, got);
            if (got < exp_min) begin
                $display("ERROR: %0s expected >= %0d, got %0d", name, exp_min, got);
                error_count = error_count + 1;
            end
        end
    endtask

    task run_clean_case;
        input [15:0] payload_len;
        input [7:0] pattern_type;
        input [160*8-1:0] name;
        begin
            $display("TEST: %0s", name);
            clear_all();
            configure_tx(payload_len, 16'd100, pattern_type, 1'b0, 4'd0);
            start_and_wait_done();
            expect_reg(1'b1, TX_PKT_CNT, 32'd100, "tx_packet_cnt");
            expect_reg(1'b1, TX_ATT_CNT, 32'd100, "tx_attempt_cnt");
            expect_reg(1'b1, TX_ACK_CNT, 32'd100, "tx_ack_cnt");
            expect_reg(1'b0, RX_PKT_CNT, 32'd100, "rx_packet_cnt");
            expect_reg(1'b0, RX_CRC_ERR, 32'd0, "rx_crc_error_cnt");
            expect_reg(1'b0, RX_HDR_ERR, 32'd0, "rx_header_error_cnt");
            expect_reg(1'b0, RX_SEQ_ERR, 32'd0, "rx_seq_error_cnt");
            expect_reg(1'b0, RX_PAY_ERR, 32'd0, "rx_payload_error_cnt");
            expect_reg(1'b0, RX_NACK_CNT, 32'd0, "rx_nack_cnt");
        end
    endtask

    task print_summary;
        reg [31:0] v;
        begin
            tx_read(TX_PKT_CNT, v); $display("TX_PACKET_CNT      %0d", v);
            tx_read(TX_ATT_CNT, v); $display("TX_ATTEMPT_CNT     %0d", v);
            tx_read(TX_ACK_CNT, v); $display("TX_ACK_CNT         %0d", v);
            tx_read(TX_NACK_CNT, v); $display("TX_NACK_CNT        %0d", v);
            tx_read(TX_TO_CNT, v); $display("TX_TIMEOUT_CNT     %0d", v);
            tx_read(TX_RETRY_CNT, v); $display("TX_RETRY_CNT       %0d", v);
            tx_read(TX_FAIL_CNT, v); $display("TX_MAX_RETRY_FAIL  %0d", v);
            rx_read(RX_PKT_CNT, v); $display("RX_PACKET_CNT      %0d", v);
            rx_read(RX_ACK_CNT, v); $display("RX_ACK_CNT         %0d", v);
            rx_read(RX_NACK_CNT, v); $display("RX_NACK_CNT        %0d", v);
        end
    endtask

    initial begin
`ifdef FSDB_KNOB
        if ("on" == `FSDB_KNOB) begin
            $fsdbDumpfile("simul_data/wave_form.fsdb");
            $fsdbDumpvars(0, tb_spi_link_two_fpga);
        end
`else
        if ($test$plusargs("DUMP_VCD")) begin
            $dumpfile("tb_spi_link_two_fpga.vcd");
            $dumpvars(0, tb_spi_link_two_fpga);
        end
`endif
        dump_all = $test$plusargs("DUMP_ALL");
        if (!dump_all) begin
            $dumpoff;
        end
        clk = 1'b0;
        rst_n = 1'b0;
        tx_wr_en = 1'b0; tx_rd_en = 1'b0; rx_wr_en = 1'b0; rx_rd_en = 1'b0;
        tx_addr = 8'h00; rx_addr = 8'h00; tx_wr_data = 32'h0; rx_wr_data = 32'h0;
        force_mosi_flip = 1'b0; inject_flip_enable = 1'b0; drop_miso = 1'b0;
        miso_delay_pipe = 8'h00; miso_delay_cycles = 4'd0; ack_diag_enable = 1'b0;
        dump_360_full = $test$plusargs("DUMP_360_FULL");
        continuous_run_count = $test$plusargs("LONG_RUNS") ? 1000 : 3;
        ack_diag_shift = 8'h00; ack_diag_bit_count = 0; ack_diag_case_id = 0;
        spi_edge_count = 0;
        error_count = 0;

        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (20) @(posedge clk);

        run_ack_gap_boundary_case(16'd2);
        run_ack_gap_boundary_case(16'd3);
        run_ack_gap_boundary_case(16'd10);
        run_ack_gap_boundary_case(16'd200);

        if ($test$plusargs("ACK_DELAY_DIAG")) begin
            run_ack_delay_case(4'd0, "no delay");
            run_ack_delay_case(4'd1, "one clk");
            run_ack_delay_case(4'd2, "two clk");
            run_ack_delay_case(4'd4, "four clk");
            run_ack_delay_case(4'd8, "eight clk");
        end

        run_clean_case(16'd16, 8'h00, "increment no retry");
        run_clean_case(16'd32, 8'h01, "fixed 0x55");
        run_clean_case(16'd32, 8'h02, "fixed 0xAA");
        run_ack_loss_duplicate_count_case();
        run_tx_only_reset_illegal_partial_case();
        run_continuous_explicit_runs();
        run_cpu_managed_clean_case();
        run_cpu_managed_retry_case();
        run_cpu_managed_timeout_drop_case();

        $display("TEST: injected payload/CRC error no retry");
        clear_all();
        configure_tx(16'd32, 16'd10, 8'h00, 1'b0, 4'd0);
        inject_flip_enable = 1'b1;
        start_and_wait_done();
        expect_reg(1'b1, TX_PKT_CNT, 32'd10, "tx_packet_cnt inject");
        expect_ge(1'b1, TX_NACK_CNT, 32'd1, "tx_nack_cnt inject");
        expect_ge(1'b0, RX_NACK_CNT, 32'd1, "rx_nack_cnt inject");

        $display("TEST: single NACK status no retry");
        clear_all();
        configure_tx(16'd32, 16'd1, 8'h00, 1'b0, 4'd0);
        inject_flip_enable = 1'b1;
        start_and_wait_done();
        expect_reg(1'b1, TX_PKT_CNT, 32'd1, "tx_packet_cnt single nack");
        expect_reg(1'b1, TX_NACK_CNT, 32'd1, "tx_nack_cnt single nack");
        expect_reg(1'b1, TX_LAST_FAIL, 32'd0, "tx_last_fail single nack");
        expect_reg(1'b1, TX_LAST_RX, 32'h0000_011f, "tx_last_rx single nack");

        $display("TEST: retry after first NACK");
        clear_all();
        configure_tx(16'd32, 16'd10, 8'h00, 1'b1, 4'd3);
        inject_flip_enable = 1'b1;
        start_and_wait_done();
        expect_reg(1'b1, TX_PKT_CNT, 32'd10, "tx_packet_cnt retry");
        expect_ge(1'b1, TX_ATT_CNT, 32'd11, "tx_attempt_cnt retry");
        expect_ge(1'b1, TX_RETRY_CNT, 32'd1, "tx_retry_cnt");
        expect_reg(1'b1, TX_FAIL_CNT, 32'd0, "tx_fail_cnt retry");

        $display("TEST: timeout no retry");
        clear_all();
        configure_tx(16'd16, 16'd3, 8'h01, 1'b0, 4'd0);
        drop_miso = 1'b1;
        start_and_wait_done();
        drop_miso = 1'b0;
        expect_reg(1'b1, TX_PKT_CNT, 32'd3, "tx_packet_cnt timeout");
        expect_ge(1'b1, TX_TO_CNT, 32'd1, "tx_timeout_cnt no retry");
        expect_reg(1'b1, TX_LAST_FAIL, 32'd2, "tx_last_fail timeout");
        expect_reg(1'b1, TX_LAST_RX, 32'h0000_0500, "tx_last_rx timeout");

        $display("TEST: timeout retry max fail");
        clear_all();
        configure_tx(16'd16, 16'd1, 8'h02, 1'b1, 4'd2);
        drop_miso = 1'b1;
        start_and_wait_done();
        drop_miso = 1'b0;
        expect_ge(1'b1, TX_TO_CNT, 32'd3, "tx_timeout_cnt retry");
        expect_reg(1'b1, TX_FAIL_CNT, 32'd1, "tx_fail_cnt timeout retry");
        expect_reg(1'b1, TX_LAST_FAIL, 32'd0, "tx_last_fail timeout retry");
        expect_reg(1'b1, TX_LAST_RX, 32'h0000_0500, "tx_last_rx timeout retry");

        run_script_360_retry_case();

        print_summary();
        if (error_count == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL error_count=%0d", error_count);
        end
        #100;
        $finish;
    end

endmodule
