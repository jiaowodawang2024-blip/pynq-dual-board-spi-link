//------------------------------------------------------------------------------
// simple_reg_if.v
//
// Minimal register helper for the two-FPGA SPI link demo.
// Implements TX or RX register maps depending on IS_TX.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module simple_reg_if #(
    parameter IS_TX = 1
) (
    input             clk,
    input             rst_n,
    input             reg_wr_en,
    input      [7:0]  reg_wr_addr,
    input      [31:0] reg_wr_data,
    input             reg_rd_en,
    input      [7:0]  reg_rd_addr,
    output     [31:0] reg_rd_data,

    output            start_test_pulse,
    output            clear_stats_pulse,
    output            sw_reset_pulse,
    output     [15:0] cfg_payload_len,
    output     [15:0] cfg_packet_num,
    output     [7:0]  cfg_pattern_type,
    output            cfg_retry_enable,
    output     [3:0]  cfg_max_retry,
    output     [15:0] cfg_spi_clock_div,
    output     [31:0] cfg_timeout_cfg,

    input      [31:0] status_value,
    input      [31:0] stat0,
    input      [31:0] stat1,
    input      [31:0] stat2,
    input      [31:0] stat3,
    input      [31:0] stat4,
    input      [31:0] stat5,
    input      [31:0] stat6,
    input      [31:0] stat7,
    input      [31:0] stat8,
    input      [31:0] stat9,
    input      [31:0] stat10,
    input      [31:0] stat11,
    input      [31:0] stat12
);
    reg [31:0] reg_rd_data_q;
    reg [15:0] cfg_payload_len_q;
    reg [15:0] cfg_packet_num_q;
    reg [7:0]  cfg_pattern_type_q;
    reg        cfg_retry_enable_q;
    reg [3:0]  cfg_max_retry_q;
    reg [15:0] cfg_spi_clock_div_q;
    reg [31:0] cfg_timeout_cfg_q;
    reg        start_test_pulse_q;
    reg        clear_stats_pulse_q;
    reg        sw_reset_pulse_q;

    assign reg_rd_data       = reg_rd_data_q;
    assign start_test_pulse  = start_test_pulse_q;
    assign clear_stats_pulse = clear_stats_pulse_q;
    assign sw_reset_pulse    = sw_reset_pulse_q;
    assign cfg_payload_len   = cfg_payload_len_q;
    assign cfg_packet_num    = cfg_packet_num_q;
    assign cfg_pattern_type  = cfg_pattern_type_q;
    assign cfg_retry_enable  = cfg_retry_enable_q;
    assign cfg_max_retry     = cfg_max_retry_q;
    assign cfg_spi_clock_div = cfg_spi_clock_div_q;
    assign cfg_timeout_cfg   = cfg_timeout_cfg_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_rd_data_q        <= 32'h0000_0000;
            cfg_payload_len_q    <= 16'd16;
            cfg_packet_num_q     <= 16'd1;
            cfg_pattern_type_q   <= 8'h00;
            cfg_retry_enable_q   <= 1'b0;
            cfg_max_retry_q      <= 4'd0;
            cfg_spi_clock_div_q  <= 16'd2;
            cfg_timeout_cfg_q    <= 32'd2000;
            start_test_pulse_q   <= 1'b0;
            clear_stats_pulse_q  <= 1'b0;
            sw_reset_pulse_q     <= 1'b0;
        end else begin
            start_test_pulse_q  <= 1'b0;
            clear_stats_pulse_q <= 1'b0;
            sw_reset_pulse_q    <= 1'b0;

            if (reg_wr_en) begin
                case (reg_wr_addr)
                    8'h00: begin
                        start_test_pulse_q  <= IS_TX ? reg_wr_data[0] : 1'b0;
                        clear_stats_pulse_q <= IS_TX ? reg_wr_data[1] : reg_wr_data[0];
                        sw_reset_pulse_q    <= IS_TX ? reg_wr_data[2] : reg_wr_data[1];
                    end
                    8'h04: if (IS_TX) cfg_payload_len_q <= reg_wr_data[15:0];
                    8'h08: if (IS_TX) cfg_packet_num_q <= reg_wr_data[15:0];
                    8'h0C: if (IS_TX) begin
                        cfg_pattern_type_q <= reg_wr_data[7:0];
                        cfg_retry_enable_q <= reg_wr_data[8];
                        cfg_max_retry_q    <= reg_wr_data[15:12];
                    end
                    8'h10: if (IS_TX) cfg_spi_clock_div_q <= reg_wr_data[15:0];
                    8'h14: if (IS_TX) cfg_timeout_cfg_q <= reg_wr_data;
                    default: begin
                    end
                endcase
            end

            if (reg_rd_en) begin
                if (IS_TX) begin
                    case (reg_rd_addr)
                        8'h04: reg_rd_data_q <= {16'h0000, cfg_payload_len_q};
                        8'h08: reg_rd_data_q <= {16'h0000, cfg_packet_num_q};
                        8'h0C: reg_rd_data_q <= {16'h0000, cfg_max_retry_q, 3'b000, cfg_retry_enable_q, cfg_pattern_type_q};
                        8'h10: reg_rd_data_q <= {16'h0000, cfg_spi_clock_div_q};
                        8'h14: reg_rd_data_q <= cfg_timeout_cfg_q;
                        8'h18: reg_rd_data_q <= status_value;
                        8'h20: reg_rd_data_q <= stat0;
                        8'h24: reg_rd_data_q <= stat1;
                        8'h28: reg_rd_data_q <= stat2;
                        8'h2C: reg_rd_data_q <= stat3;
                        8'h30: reg_rd_data_q <= stat4;
                        8'h34: reg_rd_data_q <= stat5;
                        8'h38: reg_rd_data_q <= stat6;
                        8'h3C: reg_rd_data_q <= stat7;
                        8'h40: reg_rd_data_q <= stat8;
                        8'h44: reg_rd_data_q <= stat9;
                        8'h48: reg_rd_data_q <= stat10;
                        8'h4C: reg_rd_data_q <= stat11;
                        8'h50: reg_rd_data_q <= stat12;
                        default: reg_rd_data_q <= 32'h0000_0000;
                    endcase
                end else begin
                    case (reg_rd_addr)
                        8'h04: reg_rd_data_q <= status_value;
                        8'h20: reg_rd_data_q <= stat0;
                        8'h24: reg_rd_data_q <= stat1;
                        8'h28: reg_rd_data_q <= stat2;
                        8'h2C: reg_rd_data_q <= stat3;
                        8'h30: reg_rd_data_q <= stat4;
                        8'h34: reg_rd_data_q <= stat5;
                        8'h38: reg_rd_data_q <= stat6;
                        8'h3C: reg_rd_data_q <= stat7;
                        8'h40: reg_rd_data_q <= stat8;
                        8'h44: reg_rd_data_q <= stat9;
                        8'h48: reg_rd_data_q <= stat10;
                        8'h4C: reg_rd_data_q <= stat11;
                        8'h50: reg_rd_data_q <= stat12;
                        default: reg_rd_data_q <= 32'h0000_0000;
                    endcase
                end
            end
        end
    end

endmodule
