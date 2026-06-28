//------------------------------------------------------------------------------
// spi_slave_phy.v
//
// SPI mode-0 slave byte PHY. Samples MOSI on SCLK rising edges and updates MISO
// on falling edges while CS_N is low.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module spi_slave_phy (
    input            clk,
    input            rst_n,
    input            spi_cs_n,
    input            spi_sclk,
    input            spi_mosi,
    output           spi_miso,
    output           rx_valid,
    output     [7:0] rx_data,
    output           rx_active,
    input            tx_ack_valid,
    input      [7:0] tx_ack_data
);
    reg cs_q1, cs_q2;
    reg sclk_q1, sclk_q2;
    reg mosi_q1, mosi_q2;
    reg [7:0] rx_shift_q;
    reg [7:0] tx_shift_q;
    reg [2:0] bit_cnt_q;
    reg       miso_q;
    reg       rx_valid_q;
    reg [7:0] rx_data_q;

    wire cs_active_w;
    wire cs_fall_w;
    wire cs_rise_w;
    wire sclk_rise_w;
    wire sclk_fall_w;
    wire [7:0] rx_next_w;

    assign cs_active_w = !cs_q2;
    assign cs_fall_w   = cs_q2 && !cs_q1;
    assign cs_rise_w   = !cs_q2 && cs_q1;
    assign sclk_rise_w = !sclk_q2 && sclk_q1;
    assign sclk_fall_w = sclk_q2 && !sclk_q1;
    assign rx_next_w   = {rx_shift_q[6:0], mosi_q2};
    assign spi_miso    = miso_q;
    assign rx_valid    = rx_valid_q;
    assign rx_data     = rx_data_q;
    assign rx_active   = cs_active_w;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cs_q1      <= 1'b1;
            cs_q2      <= 1'b1;
            sclk_q1    <= 1'b0;
            sclk_q2    <= 1'b0;
            mosi_q1    <= 1'b0;
            mosi_q2    <= 1'b0;
            rx_shift_q <= 8'h00;
            tx_shift_q <= 8'h00;
            bit_cnt_q  <= 3'd7;
            miso_q     <= 1'b0;
            rx_valid_q <= 1'b0;
            rx_data_q  <= 8'h00;
        end else begin
            cs_q1      <= spi_cs_n;
            cs_q2      <= cs_q1;
            sclk_q1    <= spi_sclk;
            sclk_q2    <= sclk_q1;
            mosi_q1    <= spi_mosi;
            mosi_q2    <= mosi_q1;
            rx_valid_q <= 1'b0;

            if (tx_ack_valid) begin
                tx_shift_q <= tx_ack_data;
                miso_q     <= tx_ack_data[7];
            end

            if (cs_fall_w) begin
                bit_cnt_q  <= 3'd7;
                rx_shift_q <= 8'h00;
                if (!tx_ack_valid) begin
                    tx_shift_q <= 8'h00;
                    miso_q     <= 1'b0;
                end
            end else if (cs_rise_w) begin
                bit_cnt_q <= 3'd7;
                miso_q    <= 1'b0;
            end else if (cs_active_w) begin
                if (sclk_rise_w) begin
                    rx_shift_q <= rx_next_w;
                    if (bit_cnt_q == 3'd0) begin
                        rx_data_q  <= rx_next_w;
                        rx_valid_q <= 1'b1;
                        bit_cnt_q  <= 3'd7;
                    end else begin
                        bit_cnt_q <= bit_cnt_q - 3'd1;
                    end
                end
                if (sclk_fall_w) begin
                    if (bit_cnt_q != 3'd7) begin
                        tx_shift_q <= {tx_shift_q[6:0], 1'b0};
                        miso_q     <= tx_shift_q[6];
                    end
                end
            end
        end
    end

endmodule
