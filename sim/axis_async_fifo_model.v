//------------------------------------------------------------------------------
// axis_async_fifo_model.v
//
// Simulation-only AXI-Stream clock-domain crossing model. It uses independent
// binary/Gray read and write pointers with two-flop pointer synchronization.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module axis_async_fifo_model #(
    parameter DATA_W = 32,
    parameter KEEP_W = 4,
    parameter DEPTH  = 16
) (
    input                  s_axis_aclk,
    input                  s_axis_aresetn,
    input                  s_axis_tvalid,
    output                 s_axis_tready,
    input      [DATA_W-1:0] s_axis_tdata,
    input      [KEEP_W-1:0] s_axis_tkeep,
    input                  s_axis_tlast,

    input                  m_axis_aclk,
    input                  m_axis_aresetn,
    output                 m_axis_tvalid,
    input                  m_axis_tready,
    output     [DATA_W-1:0] m_axis_tdata,
    output     [KEEP_W-1:0] m_axis_tkeep,
    output                 m_axis_tlast,

    output                 overflow,
    output                 underflow,
    output                 error
);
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

    localparam ADDR_W = clog2(DEPTH);
    localparam PTR_W  = ADDR_W + 1;

    reg [DATA_W-1:0] data_mem [0:DEPTH-1];
    reg [KEEP_W-1:0] keep_mem [0:DEPTH-1];
    reg              last_mem [0:DEPTH-1];

    reg [PTR_W-1:0] wbin_q, wgray_q;
    reg [PTR_W-1:0] rbin_q, rgray_q;
    reg [PTR_W-1:0] rgray_sync1_q, rgray_sync2_q;
    reg [PTR_W-1:0] wgray_sync1_q, wgray_sync2_q;
    reg             overflow_q, underflow_q;

    wire [PTR_W-1:0] wbin_plus1_w;
    wire [PTR_W-1:0] wbin_next_w;
    wire [PTR_W-1:0] wgray_plus1_w;
    wire [PTR_W-1:0] wgray_next_w;
    wire [PTR_W-1:0] rbin_next_w;
    wire [PTR_W-1:0] rgray_next_w;
    wire             full_w;
    wire             empty_w;
    wire             write_fire_w;
    wire             read_fire_w;

    assign wbin_plus1_w = wbin_q + {{(PTR_W-1){1'b0}}, 1'b1};
    assign wbin_next_w  = wbin_q + {{(PTR_W-1){1'b0}}, write_fire_w};
    assign wgray_plus1_w = (wbin_plus1_w >> 1) ^ wbin_plus1_w;
    assign wgray_next_w = (wbin_next_w >> 1) ^ wbin_next_w;
    assign rbin_next_w  = rbin_q + {{(PTR_W-1){1'b0}}, read_fire_w};
    assign rgray_next_w = (rbin_next_w >> 1) ^ rbin_next_w;

    assign full_w = (wgray_plus1_w == {~rgray_sync2_q[PTR_W-1:PTR_W-2],
                                       rgray_sync2_q[PTR_W-3:0]});
    assign empty_w = (rgray_q == wgray_sync2_q);

    assign s_axis_tready = !full_w;
    assign m_axis_tvalid = !empty_w;
    assign m_axis_tdata  = data_mem[rbin_q[ADDR_W-1:0]];
    assign m_axis_tkeep  = keep_mem[rbin_q[ADDR_W-1:0]];
    assign m_axis_tlast  = last_mem[rbin_q[ADDR_W-1:0]];

    assign write_fire_w = s_axis_tvalid && s_axis_tready;
    assign read_fire_w  = m_axis_tvalid && m_axis_tready;

    assign overflow  = overflow_q;
    assign underflow = underflow_q;
    assign error     = overflow_q || underflow_q;

    always @(posedge s_axis_aclk or negedge s_axis_aresetn) begin
        if (!s_axis_aresetn) begin
            wbin_q        <= {PTR_W{1'b0}};
            wgray_q       <= {PTR_W{1'b0}};
            rgray_sync1_q <= {PTR_W{1'b0}};
            rgray_sync2_q <= {PTR_W{1'b0}};
            overflow_q    <= 1'b0;
        end else begin
            rgray_sync1_q <= rgray_q;
            rgray_sync2_q <= rgray_sync1_q;

            if (write_fire_w) begin
                data_mem[wbin_q[ADDR_W-1:0]] <= s_axis_tdata;
                keep_mem[wbin_q[ADDR_W-1:0]] <= s_axis_tkeep;
                last_mem[wbin_q[ADDR_W-1:0]] <= s_axis_tlast;
                wbin_q  <= wbin_next_w;
                wgray_q <= wgray_next_w;
            end

            if (write_fire_w && full_w) begin
                overflow_q <= 1'b1;
            end
        end
    end

    always @(posedge m_axis_aclk or negedge m_axis_aresetn) begin
        if (!m_axis_aresetn) begin
            rbin_q        <= {PTR_W{1'b0}};
            rgray_q       <= {PTR_W{1'b0}};
            wgray_sync1_q <= {PTR_W{1'b0}};
            wgray_sync2_q <= {PTR_W{1'b0}};
            underflow_q   <= 1'b0;
        end else begin
            wgray_sync1_q <= wgray_q;
            wgray_sync2_q <= wgray_sync1_q;

            if (read_fire_w) begin
                rbin_q  <= rbin_next_w;
                rgray_q <= rgray_next_w;
            end
        end
    end

endmodule
