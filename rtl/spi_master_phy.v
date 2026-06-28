//------------------------------------------------------------------------------
// spi_master_phy.v
//
// Byte-stream SPI master PHY. Mode 0, MSB first. CS_N is held low across a
// frame from the first accepted byte until a byte accepted with tx_last ends.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_master_phy #(
    parameter [15:0] SPI_CLOCK_DIV = 16'd1
) (
    input            clk,
    input            rst_n,
    input            tx_valid,
    output           tx_ready,
    input      [7:0] tx_data,
    input            tx_last,
    output           tx_done,
    output           rx_valid,
    output     [7:0] rx_data,
    output           rx_sample_valid,
    output           rx_sample_bit,
    input     [15:0] clock_div,
    output           cs_n,
    output           sclk,
    output           mosi,
    input            miso
);
    localparam ST_IDLE = 2'd0;
    localparam ST_XFER = 2'd1;
    localparam ST_GAP  = 2'd2;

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

    localparam [15:0] FIXED_DIV = (SPI_CLOCK_DIV == 16'd0) ? 16'd1 : SPI_CLOCK_DIV;
    localparam DIV_CNT_W = (FIXED_DIV <= 16'd1) ? 1 : clog2(FIXED_DIV + 16'd1);

    reg [1:0]  state_q, state_d;
    reg [DIV_CNT_W-1:0] div_cnt_q, div_cnt_d;
    reg [7:0]  tx_shift_q, tx_shift_d;
    reg [7:0]  rx_shift_q, rx_shift_d;
    reg [2:0]  bit_cnt_q, bit_cnt_d;
    reg        last_q, last_d;
    reg        cs_n_q, cs_n_d;
    reg        sclk_q, sclk_d;
    reg        mosi_q, mosi_d;
    reg        tx_done_q, tx_done_d;
    reg        rx_valid_q, rx_valid_d;
    reg [7:0]  rx_data_q, rx_data_d;
    reg        rx_sample_valid_q, rx_sample_valid_d;
    reg        rx_sample_bit_q, rx_sample_bit_d;

    wire        div_tick_w;

    assign div_tick_w  = (div_cnt_q >= FIXED_DIV[DIV_CNT_W-1:0]);
    assign tx_ready    = (state_q == ST_IDLE) || (state_q == ST_GAP);
    assign tx_done     = tx_done_q;
    assign rx_valid    = rx_valid_q;
    assign rx_data     = rx_data_q;
    assign rx_sample_valid = rx_sample_valid_q;
    assign rx_sample_bit   = rx_sample_bit_q;
    assign cs_n        = cs_n_q;
    assign sclk        = sclk_q;
    assign mosi        = mosi_q;

    always @* begin
        state_d    = state_q;
        div_cnt_d  = div_cnt_q;
        tx_shift_d = tx_shift_q;
        rx_shift_d = rx_shift_q;
        bit_cnt_d  = bit_cnt_q;
        last_d     = last_q;
        cs_n_d     = cs_n_q;
        sclk_d     = sclk_q;
        mosi_d     = mosi_q;
        tx_done_d  = 1'b0;
        rx_valid_d = 1'b0;
        rx_data_d  = rx_data_q;
        rx_sample_valid_d = 1'b0;
        rx_sample_bit_d   = rx_sample_bit_q;

        case (state_q)
            ST_IDLE: begin
                div_cnt_d = {DIV_CNT_W{1'b0}};
                cs_n_d    = 1'b1;
                sclk_d    = 1'b0;
                mosi_d    = 1'b0;
                if (tx_valid) begin
                    state_d    = ST_XFER;
                    tx_shift_d = tx_data;
                    rx_shift_d = 8'h00;
                    bit_cnt_d  = 3'd7;
                    last_d     = tx_last;
                    cs_n_d     = 1'b0;
                    mosi_d     = tx_data[7];
                end
            end

            ST_GAP: begin
                div_cnt_d = {DIV_CNT_W{1'b0}};
                sclk_d    = 1'b0;
                if (tx_valid) begin
                    state_d    = ST_XFER;
                    tx_shift_d = tx_data;
                    rx_shift_d = 8'h00;
                    bit_cnt_d  = 3'd7;
                    last_d     = tx_last;
                    mosi_d     = tx_data[7];
                end
            end

            ST_XFER: begin
                if (div_tick_w) begin
                    div_cnt_d = {DIV_CNT_W{1'b0}};
                    if (!sclk_q) begin
                        sclk_d = 1'b1;
                        rx_shift_d[bit_cnt_q] = miso;
                        rx_sample_valid_d = 1'b1;
                        rx_sample_bit_d   = miso;
                    end else begin
                        sclk_d = 1'b0;
                        if (bit_cnt_q == 3'd0) begin
                            tx_done_d  = 1'b1;
                            rx_valid_d = 1'b1;
                            rx_data_d  = rx_shift_d;
                            mosi_d     = 1'b0;
                            if (last_q) begin
                                cs_n_d  = 1'b1;
                                state_d = ST_IDLE;
                            end else begin
                                state_d = ST_GAP;
                            end
                        end else begin
                            bit_cnt_d = bit_cnt_q - 3'd1;
                            mosi_d    = tx_shift_q[bit_cnt_q - 3'd1];
                        end
                    end
                end else begin
                    div_cnt_d = div_cnt_q + 16'h0001;
                end
            end

            default: state_d = ST_IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q    <= ST_IDLE;
            div_cnt_q  <= {DIV_CNT_W{1'b0}};
            tx_shift_q <= 8'h00;
            rx_shift_q <= 8'h00;
            bit_cnt_q  <= 3'd0;
            last_q     <= 1'b0;
            cs_n_q     <= 1'b1;
            sclk_q     <= 1'b0;
            mosi_q     <= 1'b0;
            tx_done_q  <= 1'b0;
            rx_valid_q <= 1'b0;
            rx_data_q  <= 8'h00;
            rx_sample_valid_q <= 1'b0;
            rx_sample_bit_q   <= 1'b0;
        end else begin
            state_q    <= state_d;
            div_cnt_q  <= div_cnt_d;
            tx_shift_q <= tx_shift_d;
            rx_shift_q <= rx_shift_d;
            bit_cnt_q  <= bit_cnt_d;
            last_q     <= last_d;
            cs_n_q     <= cs_n_d;
            sclk_q     <= sclk_d;
            mosi_q     <= mosi_d;
            tx_done_q  <= tx_done_d;
            rx_valid_q <= rx_valid_d;
            rx_data_q  <= rx_data_d;
            rx_sample_valid_q <= rx_sample_valid_d;
            rx_sample_bit_q   <= rx_sample_bit_d;
        end
    end

endmodule
