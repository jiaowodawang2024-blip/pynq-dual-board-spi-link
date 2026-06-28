//------------------------------------------------------------------------------
// sync_sdp_byte_ram.v
//
// Common-clock, simple-dual-port byte RAM. The read address is sampled when
// rd_en is asserted and rd_data updates on that clock edge. There is no
// memory reset: callers reset only their protocol and pointer state.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module sync_sdp_byte_ram #(
    parameter ADDR_WIDTH = 10
) (
    input                  clk,
    input                  wr_en,
    input  [ADDR_WIDTH-1:0] wr_addr,
    input  [7:0]           wr_data,
    input                  rd_en,
    input  [ADDR_WIDTH-1:0] rd_addr,
    output reg [7:0]       rd_data
);
    localparam DEPTH = (1 << ADDR_WIDTH);

    (* ram_style = "block" *) reg [7:0] mem [0:DEPTH-1];

    always @(posedge clk) begin
        if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
        if (rd_en) begin
            rd_data <= mem[rd_addr];
        end
    end
endmodule
