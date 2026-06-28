//------------------------------------------------------------------------------
// tx_stat_counter.v
//
// TX-side event counters for the SPI link test.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tx_stat_counter (
    input             clk,
    input             rst_n,
    input             clear,
    input             packet_event,
    input             attempt_event,
    input             ack_event,
    input             nack_event,
    input             timeout_event,
    input             retry_event,
    input             max_retry_fail_event,
    output     [31:0] tx_packet_cnt,
    output     [31:0] tx_attempt_cnt,
    output     [31:0] ack_cnt,
    output     [31:0] nack_cnt,
    output     [31:0] timeout_cnt,
    output     [31:0] retry_cnt,
    output     [31:0] max_retry_fail_cnt
);
    reg [31:0] tx_packet_cnt_q;
    reg [31:0] tx_attempt_cnt_q;
    reg [31:0] ack_cnt_q;
    reg [31:0] nack_cnt_q;
    reg [31:0] timeout_cnt_q;
    reg [31:0] retry_cnt_q;
    reg [31:0] max_retry_fail_cnt_q;

    assign tx_packet_cnt      = tx_packet_cnt_q;
    assign tx_attempt_cnt     = tx_attempt_cnt_q;
    assign ack_cnt            = ack_cnt_q;
    assign nack_cnt           = nack_cnt_q;
    assign timeout_cnt        = timeout_cnt_q;
    assign retry_cnt          = retry_cnt_q;
    assign max_retry_fail_cnt = max_retry_fail_cnt_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_packet_cnt_q      <= 32'h0000_0000;
            tx_attempt_cnt_q     <= 32'h0000_0000;
            ack_cnt_q            <= 32'h0000_0000;
            nack_cnt_q           <= 32'h0000_0000;
            timeout_cnt_q        <= 32'h0000_0000;
            retry_cnt_q          <= 32'h0000_0000;
            max_retry_fail_cnt_q <= 32'h0000_0000;
        end else if (clear) begin
            tx_packet_cnt_q      <= 32'h0000_0000;
            tx_attempt_cnt_q     <= 32'h0000_0000;
            ack_cnt_q            <= 32'h0000_0000;
            nack_cnt_q           <= 32'h0000_0000;
            timeout_cnt_q        <= 32'h0000_0000;
            retry_cnt_q          <= 32'h0000_0000;
            max_retry_fail_cnt_q <= 32'h0000_0000;
        end else begin
            if (packet_event) tx_packet_cnt_q <= tx_packet_cnt_q + 32'h0000_0001;
            if (attempt_event) tx_attempt_cnt_q <= tx_attempt_cnt_q + 32'h0000_0001;
            if (ack_event) ack_cnt_q <= ack_cnt_q + 32'h0000_0001;
            if (nack_event) nack_cnt_q <= nack_cnt_q + 32'h0000_0001;
            if (timeout_event) timeout_cnt_q <= timeout_cnt_q + 32'h0000_0001;
            if (retry_event) retry_cnt_q <= retry_cnt_q + 32'h0000_0001;
            if (max_retry_fail_event) max_retry_fail_cnt_q <= max_retry_fail_cnt_q + 32'h0000_0001;
        end
    end

endmodule
