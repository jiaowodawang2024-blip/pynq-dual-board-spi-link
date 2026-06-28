//------------------------------------------------------------------------------
// pynq_spi_link_tx_top.v
//
// PYNQ/AXI-Lite wrapper for the two-FPGA SPI link TX demo.
// The AXI-Lite slave maps directly to the FIFO-only TX timing variant's
// simplified register bus so PYNQ Python can control the TX test through MMIO.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module pynq_spi_link_tx_top #(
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

    output wire                                spi_cs_n,
    output wire                                spi_sclk,
    output wire                                spi_mosi,
    input  wire                                spi_miso,

    output wire                                led_busy,
    output wire                                led_done,
    output wire                                led_error,
    output wire                                led_waiting_ack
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
    reg [7:0]                          tx_payload_byte_q;

    wire                               aw_accept_w;
    wire                               w_accept_w;
    wire                               wr_have_aw_w;
    wire                               wr_have_w_w;
    wire [C_S_AXI_ADDR_WIDTH-1:0]      wr_addr_w;
    wire [C_S_AXI_DATA_WIDTH-1:0]      wr_data_w;
    wire [31:0]                        core_reg_rd_data_w;
    wire [31:0]                        core_debug_status_w;
    wire                               tx_payload_ready_w;
    wire                               tx_payload_active_w;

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

    assign led_busy        = core_debug_status_w[0];
    assign led_done        = core_debug_status_w[1];
    assign led_error       = core_debug_status_w[2];
    assign led_waiting_ack = core_debug_status_w[3];

`ifdef TX_WRAPPER_ILA
    ila_0 u_ila_0 (
        .clk    (S_AXI_ACLK),
        .probe0 (spi_cs_n),
        .probe1 (spi_sclk),
        .probe2 (spi_mosi),
        .probe3 (spi_miso),
        .probe4 (core_debug_status_w[0]),
        .probe5 (core_debug_status_w[7:0]),
        .probe6 (reg_wr_en_q),
        .probe7 (reg_rd_en_q),
        .probe8 (core_debug_status_w[15:8])
    );
`endif

    spi_link_tx_fifo_auto_top u_spi_link_tx_fifo_auto_top (
        .clk         (S_AXI_ACLK),
        .rst_n       (S_AXI_ARESETN),
        .reg_wr_en   (reg_wr_en_q),
        .reg_wr_addr (reg_wr_addr_q),
        .reg_wr_data (reg_wr_data_q),
        .reg_rd_en   (reg_rd_en_q),
        .reg_rd_addr (reg_rd_addr_q),
        .reg_rd_data (core_reg_rd_data_w),
        .spi_cs_n    (spi_cs_n),
        .spi_sclk    (spi_sclk),
        .spi_mosi    (spi_mosi),
        .spi_miso    (spi_miso),
        .tx_payload_data(tx_payload_byte_q),
        .tx_payload_valid(1'b1),
        .tx_payload_ready(tx_payload_ready_w),
        .tx_payload_active(tx_payload_active_w),
        .debug_status(core_debug_status_w)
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
            tx_payload_byte_q <= 8'h00;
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

            if (tx_payload_ready_w) begin
                tx_payload_byte_q <= tx_payload_byte_q + 8'h01;
            end
        end
    end

endmodule
