//------------------------------------------------------------------------------
// pynq_spi_link_rx_dual_dma_top.v
//
// PYNQ wrapper for dual-SPI RX capture. AXI-Lite controls the dual RX core and
// a 32-bit AXI-Stream master feeds AXI DMA S2MM in the Vivado block design.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module pynq_spi_link_rx_dual_dma_top #(
    parameter C_S_AXI_ADDR_WIDTH = 8,
    parameter C_S_AXI_DATA_WIDTH = 32
) (
    input  wire                                S_AXI_ACLK,
    input  wire                                S_AXI_ARESETN,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]       S_AXI_AWADDR,
    input  wire [2:0]                          S_AXI_AWPROT,
    input  wire                                S_AXI_AWVALID,
    output wire                                S_AXI_AWREADY,

    input  wire [C_S_AXI_DATA_WIDTH-1:0]       S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0]   S_AXI_WSTRB,
    input  wire                                S_AXI_WVALID,
    output wire                                S_AXI_WREADY,

    output wire [1:0]                          S_AXI_BRESP,
    output wire                                S_AXI_BVALID,
    input  wire                                S_AXI_BREADY,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]       S_AXI_ARADDR,
    input  wire [2:0]                          S_AXI_ARPROT,
    input  wire                                S_AXI_ARVALID,
    output wire                                S_AXI_ARREADY,

    output wire [C_S_AXI_DATA_WIDTH-1:0]       S_AXI_RDATA,
    output wire [1:0]                          S_AXI_RRESP,
    output wire                                S_AXI_RVALID,
    input  wire                                S_AXI_RREADY,

    output wire [31:0]                         M_AXIS_TDATA,
    output wire [3:0]                          M_AXIS_TKEEP,
    output wire                                M_AXIS_TVALID,
    input  wire                                M_AXIS_TREADY,
    output wire                                M_AXIS_TLAST,

    input  wire                                spi0_cs_n,
    input  wire                                spi0_sclk,
    input  wire                                spi0_mosi,
    output wire                                spi0_miso,
    input  wire                                spi1_cs_n,
    input  wire                                spi1_sclk,
    input  wire                                spi1_mosi,
    output wire                                spi1_miso,

    output wire                                led_capture_active,
    output wire                                led_capture_done,
    output wire                                led_lane0_active,
    output wire                                led_lane1_active
);

    reg                                aw_seen_q;
    reg                                w_seen_q;
    reg [C_S_AXI_ADDR_WIDTH-1:0]       awaddr_q;
    reg [C_S_AXI_DATA_WIDTH-1:0]       wdata_q;
    reg                                bvalid_q;
    reg                                arready_q;
    reg                                rvalid_q;
    reg [C_S_AXI_DATA_WIDTH-1:0]       rdata_q;
    reg                                rd_pending_q;
    reg                                rd_capture_q;

    reg                                reg_wr_en_q;
    reg [7:0]                          reg_wr_addr_q;
    reg [31:0]                         reg_wr_data_q;
    reg                                reg_rd_en_q;
    reg [7:0]                          reg_rd_addr_q;

    wire                               aw_accept_w;
    wire                               w_accept_w;
    wire                               wr_have_aw_w;
    wire                               wr_have_w_w;
    wire [C_S_AXI_ADDR_WIDTH-1:0]      wr_addr_w;
    wire [C_S_AXI_DATA_WIDTH-1:0]      wr_data_w;
    wire [31:0]                        core_reg_rd_data_w;
    wire                               dbg0_rx_valid_w;
    wire [7:0]                         dbg0_rx_data_w;
    wire                               dbg0_packet_done_w;
    wire                               dbg0_ack_valid_w;
    wire [7:0]                         dbg0_ack_data_w;
    wire                               dbg1_rx_valid_w;
    wire [7:0]                         dbg1_rx_data_w;
    wire                               dbg1_packet_done_w;
    wire                               dbg1_ack_valid_w;
    wire [7:0]                         dbg1_ack_data_w;
    wire                               capture_active_status_w;
    wire                               capture_done_status_w;
    wire                               lane0_active_status_w;
    wire                               lane1_active_status_w;

    assign aw_accept_w   = S_AXI_AWVALID && S_AXI_AWREADY;
    assign w_accept_w    = S_AXI_WVALID && S_AXI_WREADY;
    assign wr_have_aw_w  = aw_seen_q || aw_accept_w;
    assign wr_have_w_w   = w_seen_q || w_accept_w;
    assign wr_addr_w     = aw_accept_w ? S_AXI_AWADDR : awaddr_q;
    assign wr_data_w     = w_accept_w ? S_AXI_WDATA : wdata_q;

    assign S_AXI_AWREADY = !bvalid_q && !aw_seen_q;
    assign S_AXI_WREADY  = !bvalid_q && !w_seen_q;
    assign S_AXI_BRESP   = 2'b00;
    assign S_AXI_BVALID  = bvalid_q;
    assign S_AXI_ARREADY = arready_q;
    assign S_AXI_RDATA   = rdata_q;
    assign S_AXI_RRESP   = 2'b00;
    assign S_AXI_RVALID  = rvalid_q;

    assign led_capture_active = capture_active_status_w;
    assign led_capture_done   = capture_done_status_w;
    assign led_lane0_active   = lane0_active_status_w | dbg0_rx_valid_w |
                                dbg0_packet_done_w | dbg0_ack_valid_w;
    assign led_lane1_active   = lane1_active_status_w | dbg1_rx_valid_w |
                                dbg1_packet_done_w | dbg1_ack_valid_w;

    spi_link_rx_dual_top u_spi_link_rx_dual_top (
        .clk(S_AXI_ACLK),
        .rst_n(S_AXI_ARESETN),
        .reg_wr_en(reg_wr_en_q),
        .reg_wr_addr(reg_wr_addr_q),
        .reg_wr_data(reg_wr_data_q),
        .reg_rd_en(reg_rd_en_q),
        .reg_rd_addr(reg_rd_addr_q),
        .reg_rd_data(core_reg_rd_data_w),
        .spi0_cs_n(spi0_cs_n),
        .spi0_sclk(spi0_sclk),
        .spi0_mosi(spi0_mosi),
        .spi0_miso(spi0_miso),
        .spi1_cs_n(spi1_cs_n),
        .spi1_sclk(spi1_sclk),
        .spi1_mosi(spi1_mosi),
        .spi1_miso(spi1_miso),
        .m_axis_tvalid(M_AXIS_TVALID),
        .m_axis_tready(M_AXIS_TREADY),
        .m_axis_tdata(M_AXIS_TDATA),
        .m_axis_tkeep(M_AXIS_TKEEP),
        .m_axis_tlast(M_AXIS_TLAST),
        .dbg0_rx_valid(dbg0_rx_valid_w),
        .dbg0_rx_data(dbg0_rx_data_w),
        .dbg0_packet_done(dbg0_packet_done_w),
        .dbg0_ack_valid(dbg0_ack_valid_w),
        .dbg0_ack_data(dbg0_ack_data_w),
        .dbg1_rx_valid(dbg1_rx_valid_w),
        .dbg1_rx_data(dbg1_rx_data_w),
        .dbg1_packet_done(dbg1_packet_done_w),
        .dbg1_ack_valid(dbg1_ack_valid_w),
        .dbg1_ack_data(dbg1_ack_data_w),
        .capture_active_status(capture_active_status_w),
        .capture_done_status(capture_done_status_w),
        .lane0_active_status(lane0_active_status_w),
        .lane1_active_status(lane1_active_status_w)
    );

    always @(posedge S_AXI_ACLK or negedge S_AXI_ARESETN) begin
        if (!S_AXI_ARESETN) begin
            aw_seen_q     <= 1'b0;
            w_seen_q      <= 1'b0;
            awaddr_q      <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            wdata_q       <= {C_S_AXI_DATA_WIDTH{1'b0}};
            bvalid_q      <= 1'b0;
            arready_q     <= 1'b0;
            rvalid_q      <= 1'b0;
            rdata_q       <= {C_S_AXI_DATA_WIDTH{1'b0}};
            rd_pending_q  <= 1'b0;
            rd_capture_q  <= 1'b0;
            reg_wr_en_q   <= 1'b0;
            reg_wr_addr_q <= 8'h00;
            reg_wr_data_q <= 32'h0000_0000;
            reg_rd_en_q   <= 1'b0;
            reg_rd_addr_q <= 8'h00;
        end else begin
            arready_q   <= 1'b0;
            reg_wr_en_q <= 1'b0;
            reg_rd_en_q <= 1'b0;

            if (bvalid_q && S_AXI_BREADY) begin
                bvalid_q <= 1'b0;
            end

            if (!bvalid_q) begin
                if (aw_accept_w) begin
                    aw_seen_q <= 1'b1;
                    awaddr_q  <= S_AXI_AWADDR;
                end
                if (w_accept_w) begin
                    w_seen_q <= 1'b1;
                    wdata_q  <= S_AXI_WDATA;
                end
                if (wr_have_aw_w && wr_have_w_w) begin
                    reg_wr_en_q   <= 1'b1;
                    reg_wr_addr_q <= wr_addr_w[7:0];
                    reg_wr_data_q <= wr_data_w[31:0];
                    aw_seen_q     <= 1'b0;
                    w_seen_q      <= 1'b0;
                    bvalid_q      <= 1'b1;
                end
            end

            if (rvalid_q && S_AXI_RREADY) begin
                rvalid_q <= 1'b0;
            end

            if (rd_capture_q) begin
                rdata_q      <= core_reg_rd_data_w;
                rvalid_q     <= 1'b1;
                rd_capture_q <= 1'b0;
            end else if (rd_pending_q) begin
                rd_pending_q <= 1'b0;
                rd_capture_q <= 1'b1;
            end else if (!rvalid_q && S_AXI_ARVALID) begin
                arready_q     <= 1'b1;
                reg_rd_en_q   <= 1'b1;
                reg_rd_addr_q <= S_AXI_ARADDR[7:0];
                rd_pending_q  <= 1'b1;
            end
        end
    end

endmodule
