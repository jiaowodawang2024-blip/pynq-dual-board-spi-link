//------------------------------------------------------------------------------
// fpga_rx_board_top.v
//
// Board-validation wrapper for FPGA-B. Instantiates Vivado VIO/ILA IP and
// spi_link_rx_top. VIO drives the simplified register bus, while ILA captures
// board-level SPI pins and RX internal byte/ACK events during bring-up.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module fpga_rx_board_top (
    input  wire clk,
    input  wire rst_n,

    input  wire spi_cs_n,
    input  wire spi_sclk,
    input  wire spi_mosi,
    output wire spi_miso,

    output wire led_rx_active,
    output wire led_last_ack_ok,
    output wire led_last_nack,
    output wire led_error_seen
);

    wire        reg_wr_en;
    wire [7:0]  reg_wr_addr;
    wire [31:0] reg_wr_data;
    wire        reg_rd_en;
    wire [7:0]  reg_rd_addr;
    wire [31:0] reg_rd_data;

    wire [31:0] dbg_reg_rd_data;
    wire        dbg_reg_wr_en;
    wire [7:0]  dbg_reg_wr_addr;
    wire [31:0] dbg_reg_wr_data;
    wire        dbg_reg_rd_en;
    wire [7:0]  dbg_reg_rd_addr;
    wire        dbg_spi_cs_n;
    wire        dbg_spi_sclk;
    wire        dbg_spi_mosi;
    wire        dbg_spi_miso;
    wire        dbg_rx_valid;
    wire [7:0]  dbg_rx_data;
    wire        dbg_packet_done;
    wire        dbg_ack_valid;
    wire [7:0]  dbg_ack_data;
    wire [7:0]  rx_payload_data;
    wire        rx_payload_valid;
    wire        rx_payload_last;

    assign dbg_reg_rd_data = reg_rd_data;
    assign dbg_reg_wr_en   = reg_wr_en;
    assign dbg_reg_wr_addr = reg_wr_addr;
    assign dbg_reg_wr_data = reg_wr_data;
    assign dbg_reg_rd_en   = reg_rd_en;
    assign dbg_reg_rd_addr = reg_rd_addr;
    assign dbg_spi_cs_n    = spi_cs_n;
    assign dbg_spi_sclk    = spi_sclk;
    assign dbg_spi_mosi    = spi_mosi;
    assign dbg_spi_miso    = spi_miso;

    assign led_rx_active   = reg_rd_data[0];
    assign led_last_ack_ok = reg_rd_data[1];
    assign led_last_nack   = reg_rd_data[2];
    assign led_error_seen  = reg_rd_data[3];

    vio_0 u_vio_0 (
        .clk        (clk),
        .probe_in0  (reg_rd_data),
        .probe_out0 (reg_wr_en),
        .probe_out1 (reg_wr_addr),
        .probe_out2 (reg_wr_data),
        .probe_out3 (reg_rd_en),
        .probe_out4 (reg_rd_addr)
    );

    ila_0 u_ila_0 (
        .clk    (clk),
        .probe0 (spi_cs_n),
        .probe1 (spi_sclk),
        .probe2 (spi_mosi),
        .probe3 (spi_miso),
        .probe4 (dbg_rx_valid),
        .probe5 (dbg_rx_data),
        .probe6 (dbg_packet_done),
        .probe7 (dbg_ack_valid),
        .probe8 (dbg_ack_data)
    );

    spi_link_rx_top u_spi_link_rx_top (
        .clk         (clk),
        .rst_n       (rst_n),
        .reg_wr_en   (reg_wr_en),
        .reg_wr_addr (reg_wr_addr),
        .reg_wr_data (reg_wr_data),
        .reg_rd_en   (reg_rd_en),
        .reg_rd_addr (reg_rd_addr),
        .reg_rd_data (reg_rd_data),
        .spi_cs_n    (spi_cs_n),
        .spi_sclk    (spi_sclk),
        .spi_mosi    (spi_mosi),
        .spi_miso    (spi_miso),
        .dbg_rx_valid(dbg_rx_valid),
        .dbg_rx_data (dbg_rx_data),
        .dbg_packet_done(dbg_packet_done),
        .dbg_ack_valid(dbg_ack_valid),
        .dbg_ack_data (dbg_ack_data),
        .rx_payload_data(rx_payload_data),
        .rx_payload_valid(rx_payload_valid),
        .rx_payload_ready(1'b1),
        .rx_payload_last(rx_payload_last)
    );

endmodule
