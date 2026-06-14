//------------------------------------------------------------------------------
// tb_spi_link_arq_cpu_managed.v
//
// Focused Stop-and-Wait ARQ testbench. It exercises CPU-visible decisions
// while hardware owns payload capture, frame generation, CRC, SPI, parsing,
// response-poll transfers, and RX payload FIFO delivery.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_spi_link_arq_cpu_managed;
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
    localparam TX_BUF_LEVEL = 8'h54;
    localparam TX_BUF_SPACE = 8'h58;
    localparam TX_LAST_RESP = 8'h5C;

    localparam RX_CTRL      = 8'h00;
    localparam RX_CFG2      = 8'h0C;
    localparam RX_STATUS    = 8'h04;
    localparam RX_PKT_CNT   = 8'h20;
    localparam RX_ACK_CNT   = 8'h24;
    localparam RX_NACK_CNT  = 8'h28;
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
    localparam BPSK_BATCH_BYTES         = 720;
    localparam ARQ_PACKET_BYTES         = 90;
    localparam ARQ_PACKETS_PER_BATCH    = 8;
    localparam LARGE_PACKET_BYTES       = 1024;
    localparam RX_FIFO_BYTES            = 4096;

    reg clk;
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
    integer error_count;
    integer payload_seed;
    integer tx_payload_count;
    integer rx_payload_count;
    integer pkt_idx;
    integer trace_payload;
    integer base_payload_count;
    integer expected_payload_offset;
    reg [7:0] expected_payload_mem [0:16383];

    assign spi_mosi_to_rx = spi_mosi_raw;
    assign spi_miso_to_tx = drop_miso ? 1'b0 : spi_miso_raw;

    spi_link_tx_top u_tx (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(tx_wr_en), .reg_wr_addr(tx_addr), .reg_wr_data(tx_wr_data),
        .reg_rd_en(tx_rd_en), .reg_rd_addr(tx_addr), .reg_rd_data(tx_rd_data),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi_raw),
        .spi_miso(spi_miso_to_tx),
        .tx_payload_data(tx_payload_data), .tx_payload_valid(1'b1),
        .tx_payload_ready(tx_payload_ready), .tx_payload_active(tx_payload_active),
        .debug_status(tx_debug_status)
    );

    spi_link_rx_top u_rx (
        .clk(clk), .rst_n(rst_n),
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
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(negedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_payload_data <= 8'hFF;
            payload_seed    <= 0;
        end else if (tx_payload_ready) begin
            tx_payload_data <= tx_payload_data + 8'h01;
            payload_seed    <= payload_seed + 1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_payload_count <= 0;
        end else if (tx_payload_ready) begin
            if (trace_payload && (tx_payload_count < 16)) begin
                $display("TRACE_TX_BUILD idx=%0d data=0x%02x", tx_payload_count, tx_payload_data);
            end
            expected_payload_mem[tx_payload_count] <= tx_payload_data;
            tx_payload_count <= tx_payload_count + 1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_payload_count <= 0;
        end else if (rx_payload_valid && rx_payload_ready) begin
            #1;
            if (rx_payload_valid) begin
                if (trace_payload && (rx_payload_count < 16)) begin
                    $display("TRACE_RX_OUT idx=%0d data=0x%02x exp=0x%02x",
                             rx_payload_count, rx_payload_data,
                             expected_payload_mem[rx_payload_count + expected_payload_offset]);
                end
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

    task tx_write;
        input [7:0] addr;
        input [31:0] data;
        begin
            @(posedge clk);
            tx_addr = addr;
            tx_wr_data = data;
            tx_wr_en = 1'b1;
            @(posedge clk);
            tx_wr_en = 1'b0;
        end
    endtask

    task tx_read;
        input [7:0] addr;
        output [31:0] data;
        begin
            @(posedge clk);
            tx_addr = addr;
            tx_rd_en = 1'b1;
            @(posedge clk);
            tx_rd_en = 1'b0;
            @(posedge clk);
            data = tx_rd_data;
        end
    endtask

    task rx_write;
        input [7:0] addr;
        input [31:0] data;
        begin
            @(posedge clk);
            rx_addr = addr;
            rx_wr_data = data;
            rx_wr_en = 1'b1;
            @(posedge clk);
            rx_wr_en = 1'b0;
        end
    endtask

    task rx_read;
        input [7:0] addr;
        output [31:0] data;
        begin
            @(posedge clk);
            rx_addr = addr;
            rx_rd_en = 1'b1;
            @(posedge clk);
            rx_rd_en = 1'b0;
            @(posedge clk);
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
            for (i = 0; i < 200000; i = i + 1) begin
                tx_read(TX_STATUS, status);
                if (status[bit_index]) i = 200000;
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
            for (i = 0; i < 200000; i = i + 1) begin
                rx_read(RX_STATUS, status);
                if (status[bit_index]) i = 200000;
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
                $display("ERROR: %0s expected %0d got %0d", name, exp, got);
                error_count = error_count + 1;
            end
        end
    endtask

    task wait_rx_payload_count;
        input integer exp_count;
        input [160*8-1:0] name;
        integer i;
        begin
            if (rx_payload_count != exp_count) begin
                for (i = 0; i < 200000; i = i + 1) begin
                    @(posedge clk);
                    if (rx_payload_count == exp_count) i = 200000;
                end
            end
            if (rx_payload_count != exp_count) begin
                $display("ERROR: timeout waiting %0s expected %0d got %0d",
                         name, exp_count, rx_payload_count);
                error_count = error_count + 1;
            end
        end
    endtask

    task poll_and_expect;
        input integer bit_index;
        input [160*8-1:0] name;
        reg [31:0] status;
        begin
            tx_write(TX_CTRL, TX_CTRL_POLL);
            wait_tx_bit(TX_STATUS_RESULT_READY, "poll result");
            tx_read(TX_STATUS, status);
            if (!status[bit_index]) begin
                $display("ERROR: poll expected %0s status=0x%08x", name, status);
                error_count = error_count + 1;
            end
        end
    endtask

    task build_and_send;
        begin
            tx_write(TX_CTRL, TX_CTRL_BUILD);
            wait_tx_bit(TX_STATUS_PACKET_READY, "packet ready");
            tx_write(TX_CTRL, TX_CTRL_SEND);
            wait_tx_bit(TX_STATUS_PACKET_SENT, "packet sent");
            wait_rx_bit(RX_STATUS_PENDING, "packet pending");
        end
    endtask

    task send_ack_packet;
        begin
            rx_write(RX_CTRL, RX_CTRL_CLEAR_RESP);
            build_and_send();
            poll_and_expect(TX_STATUS_BUSY_RESP, "BUSY");
            rx_write(RX_CTRL, RX_CTRL_ACK_COMMIT);
            wait_rx_bit(RX_STATUS_RESPONSE_VALID, "response valid");
            poll_and_expect(TX_STATUS_ACK, "ACK");
            tx_write(TX_CTRL, TX_CTRL_ACCEPT);
        end
    endtask

    initial begin
        tx_wr_en = 1'b0; tx_rd_en = 1'b0; rx_wr_en = 1'b0; rx_rd_en = 1'b0;
        tx_addr = 8'h00; rx_addr = 8'h00; tx_wr_data = 32'h0; rx_wr_data = 32'h0;
        rx_payload_ready = 1'b0; drop_miso = 1'b0; error_count = 0; rst_n = 1'b0;
        expected_payload_offset = 0;
        trace_payload = $test$plusargs("TRACE_ARQ_PAYLOAD");

        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (20) @(posedge clk);

        tx_write(TX_CFG0, ARQ_PACKET_BYTES);
        tx_write(TX_CFG1, 32'd16);
        tx_write(TX_CFG2, 32'h0000_0200);
        tx_write(TX_SPI_CFG, 32'd2);
        tx_write(TX_TIMEOUT, 32'd1200);
        rx_write(RX_CFG2, 32'h0000_0200);
        tx_write(TX_CTRL, TX_CTRL_CLEAR_STATS);
        rx_write(RX_CTRL, RX_CTRL_CLEAR);

        $display("TEST: ARQ clean 720B BPSK batch split into 8x90B packets");
        rx_payload_ready = 1'b0;
        for (pkt_idx = 0; pkt_idx < ARQ_PACKETS_PER_BATCH; pkt_idx = pkt_idx + 1) begin
            send_ack_packet();
        end
        if (rx_payload_count != 0) begin
            $display("ERROR: RX payload reached downstream before whole 8-packet batch");
            error_count = error_count + 1;
        end
        expect_rx_counter(RX_FIFO_LEVEL, 32'd719, "rx fifo level with one byte staged");
        expect_rx_counter(RX_FIFO_SPACE, 32'd3377, "rx fifo space with one byte staged");
        rx_payload_ready = 1'b1;
        wait_rx_payload_count(BPSK_BATCH_BYTES, "first 720B BPSK batch");

        $display("TEST: ARQ NACK then software retry");
        rx_payload_ready = 1'b0;
        rx_write(RX_CTRL, RX_CTRL_CLEAR_RESP);
        build_and_send();
        rx_write(RX_CTRL, RX_CTRL_NACK_DROP);
        poll_and_expect(TX_STATUS_NACK, "NACK");
        rx_write(RX_CTRL, RX_CTRL_CLEAR_RESP);
        tx_write(TX_CTRL, TX_CTRL_RETRY);
        wait_tx_bit(TX_STATUS_PACKET_SENT, "retry packet sent");
        wait_rx_bit(RX_STATUS_PENDING, "retry packet pending");
        rx_write(RX_CTRL, RX_CTRL_ACK_COMMIT);
        wait_rx_bit(RX_STATUS_RESPONSE_VALID, "retry response valid");
        if (rx_payload_count != BPSK_BATCH_BYTES) begin
            $display("ERROR: retry payload reached downstream before commit");
            error_count = error_count + 1;
        end
        rx_payload_ready = 1'b1;
        poll_and_expect(TX_STATUS_ACK, "retry ACK");
        tx_write(TX_CTRL, TX_CTRL_ACCEPT);
        wait_rx_payload_count(BPSK_BATCH_BYTES + ARQ_PACKET_BYTES, "retry 90B payload");

        $display("TEST: ARQ invalid response then drop");
        rx_payload_ready = 1'b0;
        rx_write(RX_CTRL, RX_CTRL_CLEAR_RESP);
        build_and_send();
        rx_write(RX_CTRL, RX_CTRL_BUSY_HOLD);
        drop_miso = 1'b1;
        poll_and_expect(TX_STATUS_INVALID, "invalid response");
        drop_miso = 1'b0;
        tx_write(TX_CTRL, TX_CTRL_DROP);
        rx_write(RX_CTRL, RX_CTRL_NACK_DROP);
        expected_payload_offset = expected_payload_offset + ARQ_PACKET_BYTES;
        repeat (20) @(posedge clk);

        $display("TEST: RX 4KB FIFO backpressure and no-space BUSY");
        tx_write(TX_CFG0, LARGE_PACKET_BYTES);
        rx_payload_ready = 1'b0;
        base_payload_count = rx_payload_count;
        for (pkt_idx = 0; pkt_idx < 4; pkt_idx = pkt_idx + 1) begin
            send_ack_packet();
        end
        expect_rx_counter(RX_FIFO_LEVEL, 32'd4095, "rx fifo almost full with one byte staged");
        expect_rx_counter(RX_FIFO_SPACE, 32'd1, "rx fifo one-byte space with output staged");
        rx_write(RX_CTRL, RX_CTRL_CLEAR_RESP);
        build_and_send();
        rx_write(RX_CTRL, RX_CTRL_ACK_COMMIT);
        wait_rx_bit(RX_STATUS_RESPONSE_VALID, "full response valid");
        poll_and_expect(TX_STATUS_BUSY_RESP, "FIFO full BUSY");
        rx_write(RX_CTRL, RX_CTRL_NACK_DROP);
        tx_write(TX_CTRL, TX_CTRL_DROP);
        rx_payload_ready = 1'b1;
        wait_rx_payload_count(base_payload_count + RX_FIFO_BYTES, "4KB FIFO drain");
        expected_payload_offset = expected_payload_offset + ARQ_PACKET_BYTES;

        expect_tx_counter(TX_PKT_CNT, 32'd15, "tx packets decided");
        expect_tx_counter(TX_ATT_CNT, 32'd16, "tx attempts");
        expect_tx_counter(TX_ACK_CNT, 32'd13, "tx ack");
        expect_tx_counter(TX_NACK_CNT, 32'd1, "tx nack");
        expect_tx_counter(TX_RETRY_CNT, 32'd1, "tx retry");
        expect_tx_counter(TX_FAIL_CNT, 32'd1, "tx dropped fail");
        expect_tx_counter(TX_BUF_LEVEL, 32'd0, "tx buffer empty");
        expect_tx_counter(TX_BUF_SPACE, 32'd4096, "tx buffer space");
        expect_tx_counter(TX_LAST_RESP, 32'h0000_003C, "tx last BUSY response");
        expect_rx_counter(RX_FIFO_LEVEL, 32'd0, "rx fifo empty");
        expect_rx_counter(RX_FIFO_SPACE, 32'd4096, "rx fifo space restored");
        expect_rx_counter(RX_COMMIT_CNT, 32'd13, "rx ack commit count");
        expect_rx_counter(RX_BUSY_DROP_CNT, 32'h0001_0003, "rx busy/drop count");

        if (error_count == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL error_count=%0d", error_count);
        end
        #100;
        $finish;
    end
endmodule
