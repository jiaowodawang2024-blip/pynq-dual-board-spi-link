//------------------------------------------------------------------------------
// pynq_spi_link_rx_top.v
//
// PYNQ/AXI-Lite wrapper for the CPU-managed RX side of the SPI ARQ link.
// The AXI-Lite slave maps directly to spi_link_rx_top's simplified register
// bus so PYNQ software can decide ACK/NACK/BUSY responses through MMIO.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module pynq_spi_link_rx_top #(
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

    input  wire                                spi_cs_n,
    input  wire                                spi_sclk,
    input  wire                                spi_mosi,
    output wire                                spi_miso,

    output wire                                led_rx_active,
    output wire                                led_packet_pending,
    output wire                                led_response_valid,
    output wire                                led_error_seen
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
    reg                                rd_payload_q;
    reg [7:0]                          rd_payload_addr_q;

    reg                                reg_wr_en_q;
    reg [7:0]                          reg_wr_addr_q;
    reg [31:0]                         reg_wr_data_q;
    reg                                reg_rd_en_q;
    reg [7:0]                          reg_rd_addr_q;
    reg                                payload_hold_valid_q;
    reg [7:0]                          payload_hold_data_q;
    reg                                payload_hold_last_q;

    wire                               aw_accept_w;
    wire                               w_accept_w;
    wire                               wr_have_aw_w;
    wire                               wr_have_w_w;
    wire [C_S_AXI_ADDR_WIDTH-1:0]      wr_addr_w;
    wire [C_S_AXI_DATA_WIDTH-1:0]      wr_data_w;
    wire [31:0]                        core_reg_rd_data_w;
    wire                               rx_payload_valid_w;
    wire [7:0]                         rx_payload_data_w;
    wire                               rx_payload_last_w;
    wire                               dbg_rx_valid_w;
    wire [7:0]                         dbg_rx_data_w;
    wire                               dbg_packet_done_w;
    wire                               dbg_ack_valid_w;
    wire [7:0]                         dbg_ack_data_w;
    wire                               payload_pop_w;
    wire                               rx_payload_ready_w;

    localparam RX_PAYLOAD_STATUS_OFFSET = 8'h80;
    localparam RX_PAYLOAD_DATA_OFFSET   = 8'h84;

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

    assign payload_pop_w      = rd_capture_q && rd_payload_q &&
                                (rd_payload_addr_q == RX_PAYLOAD_DATA_OFFSET) &&
                                payload_hold_valid_q;
    assign rx_payload_ready_w = !payload_hold_valid_q || payload_pop_w;

    assign led_rx_active      = core_reg_rd_data_w[0];
    assign led_packet_pending = core_reg_rd_data_w[5];
    assign led_response_valid = core_reg_rd_data_w[3];
    assign led_error_seen     = core_reg_rd_data_w[10] | core_reg_rd_data_w[11] |
                                core_reg_rd_data_w[12];

    ila_0 u_ila_0 (
        .clk    (S_AXI_ACLK),
        .probe0 (spi_cs_n),
        .probe1 (spi_sclk),
        .probe2 (spi_mosi),
        .probe3 (spi_miso),
        .probe4 (dbg_rx_valid_w),
        .probe5 (dbg_rx_data_w),
        .probe6 (dbg_packet_done_w),
        .probe7 (dbg_ack_valid_w),
        .probe8 (dbg_ack_data_w)
    );

    spi_link_rx_top u_spi_link_rx_top (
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
        .dbg_rx_valid(dbg_rx_valid_w),
        .dbg_rx_data (dbg_rx_data_w),
        .dbg_packet_done(dbg_packet_done_w),
        .dbg_ack_valid(dbg_ack_valid_w),
        .dbg_ack_data (dbg_ack_data_w),
        .rx_payload_data(rx_payload_data_w),
        .rx_payload_valid(rx_payload_valid_w),
        .rx_payload_ready(rx_payload_ready_w),
        .rx_payload_last(rx_payload_last_w)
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
            rd_payload_q  <= 1'b0;
            rd_payload_addr_q <= 8'h00;
            reg_wr_en_q   <= 1'b0;
            reg_wr_addr_q <= 8'h00;
            reg_wr_data_q <= 32'h0000_0000;
            reg_rd_en_q   <= 1'b0;
            reg_rd_addr_q <= 8'h00;
            payload_hold_valid_q <= 1'b0;
            payload_hold_data_q  <= 8'h00;
            payload_hold_last_q  <= 1'b0;
        end else begin
            arready_q   <= 1'b0;
            reg_wr_en_q <= 1'b0;
            reg_rd_en_q <= 1'b0;

            if (rx_payload_valid_w && rx_payload_ready_w) begin
                payload_hold_valid_q <= 1'b1;
                payload_hold_data_q  <= rx_payload_data_w;
                payload_hold_last_q  <= rx_payload_last_w;
            end else if (payload_pop_w) begin
                payload_hold_valid_q <= 1'b0;
                payload_hold_last_q  <= 1'b0;
            end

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
                if (rd_payload_q && (rd_payload_addr_q == RX_PAYLOAD_STATUS_OFFSET)) begin
                    rdata_q <= {30'h00000000, payload_hold_last_q, payload_hold_valid_q};
                end else if (rd_payload_q && (rd_payload_addr_q == RX_PAYLOAD_DATA_OFFSET)) begin
                    rdata_q <= {23'h000000, payload_hold_last_q, payload_hold_data_q};
                end else begin
                    rdata_q <= core_reg_rd_data_w;
                end
                rvalid_q     <= 1'b1;
                rd_capture_q <= 1'b0;
                rd_payload_q <= 1'b0;
            end else if (rd_pending_q) begin
                rd_pending_q <= 1'b0;
                rd_capture_q <= 1'b1;
            end else if (!rvalid_q && S_AXI_ARVALID) begin
                arready_q     <= 1'b1;
                if ((S_AXI_ARADDR[7:0] == RX_PAYLOAD_STATUS_OFFSET) ||
                    (S_AXI_ARADDR[7:0] == RX_PAYLOAD_DATA_OFFSET)) begin
                    rd_payload_q      <= 1'b1;
                    rd_payload_addr_q <= S_AXI_ARADDR[7:0];
                end else begin
                    reg_rd_en_q   <= 1'b1;
                    reg_rd_addr_q <= S_AXI_ARADDR[7:0];
                    rd_payload_q  <= 1'b0;
                end
                rd_pending_q  <= 1'b1;
            end
        end
    end

endmodule
