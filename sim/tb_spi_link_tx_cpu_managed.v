//------------------------------------------------------------------------------
// tb_spi_link_tx_cpu_managed.v
//
// Focused CPU-managed TX testbench. It exercises the BRAM-backed build,
// send-once, software retry, accept, and drop control protocol.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_spi_link_tx_cpu_managed;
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

    localparam RX_CTRL      = 8'h00;
    localparam RX_PKT_CNT   = 8'h20;
    localparam RX_ACK_CNT   = 8'h24;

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

    reg clk;
    reg rst_n;
    reg tx_wr_en, tx_rd_en, rx_wr_en, rx_rd_en;
    reg [7:0] tx_addr, rx_addr;
    reg [31:0] tx_wr_data, rx_wr_data;
    wire [31:0] tx_rd_data, rx_rd_data;
    wire [31:0] tx_debug_status;
    wire spi_cs_n, spi_sclk, spi_mosi_raw, spi_miso_raw;
    wire spi_mosi_to_rx, spi_miso_to_tx;
    wire rx_dbg_rx_valid, rx_dbg_packet_done, rx_dbg_ack_valid;
    wire [7:0] rx_dbg_rx_data, rx_dbg_ack_data;
    wire tx_payload_ready_unused, tx_payload_active_unused;
    wire [7:0] rx_payload_data_unused;
    wire rx_payload_valid_unused, rx_payload_last_unused;

    reg force_mosi_flip;
    reg inject_flip_enable;
    reg drop_miso;
    integer spi_edge_count;
    integer error_count;

    assign spi_mosi_to_rx = force_mosi_flip ? ~spi_mosi_raw : spi_mosi_raw;
    assign spi_miso_to_tx = drop_miso ? 1'b0 : spi_miso_raw;

    spi_link_tx_top u_tx (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(tx_wr_en), .reg_wr_addr(tx_addr), .reg_wr_data(tx_wr_data),
        .reg_rd_en(tx_rd_en), .reg_rd_addr(tx_addr), .reg_rd_data(tx_rd_data),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi_raw),
        .spi_miso(spi_miso_to_tx),
        .tx_payload_data(8'h00), .tx_payload_valid(1'b0),
        .tx_payload_ready(tx_payload_ready_unused),
        .tx_payload_active(tx_payload_active_unused),
        .debug_status(tx_debug_status)
    );

    spi_link_rx_top u_rx (
        .clk(clk), .rst_n(rst_n),
        .reg_wr_en(rx_wr_en), .reg_wr_addr(rx_addr), .reg_wr_data(rx_wr_data),
        .reg_rd_en(rx_rd_en), .reg_rd_addr(rx_addr), .reg_rd_data(rx_rd_data),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi_to_rx),
        .spi_miso(spi_miso_raw), .dbg_rx_valid(rx_dbg_rx_valid),
        .dbg_rx_data(rx_dbg_rx_data), .dbg_packet_done(rx_dbg_packet_done),
        .dbg_ack_valid(rx_dbg_ack_valid), .dbg_ack_data(rx_dbg_ack_data),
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

    task configure_cpu;
        input [15:0] payload_len;
        input [15:0] packet_num;
        input [7:0] pattern_type;
        begin
            tx_write(TX_CFG0, {16'h0000, payload_len});
            tx_write(TX_CFG1, {16'h0000, packet_num});
            tx_write(TX_CFG2, {16'h0000, 4'd3, 2'b00, 1'b1, 1'b0, pattern_type});
            tx_write(TX_SPI_CFG, 32'd2);
            tx_write(TX_TIMEOUT, 32'd700);
            tx_write(TX_CTRL, CTRL_CLEAR_STATS);
            rx_write(RX_CTRL, 32'h0000_0001);
        end
    endtask

    task wait_status_bit;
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
                $display("ERROR: timeout waiting for %0s status=0x%08x", name, status);
                error_count = error_count + 1;
            end
        end
    endtask

    task expect_tx;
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

    task expect_rx;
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

    task build_send_accept;
        reg [31:0] status;
        begin
            tx_write(TX_CTRL, CTRL_BUILD_PACKET);
            wait_status_bit(STATUS_PACKET_READY, "packet_ready");
            tx_write(TX_CTRL, CTRL_SEND_ONCE);
            wait_status_bit(STATUS_PACKET_SENT, "packet_sent");
            tx_write(TX_CTRL, CTRL_POLL_RESPONSE);
            wait_status_bit(STATUS_RESULT_READY, "result_ready");
            tx_read(TX_STATUS, status);
            if (!status[STATUS_ACK_OK]) begin
                $display("ERROR: expected ACK status=0x%08x", status);
                error_count = error_count + 1;
            end
            tx_write(TX_CTRL, CTRL_ACCEPT_PACKET);
            repeat (10) @(posedge clk);
        end
    endtask

    initial begin
        tx_wr_en = 1'b0; tx_rd_en = 1'b0; rx_wr_en = 1'b0; rx_rd_en = 1'b0;
        tx_addr = 8'h00; rx_addr = 8'h00; tx_wr_data = 32'h0; rx_wr_data = 32'h0;
        force_mosi_flip = 1'b0; inject_flip_enable = 1'b0; drop_miso = 1'b0;
        spi_edge_count = 0; error_count = 0; rst_n = 1'b0;

        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (20) @(posedge clk);

        $display("TEST: cpu-managed clean");
        configure_cpu(16'd16, 16'd3, 8'h00);
        build_send_accept();
        build_send_accept();
        build_send_accept();
        expect_tx(TX_PKT_CNT, 32'd3, "clean tx packets");
        expect_tx(TX_ATT_CNT, 32'd3, "clean tx attempts");
        expect_tx(TX_ACK_CNT, 32'd3, "clean tx ack");
        expect_rx(RX_PKT_CNT, 32'd3, "clean rx packets");
        expect_rx(RX_ACK_CNT, 32'd3, "clean rx ack");

        $display("TEST: cpu-managed retry");
        configure_cpu(16'd32, 16'd1, 8'h00);
        tx_write(TX_CTRL, CTRL_BUILD_PACKET);
        wait_status_bit(STATUS_PACKET_READY, "retry packet_ready");
        inject_flip_enable = 1'b1;
        tx_write(TX_CTRL, CTRL_SEND_ONCE);
        wait_status_bit(STATUS_PACKET_SENT, "retry first sent");
        tx_write(TX_CTRL, CTRL_POLL_RESPONSE);
        wait_status_bit(STATUS_RESULT_READY, "retry first result");
        tx_write(TX_CTRL, CTRL_RETRY_PACKET);
        wait_status_bit(STATUS_PACKET_SENT, "retry second sent");
        tx_write(TX_CTRL, CTRL_POLL_RESPONSE);
        wait_status_bit(STATUS_RESULT_READY, "retry second result");
        tx_write(TX_CTRL, CTRL_ACCEPT_PACKET);
        repeat (10) @(posedge clk);
        expect_tx(TX_PKT_CNT, 32'd1, "retry tx packets");
        expect_tx(TX_ATT_CNT, 32'd2, "retry tx attempts");
        expect_tx(TX_NACK_CNT, 32'd1, "retry tx nack");
        expect_tx(TX_ACK_CNT, 32'd1, "retry tx ack");
        expect_tx(TX_RETRY_CNT, 32'd1, "retry tx retry");

        $display("TEST: cpu-managed timeout/drop");
        configure_cpu(16'd16, 16'd1, 8'h02);
        tx_write(TX_CTRL, CTRL_BUILD_PACKET);
        wait_status_bit(STATUS_PACKET_READY, "timeout packet_ready");
        drop_miso = 1'b1;
        tx_write(TX_CTRL, CTRL_SEND_ONCE);
        wait_status_bit(STATUS_PACKET_SENT, "timeout packet sent");
        tx_write(TX_CTRL, CTRL_POLL_RESPONSE);
        wait_status_bit(STATUS_RESULT_READY, "timeout result");
        drop_miso = 1'b0;
        tx_write(TX_CTRL, CTRL_DROP_PACKET);
        repeat (10) @(posedge clk);
        expect_tx(TX_PKT_CNT, 32'd1, "timeout tx packets");
        expect_tx(TX_ATT_CNT, 32'd1, "timeout tx attempts");
        expect_tx(TX_FAIL_CNT, 32'd1, "timeout fail");

        if (error_count == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL error_count=%0d", error_count);
        end
        #100;
        $finish;
    end
endmodule
