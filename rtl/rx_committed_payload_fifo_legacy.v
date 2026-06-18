//------------------------------------------------------------------------------
// rx_committed_payload_fifo_legacy.v
//
// Legacy 4096-byte committed payload FIFO for the CPU-managed RX path. This
// block is kept as a reference for restoring committed payload readback later;
// spi_link_rx_top does not instantiate it in the candidate-only workaround.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module rx_committed_payload_fifo_legacy #(
    parameter FIFO_DEPTH = 4096,
    parameter PTR_WIDTH  = 12
) (
    input             clk,
    input             rst_n,
    input             clear,
    input      [7:0]  commit_data,
    input             commit_valid,
    input             commit_last,
    output            commit_ready,
    output     [7:0]  rx_payload_data,
    output            rx_payload_valid,
    input             rx_payload_ready,
    output            rx_payload_last,
    output     [12:0] fifo_level,
    output     [12:0] fifo_space,
    output            full,
    output            empty
);
    localparam [12:0] FIFO_DEPTH_COUNT = 13'd4096;

    reg [7:0]                 fifo_data_q [0:FIFO_DEPTH-1];
    reg                       fifo_last_q [0:FIFO_DEPTH-1];
    reg [PTR_WIDTH-1:0]       wr_ptr_q;
    reg [PTR_WIDTH-1:0]       rd_ptr_q;
    reg [12:0]                fifo_count_q;
    reg [7:0]                 rx_payload_data_q;
    reg                       rx_payload_valid_q;
    reg                       rx_payload_last_q;

    wire                      rx_payload_fire_w;
    wire                      output_load_w;
    wire [12:0]               count_after_load_w;
    wire                      push_w;

    assign rx_payload_fire_w = rx_payload_valid_q && rx_payload_ready;
    assign output_load_w = (!rx_payload_valid_q || rx_payload_ready) &&
                           (fifo_count_q != 13'd0);
    assign count_after_load_w = fifo_count_q - (output_load_w ? 13'd1 : 13'd0);
    assign push_w = commit_valid && (count_after_load_w < FIFO_DEPTH_COUNT);

    assign commit_ready = (count_after_load_w < FIFO_DEPTH_COUNT);
    assign rx_payload_data = rx_payload_data_q;
    assign rx_payload_valid = rx_payload_valid_q;
    assign rx_payload_last = rx_payload_last_q;
    assign fifo_level = fifo_count_q;
    assign fifo_space = FIFO_DEPTH_COUNT - fifo_count_q;
    assign full = (fifo_count_q == FIFO_DEPTH_COUNT);
    assign empty = (fifo_count_q == 13'd0) && !rx_payload_valid_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr_q <= {PTR_WIDTH{1'b0}};
            rd_ptr_q <= {PTR_WIDTH{1'b0}};
            fifo_count_q <= 13'h0000;
            rx_payload_data_q <= 8'h00;
            rx_payload_valid_q <= 1'b0;
            rx_payload_last_q <= 1'b0;
        end else if (clear) begin
            wr_ptr_q <= {PTR_WIDTH{1'b0}};
            rd_ptr_q <= {PTR_WIDTH{1'b0}};
            fifo_count_q <= 13'h0000;
            rx_payload_data_q <= 8'h00;
            rx_payload_valid_q <= 1'b0;
            rx_payload_last_q <= 1'b0;
        end else begin
            if (output_load_w) begin
                rx_payload_data_q <= fifo_data_q[rd_ptr_q];
                rx_payload_last_q <= fifo_last_q[rd_ptr_q];
                rx_payload_valid_q <= 1'b1;
                rd_ptr_q <= rd_ptr_q + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
            end else if (rx_payload_fire_w) begin
                rx_payload_valid_q <= 1'b0;
            end

            if (push_w) begin
                fifo_data_q[wr_ptr_q] <= commit_data;
                fifo_last_q[wr_ptr_q] <= commit_last;
                wr_ptr_q <= wr_ptr_q + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
            end

            fifo_count_q <= fifo_count_q -
                            (output_load_w ? 13'd1 : 13'd0) +
                            (push_w ? 13'd1 : 13'd0);
        end
    end
endmodule
