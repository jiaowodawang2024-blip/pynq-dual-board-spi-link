//------------------------------------------------------------------------------
// tb_spi_link_arq_cpu_managed.v
//
// Focused Stop-and-Wait ARQ testbench. TX and RX use independent same-frequency
// core clocks so CPU-managed poll/commit timing sees realistic clock phase.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_spi_link_arq_cpu_managed;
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
    localparam TX_RETRY_CNT  = 8'h34;
    localparam TX_FAIL_CNT   = 8'h38;
    localparam TX_BUF_LEVEL  = 8'h54;
    localparam TX_BUF_SPACE  = 8'h58;
    localparam TX_LAST_RESP  = 8'h5C;

    localparam RX_CTRL       = 8'h00;
    localparam RX_CFG2       = 8'h0C;
    localparam RX_STATUS     = 8'h04;
    localparam RX_FIFO_LEVEL = 8'h60;
    localparam RX_FIFO_SPACE = 8'h64;
    localparam RX_COMMIT_CNT = 8'h68;
    localparam RX_BUSY_DROP_CNT = 8'h6C;

    localparam TX_CTRL_CLEAR_STATS = 32'h0000_0002;
    localparam TX_CTRL_BUILD       = 32'h0000_0008;
    localparam TX_CTRL_SEND        = 32'h0000_0010;
    localparam TX_CTRL_ACCEPT      = 32'h0000_0020;
    localparam TX_CTRL_RETRY       = 32'h0000_0040;
    localparam TX_CTRL_DROP        = 32'h0000_0080;
    localparam TX_CTRL_POLL        = 32'h0000_0100;

    localparam RX_CTRL_CLEAR       = 32'h0000_0001;
    localparam RX_CTRL_ACK_COMMIT  = 32'h0000_0010;
    localparam RX_CTRL_NACK_DROP   = 32'h0000_0040;
    localparam RX_CTRL_BUSY_HOLD   = 32'h0000_0080;
    localparam RX_CTRL_CLEAR_RESP  = 32'h0000_0100;

    localparam TX_STATUS_PACKET_READY = 4;
    localparam TX_STATUS_PACKET_SENT  = 5;
    localparam TX_STATUS_RESULT_READY = 6;
    localparam TX_STATUS_ACK          = 7;
    localparam TX_STATUS_NACK         = 8;
    localparam TX_STATUS_BUSY_RESP    = 10;
    localparam TX_STATUS_INVALID      = 11;

    localparam RX_STATUS_RESPONSE_VALID = 11;
    localparam RX_STATUS_PENDING        = 9;
    localparam RX_STATUS_ACK            = 1;
    localparam RX_STATUS_NACK           = 2;

    localparam ARQ_PACKET_BYTES = 90;
    localparam STRESS_ROUNDS    = 2;
    localparam STRESS_PACKETS   = 8;
    localparam RESP_ACK         = 8'h79;
    localparam RESP_NACK        = 8'h1F;
    localparam RESP_BUSY        = 8'h3C;
    localparam POLL_CMD         = 8'hA7;
    localparam CPU_POLL_TURNAROUND_CYCLES = 64;

    reg tx_clk;
    reg rx_clk;
    reg rst_n;
    reg tx_wr_en, tx_rd_en, rx_wr_en, rx_rd_en;
    reg [7:0] tx_addr, rx_addr;
    reg [31:0] tx_wr_data, rx_wr_data;
    wire [31:0] tx_rd_data, rx_rd_data;
    wire [31:0] tx_debug_status;
    wire spi_cs_n, spi_sclk, spi_mosi_raw, spi_miso_raw;
    wire spi_mosi_to_rx, spi_miso_to_tx;
    wire tx_payload_ready, tx_payload_active;
    reg [7:0] tx_payload_data;
    wire rx_dbg_rx_valid, rx_dbg_packet_done, rx_dbg_ack_valid;
    wire [7:0] rx_dbg_rx_data, rx_dbg_ack_data;
    wire [7:0] rx_payload_data;
    wire rx_payload_valid, rx_payload_last;
    reg rx_payload_ready;
    reg drop_miso;
    reg [3:0] miso_pipe;
    integer miso_delay_cycles;
    integer error_count;
    integer payload_seed;
    integer tx_payload_count;
    integer rx_payload_count;
    integer expected_payload_offset;
    integer trace_payload;
    integer core_200m;
    integer rx_phase_ps;
    integer spi_div_arg;
    integer pkt_idx;
    integer round_idx;
    real core_period_ns;
    real core_half_ns;
    realtime poll_cmd_seen_time;
    reg poll_cmd_seen;
    reg [7:0] expected_payload_mem [0:16383];

