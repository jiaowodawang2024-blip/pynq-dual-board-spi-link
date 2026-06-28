//------------------------------------------------------------------------------
// tb_spi_link_tx_fifo_auto.v
//
// Focused FIFO-only TX testbench with a minimal SPI response model.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_spi_link_tx_fifo_auto;
    localparam TX_CTRL      = 8'h00;
    localparam TX_CFG0      = 8'h04;
    localparam TX_CFG1      = 8'h08;
    localparam TX_CFG2      = 8'h0C;
    localparam TX_TIMEOUT   = 8'h14;
    localparam TX_STATUS    = 8'h18;
    localparam TX_PKT_CNT   = 8'h20;
    localparam TX_ATT_CNT   = 8'h24;
    localparam TX_ACK_CNT   = 8'h28;
    localparam TX_NACK_CNT  = 8'h2C;
    localparam TX_TO_CNT    = 8'h30;
    localparam TX_RETRY_CNT = 8'h34;
    localparam TX_FAIL_CNT  = 8'h38;

    localparam CTRL_START = 32'h0000_0001;
    localparam CTRL_CLEAR = 32'h0000_0002;
    localparam RESP_ACK   = 8'h79;
    localparam RESP_NACK  = 8'h1F;
    localparam RESP_BUSY  = 8'h3C;
    localparam [31:0] BOUNDARY_TIMEOUT = 32'd194;

    reg clk;
    reg rst_n;
    reg wr_en;
    reg rd_en;
    reg [7:0] addr;
    reg [31:0] wr_data;
    wire [31:0] rd_data;
    wire [31:0] debug_status;
    wire spi_cs_n;
    wire spi_sclk;
    wire spi_mosi;
    wire spi_miso;
    wire payload_ready;
    wire payload_active;

    integer error_count;
    integer terminal_response_count;
    integer test_mode;
    integer expected_payload_base;
    integer packet_attempt_count [0:5759];
    integer pending_packet_id;
    integer pending_attempt;
    integer pending_poll_count;
    integer packet_frame_count;
    integer poll_frame_count;
    integer tx_byte_count;
    integer idx;

    reg [7:0] frame_bytes [0:2047];
    reg [7:0] rx_shift;
    integer bit_count;
    integer byte_count;
    integer is_poll_frame;
    reg miso_q;
    reg response_active;
    reg response_skip_negedge;
    reg [7:0] response_byte;
    integer response_bit_index;
    reg cs_q1, cs_q2;
    reg sclk_q1, sclk_q2;
    reg mosi_q1, mosi_q2;

    wire cs_active_w;
    wire cs_fall_w;
    wire cs_rise_w;
    wire sclk_rise_w;
    wire sclk_fall_w;

    assign spi_miso = miso_q;
    assign cs_active_w = !cs_q2;
    assign cs_fall_w = cs_q2 && !cs_q1;
    assign cs_rise_w = !cs_q2 && cs_q1;
    assign sclk_rise_w = !sclk_q2 && sclk_q1;
    assign sclk_fall_w = sclk_q2 && !sclk_q1;

    spi_link_tx_fifo_auto_top u_dut (
        .clk(clk),
        .rst_n(rst_n),
        .reg_wr_en(wr_en),
        .reg_wr_addr(addr),
        .reg_wr_data(wr_data),
        .reg_rd_en(rd_en),
        .reg_rd_addr(addr),
        .reg_rd_data(rd_data),
        .spi_cs_n(spi_cs_n),
        .spi_sclk(spi_sclk),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .tx_payload_data(8'h00),
        .tx_payload_valid(1'b1),
        .tx_payload_ready(payload_ready),
        .tx_payload_active(payload_active),
        .debug_status(debug_status)
    );

    initial begin
        clk = 1'b0;
        forever #2.5 clk = ~clk;
    end

    function [15:0] crc16_byte;
        input [15:0] crc_in;
        input [7:0] data_in;
        reg [15:0] crc;
        integer i;
        begin
            crc = crc_in ^ {data_in, 8'h00};
            for (i = 0; i < 8; i = i + 1) begin
                if (crc[15]) begin
                    crc = (crc << 1) ^ 16'h1021;
                end else begin
                    crc = (crc << 1);
                end
            end
            crc16_byte = crc;
        end
    endfunction

    function [7:0] next_response;
        input dummy;
        integer response;
        begin
            response = RESP_ACK;
            if (test_mode == 1) begin
                if ((pending_packet_id == 1) && (pending_attempt == 0)) begin
                    response = RESP_NACK;
                end else if ((pending_packet_id == 2) && (pending_poll_count < 2)) begin
                    response = RESP_BUSY;
                end else if ((pending_packet_id == 3) && (pending_attempt == 0)) begin
                    response = 8'h55;
                end
            end
            pending_poll_count = pending_poll_count + 1;
            next_response = response[7:0];
        end
    endfunction

    task tx_write;
        input [7:0] wr_addr;
        input [31:0] data;
        begin
            @(posedge clk);
            addr = wr_addr;
            wr_data = data;
            wr_en = 1'b1;
            @(posedge clk);
            wr_en = 1'b0;
        end
    endtask

    task tx_read;
        input [7:0] rd_addr;
        output [31:0] data;
        begin
            @(posedge clk);
            addr = rd_addr;
            rd_en = 1'b1;
            @(posedge clk);
            rd_en = 1'b0;
            @(posedge clk);
            data = rd_data;
        end
    endtask

    task wait_done;
        reg [31:0] status;
        integer i;
        begin
            status = 32'h0;
            // The 5760x90-byte ACK batch runs for roughly 21 million core
            // cycles at the fixed 50 MHz lane rate. Poll the core status at
            // core speed here; register-map reads are checked separately.
            for (i = 0; i < 25000000; i = i + 1) begin
                @(posedge clk);
                if (u_dut.test_done_q) begin
                    i = 25000000;
                end
            end
            tx_read(TX_STATUS, status);
            if (!status[1]) begin
                $display("ERROR: timeout waiting done status=0x%08x", status);
                error_count = error_count + 1;
            end
        end
    endtask

    task expect_reg;
        input [7:0] rd_addr;
        input [31:0] expected;
        input [160*8-1:0] name;
        reg [31:0] got;
        begin
            tx_read(rd_addr, got);
            if (got !== expected) begin
                $display("ERROR: %0s expected %0d got %0d (0x%08x)",
                         name, expected, got, got);
                error_count = error_count + 1;
            end
        end
    endtask

    task verify_packet_frame;
        integer packet_id;
        integer payload_len;
        integer payload_idx;
        integer expected_byte;
        reg [15:0] crc;
        reg [15:0] got_crc;
        begin
            if (byte_count < 9) begin
                $display("ERROR: short packet frame byte_count=%0d", byte_count);
                error_count = error_count + 1;
            end else begin
                packet_id = {frame_bytes[2], frame_bytes[3]};
                payload_len = {frame_bytes[4], frame_bytes[5]};
                if ((frame_bytes[0] !== 8'hA5) || (frame_bytes[1] !== 8'h5A)) begin
                    $display("ERROR: packet%0d bad sync 0x%02x 0x%02x",
                             packet_id, frame_bytes[0], frame_bytes[1]);
                    error_count = error_count + 1;
                end
                if (byte_count != (payload_len + 9)) begin
                    $display("ERROR: packet%0d byte_count got %0d expected %0d",
                             packet_id, byte_count, payload_len + 9);
                    error_count = error_count + 1;
                end
                crc = 16'hFFFF;
                for (payload_idx = 0; payload_idx < (payload_len + 7); payload_idx = payload_idx + 1) begin
                    crc = crc16_byte(crc, frame_bytes[payload_idx]);
                end
                got_crc = {frame_bytes[payload_len + 7], frame_bytes[payload_len + 8]};
                if (got_crc !== crc) begin
                    $display("ERROR: packet%0d CRC got 0x%04x expected 0x%04x",
                             packet_id, got_crc, crc);
                    error_count = error_count + 1;
                end
                if ((test_mode != 3) || (packet_id == 0) || (packet_id == 5759)) begin
                    for (payload_idx = 0; payload_idx < payload_len; payload_idx = payload_idx + 1) begin
                        expected_byte = (expected_payload_base + packet_id * payload_len + payload_idx) & 8'hFF;
                        if (frame_bytes[7 + payload_idx] !== expected_byte[7:0]) begin
                            $display("ERROR: packet%0d payload[%0d] got=0x%02x expected=0x%02x",
                                     packet_id, payload_idx, frame_bytes[7 + payload_idx],
                                     expected_byte[7:0]);
                            error_count = error_count + 1;
                            payload_idx = payload_len;
                        end
                    end
                end
                pending_packet_id = packet_id;
                pending_attempt = packet_attempt_count[packet_id];
                packet_attempt_count[packet_id] = packet_attempt_count[packet_id] + 1;
                pending_poll_count = 0;
                packet_frame_count = packet_frame_count + 1;
            end
        end
    endtask

    always @(negedge spi_cs_n) begin
        response_active = 1'b0;
        response_skip_negedge = 1'b0;
        response_bit_index = 0;
        miso_q = 1'b0;
    end

    always @(posedge spi_cs_n) begin
        response_active = 1'b0;
        response_skip_negedge = 1'b0;
        miso_q = 1'b0;
    end

    always @(negedge spi_sclk) begin
        if (!spi_cs_n && response_active) begin
            if (response_bit_index >= 0) begin
                miso_q = response_byte[response_bit_index];
                response_bit_index = response_bit_index - 1;
            end
        end
    end

    always @(posedge clk) begin
        if (rst_n && u_dut.phy_rx_valid_w && u_dut.poll_response_window_w &&
            u_dut.timeout_terminal_q) begin
            terminal_response_count = terminal_response_count + 1;
        end
        if (rst_n && u_dut.phy_tx_valid_w && u_dut.phy_tx_ready_w) begin
            if ((u_dut.state_q == 4'd3) || (u_dut.state_q == 4'd4) ||
                (u_dut.state_q == 4'd5) || (u_dut.state_q == 4'd6)) begin
                frame_bytes[tx_byte_count] = u_dut.phy_tx_data_w;
                tx_byte_count = tx_byte_count + 1;
                if (u_dut.state_q == 4'd6) begin
                    byte_count = tx_byte_count;
                    verify_packet_frame();
                    tx_byte_count = 0;
                end
            end else if (u_dut.state_q == 4'd8) begin
                if ((u_dut.poll_tx_idx_q == 2'd0) && (u_dut.phy_tx_data_w !== 8'hC3)) begin
                    $display("ERROR: poll magic got 0x%02x", u_dut.phy_tx_data_w);
                    error_count = error_count + 1;
                end
                if ((u_dut.poll_tx_idx_q == 2'd1) && (u_dut.phy_tx_data_w !== 8'hA7)) begin
                    $display("ERROR: poll command got 0x%02x", u_dut.phy_tx_data_w);
                    error_count = error_count + 1;
                end
                if (u_dut.poll_tx_idx_q == 2'd2) begin
                    poll_frame_count = poll_frame_count + 1;
                    response_byte = next_response(1'b0);
                    if (test_mode == 3) begin
                        // The capacity test validates the FIFO/staging and
                        // packet FSM at core speed. Short tests above retain
                        // real 50 MHz SPI serialization for all responses.
                        force u_dut.phy_rx_data_w = response_byte;
                        force u_dut.phy_rx_valid_w = 1'b1;
                        fork
                            begin
                                @(posedge clk);
                                release u_dut.phy_rx_data_w;
                                release u_dut.phy_rx_valid_w;
                            end
                        join
                    end else begin
                        miso_q = response_byte[7];
                        response_bit_index = 6;
                        response_active = 1'b1;
                    end
                end
            end
        end
    end

    initial begin
        rst_n = 1'b0;
        wr_en = 1'b0;
        rd_en = 1'b0;
        addr = 8'h00;
        wr_data = 32'h0000_0000;
        error_count = 0;
        terminal_response_count = 0;
        test_mode = 0;
        expected_payload_base = 0;
        pending_packet_id = 0;
        pending_attempt = 0;
        pending_poll_count = 0;
        packet_frame_count = 0;
        poll_frame_count = 0;
        tx_byte_count = 0;
        bit_count = 0;
        byte_count = 0;
        is_poll_frame = 0;
        miso_q = 1'b0;
        response_active = 1'b0;
        response_skip_negedge = 1'b0;
        response_byte = 8'h00;
        response_bit_index = 0;
        cs_q1 = 1'b1;
        cs_q2 = 1'b1;
        sclk_q1 = 1'b0;
        sclk_q2 = 1'b0;
        mosi_q1 = 1'b0;
        mosi_q2 = 1'b0;
        for (idx = 0; idx < 5760; idx = idx + 1) begin
            packet_attempt_count[idx] = 0;
        end

        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        repeat (200) @(posedge clk);

        test_mode = 1;
        tx_write(TX_CFG0, 32'd8);
        tx_write(TX_CFG1, 32'd4);
        tx_write(TX_CFG2, {16'h0000, 4'd3, 1'b0, 1'b1, 1'b0, 1'b0, 8'h2A});
        tx_write(TX_TIMEOUT, 32'd20000);
        tx_write(TX_CTRL, CTRL_CLEAR);
        tx_write(TX_CTRL, CTRL_START);
        wait_done();
        expect_reg(TX_PKT_CNT, 32'd4, "multi packet count");
        expect_reg(TX_ATT_CNT, 32'd6, "multi attempt count");
        expect_reg(TX_ACK_CNT, 32'd4, "multi ack count");
        expect_reg(TX_NACK_CNT, 32'd1, "multi nack count");
        expect_reg(TX_TO_CNT, 32'd0, "multi timeout count");
        expect_reg(TX_RETRY_CNT, 32'd2, "multi retry count");
        expect_reg(TX_FAIL_CNT, 32'd0, "multi fail count");

        expected_payload_base = expected_payload_base + 32;
        for (idx = 0; idx < 5760; idx = idx + 1) begin
            packet_attempt_count[idx] = 0;
        end
        test_mode = 2;
        tx_write(TX_CFG0, 32'd4);
        tx_write(TX_CFG1, 32'd1);
        tx_write(TX_CFG2, {16'h0000, 4'd1, 1'b0, 1'b1, 1'b0, 1'b0, 8'h11});
        tx_write(TX_TIMEOUT, 32'd5);
        tx_write(TX_CTRL, CTRL_CLEAR);
        tx_write(TX_CTRL, CTRL_START);
        wait_done();
        expect_reg(TX_PKT_CNT, 32'd1, "timeout packet count");
        expect_reg(TX_ATT_CNT, 32'd2, "timeout attempt count");
        expect_reg(TX_ACK_CNT, 32'd0, "timeout ack count");
        expect_reg(TX_TO_CNT, 32'd2, "timeout count");
        expect_reg(TX_RETRY_CNT, 32'd1, "timeout retry count");
        expect_reg(TX_FAIL_CNT, 32'd1, "timeout fail count");

        // An ACK arriving on the terminal count must lose to timeout, as it
        // did in the direct-count implementation. The selected count aligns
        // with the response byte completion at the fixed divider setting.
        expected_payload_base = expected_payload_base + 4;
        terminal_response_count = 0;
        test_mode = 4;
        tx_write(TX_CFG0, 32'd1);
        tx_write(TX_CFG1, 32'd1);
        tx_write(TX_CFG2, {16'h0000, 4'd0, 1'b0, 1'b1, 1'b0, 1'b0, 8'h33});
        tx_write(TX_TIMEOUT, BOUNDARY_TIMEOUT);
        tx_write(TX_CTRL, CTRL_CLEAR);
        tx_write(TX_CTRL, CTRL_START);
        wait_done();
        expect_reg(TX_PKT_CNT, 32'd1, "boundary packet count");
        expect_reg(TX_ATT_CNT, 32'd1, "boundary attempt count");
        expect_reg(TX_ACK_CNT, 32'd0, "boundary timeout priority ack count");
        expect_reg(TX_TO_CNT, 32'd1, "boundary timeout priority count");
        expect_reg(TX_FAIL_CNT, 32'd1, "boundary timeout priority fail count");
        if (terminal_response_count != 1) begin
            $display("ERROR: expected one response on terminal timeout cycle, got %0d",
                     terminal_response_count);
            error_count = error_count + 1;
        end

        if (!$test$plusargs("skip_long")) begin
            // Full supported packet count: validate first and last packet
            // payload and CRC/order framing, plus completed batch counters.
            expected_payload_base = expected_payload_base + 1;
            test_mode = 3;
            force u_dut.phy_tx_ready_w = 1'b1;
            tx_write(TX_CFG0, 32'd90);
            tx_write(TX_CFG1, 32'd5760);
            tx_write(TX_CFG2, {16'h0000, 4'd0, 1'b0, 1'b1, 1'b0, 1'b0, 8'h44});
            tx_write(TX_TIMEOUT, 32'd20000);
            tx_write(TX_CTRL, CTRL_CLEAR);
            tx_write(TX_CTRL, CTRL_START);
            wait_done();
            release u_dut.phy_tx_ready_w;
            expect_reg(TX_PKT_CNT, 32'd5760, "large batch packet count");
            expect_reg(TX_ATT_CNT, 32'd5760, "large batch attempt count");
            expect_reg(TX_ACK_CNT, 32'd5760, "large batch ack count");
            expect_reg(TX_NACK_CNT, 32'd0, "large batch nack count");
            expect_reg(TX_TO_CNT, 32'd0, "large batch timeout count");
            expect_reg(TX_RETRY_CNT, 32'd0, "large batch retry count");
            expect_reg(TX_FAIL_CNT, 32'd0, "large batch fail count");
        end

        $display("RESULT: packet_frames=%0d poll_frames=%0d", packet_frame_count, poll_frame_count);
        if (error_count == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL error_count=%0d", error_count);
        end
        #100;
        $finish;
    end

endmodule
