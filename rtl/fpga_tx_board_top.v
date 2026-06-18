//------------------------------------------------------------------------------
// fpga_tx_board_top.v
//
// Board-validation wrapper for FPGA-A. Instantiates Vivado VIO/ILA IP and
// spi_link_tx_top. VIO drives the simplified register bus, while ILA captures
// board-level SPI pins and TX status during bring-up.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module fpga_tx_board_top (
    input  wire clk,
    input  wire rst_n,

    output wire spi_cs_n,
    output wire spi_sclk,
    output wire spi_mosi,
    input  wire spi_miso,

    output wire led_busy,
    output wire led_done,
    output wire led_error,
    output wire led_waiting_ack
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
    wire [31:0] core_debug_status;
    wire        tx_payload_ready;
    wire        tx_payload_active;
    reg  [7:0]  tx_payload_byte_q;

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

    assign led_busy        = core_debug_status[0];
    assign led_done        = core_debug_status[1];
    assign led_error       = core_debug_status[2];
    assign led_waiting_ack = core_debug_status[3];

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
        .probe4 (core_debug_status[0]),
        .probe5 (core_debug_status[7:0]),
        .probe6 (dbg_reg_wr_en),
        .probe7 (dbg_reg_rd_en),
        .probe8 (core_debug_status[15:8])
    );

    spi_link_tx_top u_spi_link_tx_top (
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
        .tx_payload_data(tx_payload_byte_q),
        .tx_payload_valid(1'b1),
        .tx_payload_ready(tx_payload_ready),
        .tx_payload_active(tx_payload_active),
        .debug_status(core_debug_status)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_payload_byte_q <= 8'h00;
        end else if (tx_payload_ready) begin
            tx_payload_byte_q <= tx_payload_byte_q + 8'h01;
        end
    end

endmodule