`ifdef FSDB_KNOB
    initial begin
        if ("on" == `FSDB_KNOB) begin
            if (`FSDB_TIME_BGN > 0) begin
                #(`FSDB_TIME_BGN);
            end
            $fsdbDumpfile("simul_data/wave_form.fsdb");
            $fsdbDumpvars(0, tb_spi_link_arq_cpu_managed);
        end
    end
`endif

    assign spi_mosi_to_rx = spi_mosi_raw;
    assign spi_miso_to_tx = drop_miso ? 1'b0 :
                             (miso_delay_cycles == 0) ? spi_miso_raw :
                             (miso_delay_cycles == 1) ? miso_pipe[0] :
                             (miso_delay_cycles == 2) ? miso_pipe[1] :
                             (miso_delay_cycles == 3) ? miso_pipe[2] : miso_pipe[3];

    spi_link_tx_top u_tx (
        .clk(tx_clk), .rst_n(rst_n),
        .reg_wr_en(tx_wr_en), .reg_wr_addr(tx_addr), .reg_wr_data(tx_wr_data),
        .reg_rd_en(tx_rd_en), .reg_rd_addr(tx_addr), .reg_rd_data(tx_rd_data),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi_raw),
        .spi_miso(spi_miso_to_tx),
        .tx_payload_data(tx_payload_data), .tx_payload_valid(1'b1),
        .tx_payload_ready(tx_payload_ready), .tx_payload_active(tx_payload_active),
        .debug_status(tx_debug_status)
    );

    spi_link_rx_top u_rx (
        .clk(rx_clk), .rst_n(rst_n),
        .reg_wr_en(rx_wr_en), .reg_wr_addr(rx_addr), .reg_wr_data(rx_wr_data),
        .reg_rd_en(rx_rd_en), .reg_rd_addr(rx_addr), .reg_rd_data(rx_rd_data),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi_to_rx),
        .spi_miso(spi_miso_raw),
        .dbg_rx_valid(rx_dbg_rx_valid), .dbg_rx_data(rx_dbg_rx_data),
        .dbg_packet_done(rx_dbg_packet_done), .dbg_ack_valid(rx_dbg_ack_valid),
        .dbg_ack_data(rx_dbg_ack_data),
        .rx_payload_data(rx_payload_data), .rx_payload_valid(rx_payload_valid),
        .rx_payload_ready(rx_payload_ready), .rx_payload_last(rx_payload_last)
    );

    initial begin
        core_200m = $test$plusargs("CORE_200M");
        rx_phase_ps = 0;
        spi_div_arg = 1;
        miso_delay_cycles = 0;
        if (!$value$plusargs("RX_PHASE_PS=%d", rx_phase_ps)) rx_phase_ps = 0;
        if (!$value$plusargs("SPI_DIV=%d", spi_div_arg)) spi_div_arg = 1;
        if (!$value$plusargs("MISO_DELAY=%d", miso_delay_cycles)) miso_delay_cycles = 0;
        if (miso_delay_cycles < 0) miso_delay_cycles = 0;
        if (miso_delay_cycles > 3) miso_delay_cycles = 3;
        core_period_ns = core_200m ? 5.0 : 10.0;
        core_half_ns = core_period_ns / 2.0;
        $display("CONFIG: core=%0s period_ns=%0.3f rx_phase_ps=%0d spi_div=%0d miso_delay=%0d",
                 core_200m ? "200M" : "100M", core_period_ns, rx_phase_ps,
                 spi_div_arg, miso_delay_cycles);
        $fflush();
        tx_clk = 1'b0;
        rx_clk = 1'b0;
        if (core_200m) begin
            fork
                forever #2.5 tx_clk = ~tx_clk;
                begin
                    #(rx_phase_ps * 0.001);
                    forever #2.5 rx_clk = ~rx_clk;
                end
            join
        end else begin
            fork
                forever #5.0 tx_clk = ~tx_clk;
                begin
                    #(rx_phase_ps * 0.001);
                    forever #5.0 rx_clk = ~rx_clk;
                end
            join
        end
    end

    always @(posedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            miso_pipe <= 4'h0;
        end else begin
            miso_pipe <= {miso_pipe[2:0], spi_miso_raw};
        end
    end

    always @(negedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_payload_data <= 8'hFF;
            payload_seed    <= 0;
        end else if (tx_payload_ready) begin
            tx_payload_data <= tx_payload_data + 8'h01;
            payload_seed    <= payload_seed + 1;
        end
    end

    always @(posedge tx_clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_payload_count <= 0;
        end else if (tx_payload_ready) begin
            expected_payload_mem[tx_payload_count] <= tx_payload_data;
            tx_payload_count <= tx_payload_count + 1;
        end
    end

    always @(posedge rx_clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_payload_count <= 0;
        end else if (rx_payload_valid && rx_payload_ready) begin
            #1;
            if (rx_payload_valid) begin
                if (rx_payload_data !== expected_payload_mem[rx_payload_count + expected_payload_offset]) begin
                    $display("ERROR: rx payload byte[%0d] expected 0x%02x got 0x%02x",
                             rx_payload_count,
                             expected_payload_mem[rx_payload_count + expected_payload_offset],
                             rx_payload_data);
                    error_count = error_count + 1;
                end
                rx_payload_count <= rx_payload_count + 1;
            end
        end
    end

    always @(posedge rx_clk) begin
        if (rst_n && rx_payload_valid) begin
            $display("ERROR: candidate-only RX asserted downstream payload valid");
            error_count = error_count + 1;
        end
        if (rst_n && rx_dbg_rx_valid && (rx_dbg_rx_data == POLL_CMD)) begin
            poll_cmd_seen_time = $realtime;
            poll_cmd_seen = 1'b1;
        end
    end

    always @(posedge spi_sclk) begin
        if (rst_n && !spi_cs_n && poll_cmd_seen && (u_tx.poll_tx_idx_q == 2'd2) &&
            (u_tx.ack_gap_cnt_q >= CPU_POLL_TURNAROUND_CYCLES)) begin
            if (($realtime - poll_cmd_seen_time) < (CPU_POLL_TURNAROUND_CYCLES * core_period_ns)) begin
                $display("ERROR: poll dummy SCLK rose too early after POLL_CMD gap_ns=%0.3f",
                         $realtime - poll_cmd_seen_time);
                error_count = error_count + 1;
            end
            poll_cmd_seen = 1'b0;
        end
    end

    always @(posedge rx_clk) begin
        if (rst_n && $test$plusargs("TRACE_POLL") && u_rx.poll_response_load_w) begin
            $display("TRACE_POLL_LOAD t=%0t code=0x%02x resp_valid=%0b tx_shift=0x%02x miso=%0b",
                     $time, u_rx.poll_response_code_w, u_rx.response_valid_q,
                     u_rx.u_slave_phy.tx_shift_q, spi_miso_raw);
            $fflush();
        end
    end

    always @(posedge tx_clk) begin
        if (rst_n && $test$plusargs("TRACE_POLL") && u_tx.cpu_poll_accept_w) begin
            $display("TRACE_POLL_TX t=%0t idx=%0d data=0x%02x gap=%0d rx_idx=%0d",
                     $time, u_tx.poll_tx_idx_q, u_tx.cpu_poll_data_w,
                     u_tx.ack_gap_cnt_q, u_tx.poll_rx_idx_q);
            $fflush();
        end
        if (rst_n && $test$plusargs("TRACE_POLL") && u_tx.phy_rx_valid_w) begin
            $display("TRACE_POLL_RX t=%0t rx_idx=%0d data=0x%02x miso=%0b",
                     $time, u_tx.poll_rx_idx_q, u_tx.phy_rx_data_w, spi_miso_to_tx);
            $fflush();
        end
    end

    task tx_write;
        input [7:0] addr;
        input [31:0] data;
        begin
            @(posedge tx_clk);
            tx_addr = addr;
            tx_wr_data = data;
            tx_wr_en = 1'b1;
            @(posedge tx_clk);
            tx_wr_en = 1'b0;
        end
    endtask

    task tx_read;
        input [7:0] addr;
        output [31:0] data;
        begin
            @(posedge tx_clk);
            tx_addr = addr;
            tx_rd_en = 1'b1;
            @(posedge tx_clk);
            tx_rd_en = 1'b0;
            @(posedge tx_clk);
            data = tx_rd_data;
        end
    endtask

    task rx_write;
        input [7:0] addr;
        input [31:0] data;
        begin
            @(posedge rx_clk);
            rx_addr = addr;
            rx_wr_data = data;
            rx_wr_en = 1'b1;
            @(posedge rx_clk);
            rx_wr_en = 1'b0;
        end
    endtask

    task rx_read;
        input [7:0] addr;
        output [31:0] data;
        begin
            @(posedge rx_clk);
            rx_addr = addr;
            rx_rd_en = 1'b1;
            @(posedge rx_clk);
            rx_rd_en = 1'b0;
            @(posedge rx_clk);
            data = rx_rd_data;
        end
    endtask

    task wait_tx_bit;
        input integer bit_index;
        input [160*8-1:0] name;
        reg [31:0] status;
        integer i;
        begin
            status = 32'h0;
            for (i = 0; i < 300000; i = i + 1) begin
                tx_read(TX_STATUS, status);
                if (status[bit_index]) i = 300000;
            end
            if (!status[bit_index]) begin
                $display("ERROR: timeout waiting TX %0s status=0x%08x", name, status);
                error_count = error_count + 1;
            end
        end
    endtask

    task wait_rx_bit;
        input integer bit_index;
        input [160*8-1:0] name;
        reg [31:0] status;
        integer i;
        begin
            status = 32'h0;
            for (i = 0; i < 300000; i = i + 1) begin
                rx_read(RX_STATUS, status);
                if (status[bit_index]) i = 300000;
            end
            if (!status[bit_index]) begin
                $display("ERROR: timeout waiting RX %0s status=0x%08x", name, status);
                error_count = error_count + 1;
            end
        end
    endtask

    task expect_tx_counter;
        input [7:0] addr;
        input [31:0] exp;
        input [160*8-1:0] name;
        reg [31:0] got;
        begin
            tx_read(addr, got);
            if (got !== exp) begin
                $display("ERROR: %0s expected %0d got %0d", name, exp, got);
                error_count = error_count + 1;
            end
        end
    endtask

    task expect_rx_counter;
        input [7:0] addr;
        input [31:0] exp;
        input [160*8-1:0] name;
        reg [31:0] got;
        begin
            rx_read(addr, got);
            if (got !== exp) begin
                $display("ERROR: %0s expected 0x%08x got 0x%08x", name, exp, got);
                error_count = error_count + 1;
            end
        end
    endtask

    task tx_build_and_send;
        begin
            tx_write(TX_CTRL, TX_CTRL_BUILD);
            wait_tx_bit(TX_STATUS_PACKET_READY, "packet ready");
            tx_write(TX_CTRL, TX_CTRL_SEND);
            wait_tx_bit(TX_STATUS_PACKET_SENT, "packet sent");
        end
    endtask

    task rx_wait_pending_then;
        input [31:0] ctrl_value;
        input integer delay_cycles;
        begin
            wait_rx_bit(RX_STATUS_PENDING, "packet pending");
            rx_write(RX_CTRL, RX_CTRL_CLEAR_RESP);
            repeat (delay_cycles) @(posedge rx_clk);
            rx_write(RX_CTRL, ctrl_value);
            if (ctrl_value == RX_CTRL_ACK_COMMIT) begin
                wait_rx_bit(RX_STATUS_RESPONSE_VALID, "response valid");
                wait_rx_bit(RX_STATUS_ACK, "ACK response code");
            end else if (ctrl_value == RX_CTRL_NACK_DROP) begin
                wait_rx_bit(RX_STATUS_RESPONSE_VALID, "NACK response valid");
                wait_rx_bit(RX_STATUS_NACK, "NACK response code");
            end
        end
    endtask

    task tx_poll_once;
        output [31:0] status;
        output [7:0] response;
        reg [31:0] resp_reg;
        begin
            tx_write(TX_CTRL, TX_CTRL_POLL);
            wait_tx_bit(TX_STATUS_RESULT_READY, "poll result");
            tx_read(TX_STATUS, status);
            tx_read(TX_LAST_RESP, resp_reg);
            response = resp_reg[7:0];
        end
    endtask

    task tx_poll_until_ack;
        input [160*8-1:0] name;
        input integer require_busy;
        reg [31:0] status;
        reg [7:0] response;
        integer i;
        integer saw_busy;
        begin
            saw_busy = 0;
            status = 32'h0;
            for (i = 0; i < 16; i = i + 1) begin
                tx_poll_once(status, response);
                if (status[TX_STATUS_ACK] && (response == RESP_ACK)) begin
                    i = 16;
                end else if (status[TX_STATUS_BUSY_RESP] && (response == RESP_BUSY)) begin
                    saw_busy = 1;
                    repeat (8) @(posedge tx_clk);
                end else begin
                    $display("ERROR: %0s unexpected poll status=0x%08x response=0x%02x",
                             name, status, response);
                    error_count = error_count + 1;
                    i = 16;
                end
            end
            if (!status[TX_STATUS_ACK]) begin
                $display("ERROR: %0s did not receive ACK status=0x%08x", name, status);
                error_count = error_count + 1;
            end
            if (require_busy && !saw_busy) begin
                $display("ERROR: %0s expected at least one BUSY poll before ACK", name);
                $fflush();
                error_count = error_count + 1;
            end
        end
    endtask

    task tx_poll_expect_bit;
        input integer bit_index;
        input [7:0] exp_response;
        input [160*8-1:0] name;
        reg [31:0] status;
        reg [7:0] response;
        integer i;
        integer matched;
        begin
            matched = 0;
            status = 32'h0;
            response = 8'h00;
            for (i = 0; i < 16; i = i + 1) begin
                tx_poll_once(status, response);
                if (status[bit_index] && (response === exp_response)) begin
                    matched = 1;
                    i = 16;
                end else if (status[TX_STATUS_BUSY_RESP] && (response == RESP_BUSY)) begin
                    repeat (8) @(posedge tx_clk);
                end else begin
                    i = 16;
                end
            end
            if (!matched) begin
                $display("ERROR: poll expected %0s status=0x%08x response=0x%02x",
                         name, status, response);
                error_count = error_count + 1;
            end
        end
    endtask

    task expect_no_rx_payload;
        input [160*8-1:0] name;
        begin
            repeat (20) @(posedge rx_clk);
            if (rx_payload_count != 0) begin
                $display("ERROR: %0s expected no downstream payload got %0d",
                         name, rx_payload_count);
                error_count = error_count + 1;
            end
            expect_rx_counter(RX_FIFO_LEVEL, 32'd0, "candidate-only rx fifo level");
            expect_rx_counter(RX_FIFO_SPACE, 32'd4096, "candidate-only rx fifo space");
        end
    endtask

    task run_ack_case;
        input [160*8-1:0] name;
        input integer rx_delay_cycles;
        input integer require_busy;
        begin
            $display("TEST: %0s", name);
            $fflush();
            fork
                begin
                    tx_build_and_send();
                    tx_poll_until_ack(name, require_busy);
                    tx_write(TX_CTRL, TX_CTRL_ACCEPT);
                end
                begin
                    rx_wait_pending_then(RX_CTRL_ACK_COMMIT, rx_delay_cycles);
                end
            join
        end
    endtask

    initial begin
        tx_wr_en = 1'b0; tx_rd_en = 1'b0; rx_wr_en = 1'b0; rx_rd_en = 1'b0;
        tx_addr = 8'h00; rx_addr = 8'h00; tx_wr_data = 32'h0; rx_wr_data = 32'h0;
        rx_payload_ready = 1'b0; drop_miso = 1'b0; error_count = 0; rst_n = 1'b0;
        expected_payload_offset = 0; poll_cmd_seen = 1'b0; poll_cmd_seen_time = 0.0;
        trace_payload = $test$plusargs("TRACE_ARQ_PAYLOAD");

        repeat (20) @(posedge tx_clk);
        rst_n = 1'b1;
        repeat (20) @(posedge tx_clk);
        $display("BOOT: reset released");
        $fflush();

        tx_write(TX_CFG0, ARQ_PACKET_BYTES);
        tx_write(TX_CFG1, 32'd16);
        tx_write(TX_CFG2, 32'h0000_0200);
        tx_write(TX_SPI_CFG, spi_div_arg);
        tx_write(TX_TIMEOUT, 32'd5000);
        rx_write(RX_CFG2, 32'h0000_0200);
        tx_write(TX_CTRL, TX_CTRL_CLEAR_STATS);
        rx_write(RX_CTRL, RX_CTRL_CLEAR);
        $display("BOOT: CPU config written");
        $fflush();

        rx_payload_ready = 1'b0;
        run_ack_case("immediate ACK_COMMIT first poll returns ACK", 0, 0);
        run_ack_case("delayed ACK_COMMIT returns BUSY then ACK", 180, 1);

        $display("TEST: NACK_DROP then software retry");
        $fflush();
        fork
            begin
                tx_build_and_send();
                repeat (200) @(posedge tx_clk);
                tx_poll_expect_bit(TX_STATUS_NACK, RESP_NACK, "NACK");
                tx_write(TX_CTRL, TX_CTRL_RETRY);
                wait_tx_bit(TX_STATUS_PACKET_SENT, "retry packet sent");
                tx_poll_until_ack("retry ACK", 0);
                tx_write(TX_CTRL, TX_CTRL_ACCEPT);
            end
            begin
                rx_wait_pending_then(RX_CTRL_NACK_DROP, 0);
                rx_wait_pending_then(RX_CTRL_ACK_COMMIT, 0);
            end
        join
        expect_no_rx_payload("retry candidate-only ACK_COMMIT");

        $display("TEST: invalid response then drop");
        $fflush();
        fork
            begin
                tx_build_and_send();
                drop_miso = 1'b1;
                tx_poll_expect_bit(TX_STATUS_INVALID, 8'h00, "invalid response");
                drop_miso = 1'b0;
                tx_write(TX_CTRL, TX_CTRL_DROP);
            end
            begin
                rx_wait_pending_then(RX_CTRL_BUSY_HOLD, 0);
                wait_rx_bit(RX_STATUS_PENDING, "invalid path pending before drop");
                rx_write(RX_CTRL, RX_CTRL_NACK_DROP);
            end
        join
        expected_payload_offset = expected_payload_offset + ARQ_PACKET_BYTES;
        expect_no_rx_payload("invalid response/drop path");

        $display("TEST: 2 rounds x 8 frames x 90B stress");
        $fflush();
        for (round_idx = 0; round_idx < STRESS_ROUNDS; round_idx = round_idx + 1) begin
            for (pkt_idx = 0; pkt_idx < STRESS_PACKETS; pkt_idx = pkt_idx + 1) begin
                run_ack_case("stress ACK_COMMIT", 0, 0);
            end
        end
        expect_no_rx_payload("stress candidate-only packets");

        expect_tx_counter(TX_PKT_CNT, 32'd20, "tx packets decided");
        expect_tx_counter(TX_ATT_CNT, 32'd21, "tx attempts");
        expect_tx_counter(TX_ACK_CNT, 32'd19, "tx ack");
        expect_tx_counter(TX_NACK_CNT, 32'd1, "tx nack");
        expect_tx_counter(TX_RETRY_CNT, 32'd1, "tx retry");
        expect_tx_counter(TX_FAIL_CNT, 32'd1, "tx dropped fail");
        expect_tx_counter(TX_BUF_LEVEL, 32'd0, "tx buffer empty");
        expect_tx_counter(TX_BUF_SPACE, 32'd4096, "tx buffer space");
        expect_rx_counter(RX_FIFO_LEVEL, 32'd0, "rx fifo empty");
        expect_rx_counter(RX_FIFO_SPACE, 32'd4096, "rx fifo space restored");
        expect_rx_counter(RX_COMMIT_CNT, 32'd19, "rx ack commit count");
        expect_rx_counter(RX_BUSY_DROP_CNT, 32'h0001_0002, "rx busy/drop count");

        if (error_count == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL error_count=%0d", error_count);
        end
        #100;
        $finish;
    end
endmodule
