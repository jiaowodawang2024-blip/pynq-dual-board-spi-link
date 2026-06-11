//------------------------------------------------------------------------------
// rx_stat_counter.v
//
// RX-side packet result and error counters for the SPI link test.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module rx_stat_counter (
    input             clk,
    input             rst_n,
    input             clear,
    input             packet_done,
    input             ack_event,
    input             nack_event,
    input             crc_error,
    input             header_error,
    input             seq_error,
    input             payload_error,
    input      [31:0] byte_error_events,
    input      [15:0] packet_id,
    input      [7:0]  error_type,
    output     [31:0] rx_packet_cnt,
    output     [31:0] ack_cnt,
    output     [31:0] nack_cnt,
    output     [31:0] crc_error_cnt,
    output     [31:0] header_error_cnt,
    output     [31:0] seq_error_cnt,
    output     [31:0] payload_error_cnt,
    output     [31:0] byte_error_cnt,
    output     [31:0] bit_error_cnt,
    output     [31:0] last_packet_id,
    output     [31:0] last_error_packet_id,
    output     [31:0] last_error_type
);
    reg [31:0] rx_packet_cnt_q, ack_cnt_q, nack_cnt_q;
    reg [31:0] crc_error_cnt_q, header_error_cnt_q, seq_error_cnt_q;
    reg [31:0] payload_error_cnt_q, byte_error_cnt_q, bit_error_cnt_q;
    reg [31:0] last_packet_id_q, last_error_packet_id_q, last_error_type_q;
    reg [31:0] byte_error_events_q;

    assign rx_packet_cnt       = rx_packet_cnt_q;
    assign ack_cnt             = ack_cnt_q;
    assign nack_cnt            = nack_cnt_q;
    assign crc_error_cnt       = crc_error_cnt_q;
    assign header_error_cnt    = header_error_cnt_q;
    assign seq_error_cnt       = seq_error_cnt_q;
    assign payload_error_cnt   = payload_error_cnt_q;
    assign byte_error_cnt      = byte_error_cnt_q;
    assign bit_error_cnt       = bit_error_cnt_q;
    assign last_packet_id      = last_packet_id_q;
    assign last_error_packet_id = last_error_packet_id_q;
    assign last_error_type     = last_error_type_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_packet_cnt_q       <= 32'h0000_0000;
            ack_cnt_q             <= 32'h0000_0000;
            nack_cnt_q            <= 32'h0000_0000;
            crc_error_cnt_q       <= 32'h0000_0000;
            header_error_cnt_q    <= 32'h0000_0000;
            seq_error_cnt_q       <= 32'h0000_0000;
            payload_error_cnt_q   <= 32'h0000_0000;
            byte_error_cnt_q      <= 32'h0000_0000;
            bit_error_cnt_q       <= 32'h0000_0000;
            last_packet_id_q      <= 32'h0000_0000;
            last_error_packet_id_q <= 32'h0000_0000;
            last_error_type_q     <= 32'h0000_0000;
            byte_error_events_q   <= 32'h0000_0000;
        end else if (clear) begin
            rx_packet_cnt_q       <= 32'h0000_0000;
            ack_cnt_q             <= 32'h0000_0000;
            nack_cnt_q            <= 32'h0000_0000;
            crc_error_cnt_q       <= 32'h0000_0000;
            header_error_cnt_q    <= 32'h0000_0000;
            seq_error_cnt_q       <= 32'h0000_0000;
            payload_error_cnt_q   <= 32'h0000_0000;
            byte_error_cnt_q      <= 32'h0000_0000;
            bit_error_cnt_q       <= 32'h0000_0000;
            last_packet_id_q      <= 32'h0000_0000;
            last_error_packet_id_q <= 32'h0000_0000;
            last_error_type_q     <= 32'h0000_0000;
            byte_error_events_q   <= byte_error_events;
        end else begin
            if (packet_done) begin
                rx_packet_cnt_q  <= rx_packet_cnt_q + 32'h0000_0001;
                last_packet_id_q <= {16'h0000, packet_id};
                if (crc_error) crc_error_cnt_q <= crc_error_cnt_q + 32'h0000_0001;
                if (header_error) header_error_cnt_q <= header_error_cnt_q + 32'h0000_0001;
                if (seq_error) seq_error_cnt_q <= seq_error_cnt_q + 32'h0000_0001;
                if (payload_error) payload_error_cnt_q <= payload_error_cnt_q + 32'h0000_0001;
                if (crc_error || header_error || seq_error || payload_error) begin
                    last_error_packet_id_q <= {16'h0000, packet_id};
                    last_error_type_q      <= {24'h000000, error_type};
                end
            end
            if (ack_event) ack_cnt_q <= ack_cnt_q + 32'h0000_0001;
            if (nack_event) nack_cnt_q <= nack_cnt_q + 32'h0000_0001;
            if (byte_error_events != byte_error_events_q) begin
                byte_error_cnt_q    <= byte_error_cnt_q + (byte_error_events - byte_error_events_q);
                byte_error_events_q <= byte_error_events;
            end
        end
    end

endmodule
