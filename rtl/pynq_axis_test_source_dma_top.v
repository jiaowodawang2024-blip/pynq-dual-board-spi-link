//------------------------------------------------------------------------------
// pynq_axis_test_source_dma_top.v
//
// Diagnostic PYNQ wrapper used to isolate AXI DMA S2MM timing.  It keeps the
// same AXI-Lite, AXI-Stream, SPI, and LED port shape as the dual RX DMA wrapper,
// but replaces the RX parser/arbiter RTL with a constant one-word AXIS source.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module pynq_axis_test_source_dma_top #(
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
    reg                                source_enable_q;

    wire                               aw_accept_w;
    wire                               w_accept_w;
    wire                               wr_have_aw_w;
    wire                               wr_have_w_w;
    wire [C_S_AXI_ADDR_WIDTH-1:0]      wr_addr_w;
    wire [C_S_AXI_DATA_WIDTH-1:0]      wr_data_w;

    assign aw_accept_w  = S_AXI_AWVALID && S_AXI_AWREADY;
    assign w_accept_w   = S_AXI_WVALID && S_AXI_WREADY;
    assign wr_have_aw_w = aw_seen_q || aw_accept_w;
    assign wr_have_w_w  = w_seen_q || w_accept_w;
    assign wr_addr_w    = aw_accept_w ? S_AXI_AWADDR : awaddr_q;
    assign wr_data_w    = w_accept_w ? S_AXI_WDATA : wdata_q;

    assign S_AXI_AWREADY = !bvalid_q && !aw_seen_q;
    assign S_AXI_WREADY  = !bvalid_q && !w_seen_q;
    assign S_AXI_BRESP   = 2'b00;
    assign S_AXI_BVALID  = bvalid_q;
    assign S_AXI_ARREADY = arready_q;
    assign S_AXI_RDATA   = rdata_q;
    assign S_AXI_RRESP   = 2'b00;
    assign S_AXI_RVALID  = rvalid_q;

    assign M_AXIS_TDATA  = 32'hA5A5_0001;
    assign M_AXIS_TKEEP  = 4'hF;
    assign M_AXIS_TVALID = source_enable_q;
    assign M_AXIS_TLAST  = 1'b1;

    assign spi0_miso = 1'b0;
    assign spi1_miso = 1'b0;

    assign led_capture_active = source_enable_q;
    assign led_capture_done   = M_AXIS_TREADY;
    assign led_lane0_active   = source_enable_q;
    assign led_lane1_active   = M_AXIS_TREADY;

    always @(posedge S_AXI_ACLK or negedge S_AXI_ARESETN) begin
        if (!S_AXI_ARESETN) begin
            aw_seen_q       <= 1'b0;
            w_seen_q        <= 1'b0;
            awaddr_q        <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            wdata_q         <= {C_S_AXI_DATA_WIDTH{1'b0}};
            bvalid_q        <= 1'b0;
            arready_q       <= 1'b0;
            rvalid_q        <= 1'b0;
            rdata_q         <= {C_S_AXI_DATA_WIDTH{1'b0}};
            source_enable_q <= 1'b1;
        end else begin
            arready_q <= 1'b0;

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
                    if (wr_addr_w[7:0] == 8'h00) begin
                        source_enable_q <= wr_data_w[0];
                    end
                    aw_seen_q <= 1'b0;
                    w_seen_q  <= 1'b0;
                    bvalid_q  <= 1'b1;
                end
            end

            if (rvalid_q && S_AXI_RREADY) begin
                rvalid_q <= 1'b0;
            end

            if (!rvalid_q && S_AXI_ARVALID) begin
                arready_q <= 1'b1;
                rvalid_q  <= 1'b1;
                case (S_AXI_ARADDR[7:0])
                    8'h00: rdata_q <= {30'd0, M_AXIS_TREADY, source_enable_q};
                    8'h04: rdata_q <= M_AXIS_TDATA;
                    default: rdata_q <= 32'h0000_0000;
                endcase
            end
        end
    end

    wire unused_inputs_w = ^{S_AXI_AWPROT, S_AXI_WSTRB, S_AXI_ARPROT,
                             spi0_cs_n, spi0_sclk, spi0_mosi,
                             spi1_cs_n, spi1_sclk, spi1_mosi};

endmodule
