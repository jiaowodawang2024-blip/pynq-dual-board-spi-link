//------------------------------------------------------------------------------
// spi_link_rx_lane.v
//
// One hardware-managed RX lane for the dual-SPI RX-to-DDR path. The lane parses
// the existing SPI packet format, checks header/length/CRC, and commits each
// accepted packet into a small two-slot packet buffer. The output record format
// is unchanged from the original DDR record stream.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_link_rx_lane #(
    parameter [7:0] LANE_ID         = 8'd0,
    parameter       MAX_PAYLOAD_LEN = 96,
    parameter       FIFO_DEPTH      = 2
) (
    input             clk,
    input             rst_n,
    input             clear,
    input             capture_active,

    input             spi_cs_n,
    input             spi_sclk,
    input             spi_mosi,
    output            spi_miso,

    output            out_packet_valid,
    output     [15:0] out_packet_words,
    input             out_enable,
    output            out_valid,
    output     [31:0] out_data,
    output            out_last,
    input             out_ready,

    output            dbg_rx_valid,
    output     [7:0]  dbg_rx_data,
    output            dbg_packet_done,
    output            dbg_ack_valid,
    output     [7:0]  dbg_ack_data,

    output     [31:0] status_value,
    output     [31:0] rx_packet_cnt,
    output     [31:0] accepted_packet_cnt,
    output     [31:0] ack_response_cnt,
    output     [31:0] nack_response_cnt,
    output     [31:0] busy_response_cnt,
    output     [31:0] crc_error_cnt,
    output     [31:0] header_error_cnt,
    output     [31:0] payload_error_cnt,
    output     [31:0] fifo_level,
    output     [31:0] last_packet_id
);
    function integer clog2;
        input integer value;
        integer tmp;
        begin
            tmp = value - 1;
            for (clog2 = 0; tmp > 0; clog2 = clog2 + 1) begin
                tmp = tmp >> 1;
            end
        end
    endfunction

    localparam PAYLOAD_WORDS      = (MAX_PAYLOAD_LEN + 3) / 4;
    localparam MAX_RECORD_WORDS   = 4 + PAYLOAD_WORDS;
    localparam PAYLOAD_ADDR_W     = (PAYLOAD_WORDS <= 1) ? 1 : clog2(PAYLOAD_WORDS);
    localparam CAPTURE_COUNT_W    = (MAX_PAYLOAD_LEN <= 1) ? 1 : clog2(MAX_PAYLOAD_LEN + 1);
    localparam RECORD_IDX_W       = (MAX_RECORD_WORDS <= 1) ? 1 : clog2(MAX_RECORD_WORDS);
    localparam RECORD_WORD_COUNT_W = (MAX_RECORD_WORDS <= 1) ? 1 : clog2(MAX_RECORD_WORDS + 1);
    localparam SLOT_COUNT         = 2;
    localparam SLOT_MEM_WORDS     = SLOT_COUNT * PAYLOAD_WORDS;
    localparam SLOT_MEM_ADDR_W    = (SLOT_MEM_WORDS <= 1) ? 1 : clog2(SLOT_MEM_WORDS);

    localparam [CAPTURE_COUNT_W-1:0] MAX_CAPTURE_COUNT = MAX_PAYLOAD_LEN;
    localparam [SLOT_MEM_ADDR_W-1:0] SLOT1_BASE = PAYLOAD_WORDS;
    localparam [31:0] RECORD_MAGIC = 32'h5258_504B; // "RXPK"
    localparam [7:0] POLL_MAGIC = 8'hC3;
    localparam [7:0] POLL_CMD   = 8'hA7;
    localparam [7:0] RESP_ACK   = 8'h79;
    localparam [7:0] RESP_NACK  = 8'h1F;
    localparam [7:0] RESP_BUSY  = 8'h3C;

    reg [1:0]  spi_byte_index_q;
    reg        poll_mode_q;
    reg        capture_packet_q;
    reg        capture_slot_q;
    reg        wr_slot_q;
    reg        rd_slot_q;
    reg        response_valid_q;
    reg [7:0]  response_code_q;
    reg [PAYLOAD_ADDR_W-1:0] capture_payload_word_q;
    reg [1:0]  capture_payload_byte_q;
    reg [CAPTURE_COUNT_W-1:0] capture_payload_count_q;

    reg [SLOT_COUNT-1:0] slot_valid_q;
    reg [15:0] slot_payload_len_q [0:SLOT_COUNT-1];
    reg [15:0] slot_packet_id_q [0:SLOT_COUNT-1];
    reg [7:0]  slot_pattern_type_q [0:SLOT_COUNT-1];
    reg [15:0] slot_crc_q [0:SLOT_COUNT-1];
    reg [7:0]  slot_flags_q [0:SLOT_COUNT-1];
    reg [RECORD_WORD_COUNT_W-1:0] slot_record_words_q [0:SLOT_COUNT-1];
    reg [PAYLOAD_ADDR_W-1:0] slot_last_payload_word_q [0:SLOT_COUNT-1];
    reg [31:0] slot_tail_mask_q [0:SLOT_COUNT-1];
    reg [31:0] slot_payload_q [0:SLOT_MEM_WORDS-1];

    reg [RECORD_IDX_W-1:0] out_word_idx_q;
    reg [PAYLOAD_ADDR_W-1:0] out_payload_addr_q;
    reg        out_valid_q;
    reg [31:0] out_data_q;
    reg        out_last_q;

    reg [31:0] rx_packet_cnt_q;
    reg [31:0] accepted_packet_cnt_q;
    reg [31:0] ack_response_cnt_q;
    reg [31:0] nack_response_cnt_q;
    reg [31:0] busy_response_cnt_q;
    reg [31:0] crc_error_cnt_q;
    reg [31:0] header_error_cnt_q;
    reg [31:0] payload_error_cnt_q;
    reg [15:0] last_packet_id_q;

    wire       rx_valid_w, rx_active_w;
    wire [7:0] rx_data_w;
    wire       poll_first_byte_w, poll_response_load_w;
    wire       parser_rx_valid_w;
    wire       tx_ack_valid_w;
    wire [7:0] tx_ack_data_w;
    wire [7:0] poll_response_code_w;
    wire       packet_start_w, payload_start_w, packet_done_w;
    wire       header_error_w, length_error_w;
    wire [15:0] packet_id_w, payload_len_w, payload_index_w;
    wire [7:0] pattern_type_w, payload_data_w;
    wire       payload_valid_w;
    wire       crc_en_w, crc_check_valid_w, crc_error_w;
    wire [7:0] crc_data_w;
    wire [15:0] received_crc_w;
    wire       payload_error_w;
    wire [31:0] byte_error_events_w;
    wire       slot0_available_w, slot1_available_w, free_slot_w;
    wire       alloc_slot_w;
    wire       fifo_full_w;
    wire       commit_success_w;
    wire       packet_bad_w;
    wire       out_fire_w;
    wire       out_pop_packet_w;
    wire [RECORD_WORD_COUNT_W-1:0] payload_word_count_w;
    wire [RECORD_WORD_COUNT_W-1:0] record_words_w;
    wire       capture_payload_in_range_w;
    wire [SLOT_MEM_ADDR_W-1:0] capture_payload_mem_addr_w;
    wire [PAYLOAD_ADDR_W-1:0] out_payload_addr_w;
    wire [SLOT_MEM_ADDR_W-1:0] out_payload_mem_addr_w;
    wire [31:0] out_payload_raw_w;
    wire [31:0] out_payload_data_w;
    wire [31:0] out_payload_mask_w;
    wire [31:0] out_word_data_w;
    wire [31:0] out_header_data_w;
    wire       out_word_last_w;
    wire       out_payload_select_w;
    wire       out_payload_final_word_w;
    wire [1:0] slot_level_w;
    wire [1:0] pop_mask_w;
    wire [1:0] commit_mask_w;
    wire [1:0] slot_valid_after_pop_w;
    wire [1:0] slot_valid_next_w;
    wire [15:0] selected_record_words_w;
    reg        rd_slot_next_r;

    assign poll_first_byte_w = rx_valid_w && (spi_byte_index_q == 2'd0) &&
                               (rx_data_w == POLL_MAGIC);
    assign parser_rx_valid_w = rx_valid_w && !(poll_mode_q || poll_first_byte_w);
    assign poll_response_load_w = poll_mode_q && rx_valid_w &&
                                  (spi_byte_index_q == 2'd1) &&
                                  (rx_data_w == POLL_CMD);
    assign poll_response_code_w = response_valid_q ? response_code_q : RESP_BUSY;
    assign tx_ack_valid_w = poll_response_load_w;
    assign tx_ack_data_w  = poll_response_code_w;

    assign slot0_available_w = !slot_valid_q[0] &&
                               !(capture_packet_q && (capture_slot_q == 1'b0));
    assign slot1_available_w = !slot_valid_q[1] &&
                               !(capture_packet_q && (capture_slot_q == 1'b1));
    assign free_slot_w = slot0_available_w || slot1_available_w;
    assign alloc_slot_w = slot0_available_w &&
                          ((wr_slot_q == 1'b0) || !slot1_available_w) ? 1'b0 : 1'b1;
    assign fifo_full_w = !free_slot_w;

    assign packet_bad_w = header_error_w || length_error_w || crc_error_w;
    assign commit_success_w = packet_done_w && capture_packet_q &&
                              capture_active && !packet_bad_w;

    assign payload_word_count_w =
        {1'b0, payload_len_w[6:2]} +
        {{(RECORD_WORD_COUNT_W-1){1'b0}}, |payload_len_w[1:0]};
    assign record_words_w =
        {{(RECORD_WORD_COUNT_W-3){1'b0}}, 3'd4} + payload_word_count_w;
    assign capture_payload_in_range_w =
        (capture_payload_count_q < MAX_CAPTURE_COUNT);
    assign capture_payload_mem_addr_w =
        (capture_slot_q ? SLOT1_BASE : {SLOT_MEM_ADDR_W{1'b0}}) +
        {{(SLOT_MEM_ADDR_W-PAYLOAD_ADDR_W){1'b0}}, capture_payload_word_q};

    assign out_fire_w = out_enable && out_valid_q && out_ready;
    assign out_pop_packet_w = out_fire_w && out_last_q;
    assign out_payload_addr_w = out_payload_addr_q;
    assign out_payload_mem_addr_w =
        (rd_slot_q ? SLOT1_BASE : {SLOT_MEM_ADDR_W{1'b0}}) +
        {{(SLOT_MEM_ADDR_W-PAYLOAD_ADDR_W){1'b0}}, out_payload_addr_w};
    assign out_payload_raw_w = slot_payload_q[out_payload_mem_addr_w];
    assign out_payload_final_word_w =
        (out_payload_addr_w == slot_last_payload_word_q[rd_slot_q]);
    assign out_payload_mask_w =
        out_payload_final_word_w ? slot_tail_mask_q[rd_slot_q] : 32'hFFFF_FFFF;
    assign out_payload_data_w = out_payload_raw_w & out_payload_mask_w;
    assign selected_record_words_w =
        {{(16-RECORD_WORD_COUNT_W){1'b0}}, slot_record_words_q[rd_slot_q]};
    assign out_word_last_w =
        (out_word_idx_q == (slot_record_words_q[rd_slot_q][RECORD_IDX_W-1:0] - 1'b1));
    assign out_payload_select_w = |out_word_idx_q[RECORD_IDX_W-1:2];
    assign out_header_data_w =
        (out_word_idx_q[1:0] == 2'd0) ? RECORD_MAGIC :
        (out_word_idx_q[1:0] == 2'd1) ?
            {LANE_ID, slot_flags_q[rd_slot_q], slot_packet_id_q[rd_slot_q]} :
        (out_word_idx_q[1:0] == 2'd2) ?
            {slot_payload_len_q[rd_slot_q], selected_record_words_w} :
            {slot_pattern_type_q[rd_slot_q], 8'h00, slot_crc_q[rd_slot_q]};
    assign out_word_data_w =
        out_payload_select_w ? out_payload_data_w : out_header_data_w;

    assign pop_mask_w = out_pop_packet_w ? (2'b01 << rd_slot_q) : 2'b00;
    assign commit_mask_w = commit_success_w ? (2'b01 << capture_slot_q) : 2'b00;
    assign slot_valid_after_pop_w = slot_valid_q & ~pop_mask_w;
    assign slot_valid_next_w = slot_valid_after_pop_w | commit_mask_w;
    assign slot_level_w = {1'b0, slot_valid_q[0]} + {1'b0, slot_valid_q[1]};

    assign out_packet_valid = slot_valid_q[rd_slot_q];
    assign out_packet_words = selected_record_words_w;
    assign out_valid = out_valid_q;
    assign out_data  = out_data_q;
    assign out_last  = out_last_q;

    assign dbg_rx_valid    = rx_valid_w;
    assign dbg_rx_data     = rx_data_w;
    assign dbg_packet_done = packet_done_w;
    assign dbg_ack_valid   = tx_ack_valid_w;
    assign dbg_ack_data    = tx_ack_data_w;

    assign status_value = {8'h00,
                           LANE_ID[3:0],
                           capture_packet_q,
                           payload_error_w,
                           fifo_full_w,
                           capture_slot_q,
                           response_valid_q,
                           slot_valid_q[1],
                           slot_valid_q[0],
                           out_packet_valid,
                           poll_mode_q,
                           crc_error_w,
                           length_error_w,
                           header_error_w,
                           (response_code_q == RESP_BUSY),
                           (response_code_q == RESP_NACK),
                           (response_code_q == RESP_ACK),
                           rx_active_w};
    assign rx_packet_cnt       = rx_packet_cnt_q;
    assign accepted_packet_cnt = accepted_packet_cnt_q;
    assign ack_response_cnt    = ack_response_cnt_q;
    assign nack_response_cnt   = nack_response_cnt_q;
    assign busy_response_cnt   = busy_response_cnt_q;
    assign crc_error_cnt       = crc_error_cnt_q;
    assign header_error_cnt    = header_error_cnt_q;
    assign payload_error_cnt   = payload_error_cnt_q;
    assign fifo_level          = {30'h00000000, slot_level_w};
    assign last_packet_id      = {16'h0000, last_packet_id_q};

    always @* begin
        if (slot_valid_next_w[rd_slot_q]) begin
            rd_slot_next_r = rd_slot_q;
        end else if (slot_valid_next_w[0]) begin
            rd_slot_next_r = 1'b0;
        end else if (slot_valid_next_w[1]) begin
            rd_slot_next_r = 1'b1;
        end else begin
            rd_slot_next_r = rd_slot_q;
        end
    end

    spi_slave_phy u_slave_phy (
        .clk(clk),
        .rst_n(rst_n),
        .spi_cs_n(spi_cs_n),
        .spi_sclk(spi_sclk),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .rx_valid(rx_valid_w),
        .rx_data(rx_data_w),
        .rx_active(rx_active_w),
        .tx_ack_valid(tx_ack_valid_w),
        .tx_ack_data(tx_ack_data_w)
    );

    rx_packet_parser #(.MAX_PAYLOAD_LEN(MAX_PAYLOAD_LEN)) u_parser (
        .clk(clk),
        .rst_n(rst_n),
        .cs_active(rx_active_w),
        .rx_valid(parser_rx_valid_w),
        .rx_data(rx_data_w),
        .packet_start(packet_start_w),
        .payload_start(payload_start_w),
        .packet_done(packet_done_w),
        .header_error(header_error_w),
        .length_error(length_error_w),
        .packet_id(packet_id_w),
        .payload_len(payload_len_w),
        .pattern_type(pattern_type_w),
        .payload_valid(payload_valid_w),
        .payload_data(payload_data_w),
        .payload_index(payload_index_w),
        .crc_en(crc_en_w),
        .crc_data(crc_data_w),
        .crc_check_valid(crc_check_valid_w),
        .received_crc(received_crc_w)
    );

    rx_crc_checker u_crc_checker (
        .clk(clk),
        .rst_n(rst_n),
        .start(packet_start_w),
        .crc_en(crc_en_w),
        .crc_data(crc_data_w),
        .check_valid(crc_check_valid_w),
        .received_crc(received_crc_w),
        .crc_error(crc_error_w),
        .crc_value()
    );

    rx_pattern_checker u_pattern_checker (
        .clk(clk),
        .rst_n(rst_n),
        .start(payload_start_w),
        .packet_id(packet_id_w),
        .payload_len(payload_len_w),
        .pattern_type(pattern_type_w),
        .payload_valid(payload_valid_w),
        .payload_data(payload_data_w),
        .payload_index(payload_index_w),
        .payload_error(payload_error_w),
        .byte_error_events(byte_error_events_w)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            spi_byte_index_q      <= 2'd0;
            poll_mode_q           <= 1'b0;
            capture_packet_q      <= 1'b0;
            capture_slot_q        <= 1'b0;
            wr_slot_q             <= 1'b0;
            rd_slot_q             <= 1'b0;
            response_valid_q      <= 1'b0;
            response_code_q       <= RESP_BUSY;
            capture_payload_word_q <= {PAYLOAD_ADDR_W{1'b0}};
            capture_payload_byte_q <= 2'd0;
            capture_payload_count_q <= {CAPTURE_COUNT_W{1'b0}};
            slot_valid_q          <= {SLOT_COUNT{1'b0}};
            slot_payload_len_q[0] <= 16'h0000;
            slot_payload_len_q[1] <= 16'h0000;
            slot_packet_id_q[0]   <= 16'h0000;
            slot_packet_id_q[1]   <= 16'h0000;
            slot_pattern_type_q[0] <= 8'h00;
            slot_pattern_type_q[1] <= 8'h00;
            slot_crc_q[0]         <= 16'h0000;
            slot_crc_q[1]         <= 16'h0000;
            slot_flags_q[0]       <= 8'h00;
            slot_flags_q[1]       <= 8'h00;
            slot_record_words_q[0] <= {RECORD_WORD_COUNT_W{1'b0}};
            slot_record_words_q[1] <= {RECORD_WORD_COUNT_W{1'b0}};
            slot_last_payload_word_q[0] <= {PAYLOAD_ADDR_W{1'b0}};
            slot_last_payload_word_q[1] <= {PAYLOAD_ADDR_W{1'b0}};
            slot_tail_mask_q[0]   <= 32'hFFFF_FFFF;
            slot_tail_mask_q[1]   <= 32'hFFFF_FFFF;
            out_word_idx_q        <= {RECORD_IDX_W{1'b0}};
            out_payload_addr_q    <= {PAYLOAD_ADDR_W{1'b0}};
            out_valid_q           <= 1'b0;
            out_data_q            <= 32'h0000_0000;
            out_last_q            <= 1'b0;
            rx_packet_cnt_q       <= 32'h0000_0000;
            accepted_packet_cnt_q <= 32'h0000_0000;
            ack_response_cnt_q    <= 32'h0000_0000;
            nack_response_cnt_q   <= 32'h0000_0000;
            busy_response_cnt_q   <= 32'h0000_0000;
            crc_error_cnt_q       <= 32'h0000_0000;
            header_error_cnt_q    <= 32'h0000_0000;
            payload_error_cnt_q   <= 32'h0000_0000;
            last_packet_id_q      <= 16'h0000;
        end else if (clear) begin
            spi_byte_index_q      <= 2'd0;
            poll_mode_q           <= 1'b0;
            capture_packet_q      <= 1'b0;
            capture_slot_q        <= 1'b0;
            wr_slot_q             <= 1'b0;
            rd_slot_q             <= 1'b0;
            response_valid_q      <= 1'b0;
            response_code_q       <= RESP_BUSY;
            capture_payload_word_q <= {PAYLOAD_ADDR_W{1'b0}};
            capture_payload_byte_q <= 2'd0;
            capture_payload_count_q <= {CAPTURE_COUNT_W{1'b0}};
            slot_valid_q          <= {SLOT_COUNT{1'b0}};
            slot_payload_len_q[0] <= 16'h0000;
            slot_payload_len_q[1] <= 16'h0000;
            slot_packet_id_q[0]   <= 16'h0000;
            slot_packet_id_q[1]   <= 16'h0000;
            slot_pattern_type_q[0] <= 8'h00;
            slot_pattern_type_q[1] <= 8'h00;
            slot_crc_q[0]         <= 16'h0000;
            slot_crc_q[1]         <= 16'h0000;
            slot_flags_q[0]       <= 8'h00;
            slot_flags_q[1]       <= 8'h00;
            slot_record_words_q[0] <= {RECORD_WORD_COUNT_W{1'b0}};
            slot_record_words_q[1] <= {RECORD_WORD_COUNT_W{1'b0}};
            slot_last_payload_word_q[0] <= {PAYLOAD_ADDR_W{1'b0}};
            slot_last_payload_word_q[1] <= {PAYLOAD_ADDR_W{1'b0}};
            slot_tail_mask_q[0]   <= 32'hFFFF_FFFF;
            slot_tail_mask_q[1]   <= 32'hFFFF_FFFF;
            out_word_idx_q        <= {RECORD_IDX_W{1'b0}};
            out_payload_addr_q    <= {PAYLOAD_ADDR_W{1'b0}};
            out_valid_q           <= 1'b0;
            out_data_q            <= 32'h0000_0000;
            out_last_q            <= 1'b0;
            rx_packet_cnt_q       <= 32'h0000_0000;
            accepted_packet_cnt_q <= 32'h0000_0000;
            ack_response_cnt_q    <= 32'h0000_0000;
            nack_response_cnt_q   <= 32'h0000_0000;
            busy_response_cnt_q   <= 32'h0000_0000;
            crc_error_cnt_q       <= 32'h0000_0000;
            header_error_cnt_q    <= 32'h0000_0000;
            payload_error_cnt_q   <= 32'h0000_0000;
            last_packet_id_q      <= 16'h0000;
        end else begin
            if (!rx_active_w) begin
                spi_byte_index_q <= 2'd0;
                poll_mode_q      <= 1'b0;
            end else if (rx_valid_w) begin
                if (spi_byte_index_q == 2'd0) begin
                    poll_mode_q <= (rx_data_w == POLL_MAGIC);
                end
                if (spi_byte_index_q != 2'd3) begin
                    spi_byte_index_q <= spi_byte_index_q + 2'd1;
                end
            end

            if (packet_start_w) begin
                capture_packet_q <= capture_active && free_slot_w;
                capture_payload_word_q <= {PAYLOAD_ADDR_W{1'b0}};
                capture_payload_byte_q <= 2'd0;
                capture_payload_count_q <= {CAPTURE_COUNT_W{1'b0}};
                if (capture_active && free_slot_w) begin
                    capture_slot_q <= alloc_slot_w;
                    wr_slot_q      <= !alloc_slot_w;
                end
            end

            if (capture_packet_q && payload_valid_w && capture_payload_in_range_w) begin
                capture_payload_count_q <= capture_payload_count_q + 1'b1;
                if (capture_payload_byte_q == 2'd3) begin
                    capture_payload_byte_q <= 2'd0;
                    capture_payload_word_q <= capture_payload_word_q + 1'b1;
                end else begin
                    capture_payload_byte_q <= capture_payload_byte_q + 1'b1;
                end
            end

            if (packet_done_w) begin
                rx_packet_cnt_q  <= rx_packet_cnt_q + 32'h0000_0001;
                last_packet_id_q <= packet_id_w;
                if (crc_error_w) begin
                    crc_error_cnt_q <= crc_error_cnt_q + 32'h0000_0001;
                end
                if (header_error_w || length_error_w) begin
                    header_error_cnt_q <= header_error_cnt_q + 32'h0000_0001;
                end
                if (payload_error_w) begin
                    payload_error_cnt_q <= payload_error_cnt_q + 32'h0000_0001;
                end

                if (!capture_packet_q || !capture_active) begin
                    response_valid_q <= 1'b1;
                    response_code_q  <= RESP_BUSY;
                end else if (packet_bad_w) begin
                    response_valid_q <= 1'b1;
                    response_code_q  <= RESP_NACK;
                end else begin
                    slot_payload_len_q[capture_slot_q] <= payload_len_w;
                    slot_packet_id_q[capture_slot_q]   <= packet_id_w;
                    slot_pattern_type_q[capture_slot_q] <= pattern_type_w;
                    slot_crc_q[capture_slot_q]         <= received_crc_w;
                    slot_flags_q[capture_slot_q]       <= {4'h0, !payload_error_w, !crc_error_w,
                                                           !(header_error_w || length_error_w),
                                                           1'b1};
                    slot_record_words_q[capture_slot_q] <= record_words_w;
                    slot_last_payload_word_q[capture_slot_q] <=
                        (payload_word_count_w == {RECORD_WORD_COUNT_W{1'b0}}) ?
                        {PAYLOAD_ADDR_W{1'b0}} :
                        (payload_word_count_w[PAYLOAD_ADDR_W-1:0] -
                         {{(PAYLOAD_ADDR_W-1){1'b0}}, 1'b1});
                    case (payload_len_w[1:0])
                        2'd1: slot_tail_mask_q[capture_slot_q] <= 32'hFF00_0000;
                        2'd2: slot_tail_mask_q[capture_slot_q] <= 32'hFFFF_0000;
                        2'd3: slot_tail_mask_q[capture_slot_q] <= 32'hFFFF_FF00;
                        default: slot_tail_mask_q[capture_slot_q] <= 32'hFFFF_FFFF;
                    endcase
                    response_valid_q <= 1'b1;
                    response_code_q  <= RESP_ACK;
                    accepted_packet_cnt_q <= accepted_packet_cnt_q + 32'h0000_0001;
                end
                capture_packet_q <= 1'b0;
            end

            if (poll_response_load_w) begin
                if (poll_response_code_w == RESP_ACK) begin
                    ack_response_cnt_q <= ack_response_cnt_q + 32'h0000_0001;
                end else if (poll_response_code_w == RESP_NACK) begin
                    nack_response_cnt_q <= nack_response_cnt_q + 32'h0000_0001;
                end else begin
                    busy_response_cnt_q <= busy_response_cnt_q + 32'h0000_0001;
                end
            end

            if (out_fire_w) begin
                out_valid_q <= 1'b0;
                out_last_q  <= 1'b0;
                if (!out_last_q) begin
                    out_word_idx_q <= out_word_idx_q + {{(RECORD_IDX_W-1){1'b0}}, 1'b1};
                    if (out_payload_select_w) begin
                        out_payload_addr_q <= out_payload_addr_q + 1'b1;
                    end
                end else begin
                    out_word_idx_q <= {RECORD_IDX_W{1'b0}};
                    out_payload_addr_q <= {PAYLOAD_ADDR_W{1'b0}};
                end
            end

            if (!out_valid_q && out_enable && slot_valid_q[rd_slot_q]) begin
                out_valid_q <= 1'b1;
                out_data_q  <= out_word_data_w;
                out_last_q  <= out_word_last_w;
            end

            if (out_pop_packet_w || commit_success_w) begin
                slot_valid_q <= slot_valid_next_w;
                rd_slot_q    <= rd_slot_next_r;
            end
        end
    end

    // Slot validity, rather than a memory reset, prevents cleared payload data
    // from being observed. Keeping this write port independent of clear avoids
    // a high-fanout control signal on every payload storage enable.
    always @(posedge clk) begin
        if (capture_packet_q && payload_valid_w && capture_payload_in_range_w) begin
            case (capture_payload_byte_q)
                2'd0: slot_payload_q[capture_payload_mem_addr_w][31:24] <= payload_data_w;
                2'd1: slot_payload_q[capture_payload_mem_addr_w][23:16] <= payload_data_w;
                2'd2: slot_payload_q[capture_payload_mem_addr_w][15:8]  <= payload_data_w;
                default: slot_payload_q[capture_payload_mem_addr_w][7:0] <= payload_data_w;
            endcase
        end
    end

endmodule
