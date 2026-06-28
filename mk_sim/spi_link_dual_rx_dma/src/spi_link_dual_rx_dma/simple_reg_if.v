//------------------------------------------------------------------------------
// simple_reg_if.v
//
// Minimal register helper for the two-FPGA SPI link demo.
// Implements TX or RX register maps depending on IS_TX.
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module simple_reg_if #(
    parameter IS_TX = 1,
    parameter [15:0] FIXED_SPI_CLOCK_DIV = 16'd1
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
    output            build_packet_pulse,
    output            send_once_pulse,
    output            accept_packet_pulse,
    output            retry_packet_pulse,
    output            drop_packet_pulse,
    output            poll_response_pulse,
    output            run_start_pulse,
    output            run_abort_pulse,
    output            rx_ack_commit_pulse,
    output            rx_ack_only_pulse,
    output            rx_nack_drop_pulse,
    output            rx_busy_hold_pulse,
    output            rx_clear_response_pulse,
    output     [15:0] cfg_payload_len,
    output     [15:0] cfg_packet_num,
    output     [7:0]  cfg_pattern_type,
    output            cfg_retry_enable,
    output            cfg_cpu_managed_enable,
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
    input      [31:0] stat12,
    input      [31:0] stat13,
    input      [31:0] stat14,
    input      [31:0] stat15,
    input      [31:0] stat16,
    input      [31:0] stat17,
    input      [31:0] stat18,
    input      [31:0] stat19
);
    reg [31:0] reg_rd_data_q;
    reg [15:0] cfg_payload_len_q;
    reg [15:0] cfg_packet_num_q;
    reg [7:0]  cfg_pattern_type_q;
    reg        cfg_retry_enable_q;
    reg        cfg_cpu_managed_enable_q;
    reg [3:0]  cfg_max_retry_q;
    reg [15:0] cfg_spi_clock_div_q;
    reg [31:0] cfg_timeout_cfg_q;
    reg        start_test_pulse_q;
    reg        clear_stats_pulse_q;
    reg        sw_reset_pulse_q;
    reg        build_packet_pulse_q;
    reg        send_once_pulse_q;
    reg        accept_packet_pulse_q;
    reg        retry_packet_pulse_q;
    reg        drop_packet_pulse_q;
    reg        poll_response_pulse_q;
    reg        run_start_pulse_q;
    reg        run_abort_pulse_q;
    reg        rx_ack_commit_pulse_q;
    reg        rx_ack_only_pulse_q;
    reg        rx_nack_drop_pulse_q;
    reg        rx_busy_hold_pulse_q;
    reg        rx_clear_response_pulse_q;

    assign reg_rd_data       = reg_rd_data_q;
    assign start_test_pulse  = start_test_pulse_q;
    assign clear_stats_pulse = clear_stats_pulse_q;
    assign sw_reset_pulse    = sw_reset_pulse_q;
    assign build_packet_pulse = build_packet_pulse_q;
    assign send_once_pulse    = send_once_pulse_q;
    assign accept_packet_pulse = accept_packet_pulse_q;
    assign retry_packet_pulse  = retry_packet_pulse_q;
    assign drop_packet_pulse   = drop_packet_pulse_q;
    assign poll_response_pulse = poll_response_pulse_q;
    assign run_start_pulse     = run_start_pulse_q;
    assign run_abort_pulse     = run_abort_pulse_q;
    assign rx_ack_commit_pulse = rx_ack_commit_pulse_q;
    assign rx_ack_only_pulse   = rx_ack_only_pulse_q;
    assign rx_nack_drop_pulse  = rx_nack_drop_pulse_q;
    assign rx_busy_hold_pulse  = rx_busy_hold_pulse_q;
    assign rx_clear_response_pulse = rx_clear_response_pulse_q;
    assign cfg_payload_len   = cfg_payload_len_q;
    assign cfg_packet_num    = cfg_packet_num_q;
    assign cfg_pattern_type  = cfg_pattern_type_q;
    assign cfg_retry_enable  = cfg_retry_enable_q;
    assign cfg_cpu_managed_enable = cfg_cpu_managed_enable_q;
    assign cfg_max_retry     = cfg_max_retry_q;
    assign cfg_spi_clock_div = IS_TX ? FIXED_SPI_CLOCK_DIV : cfg_spi_clock_div_q;
    assign cfg_timeout_cfg   = cfg_timeout_cfg_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_rd_data_q        <= 32'h0000_0000;
            cfg_payload_len_q    <= 16'd16;
            cfg_packet_num_q     <= 16'd1;
            cfg_pattern_type_q   <= 8'h00;
            cfg_retry_enable_q   <= 1'b0;
            cfg_cpu_managed_enable_q <= 1'b0;
            cfg_max_retry_q      <= 4'd0;
            cfg_spi_clock_div_q  <= FIXED_SPI_CLOCK_DIV;
            cfg_timeout_cfg_q    <= 32'd2000;
            start_test_pulse_q   <= 1'b0;
            clear_stats_pulse_q  <= 1'b0;
            sw_reset_pulse_q     <= 1'b0;
            build_packet_pulse_q <= 1'b0;
            send_once_pulse_q    <= 1'b0;
            accept_packet_pulse_q <= 1'b0;
            retry_packet_pulse_q <= 1'b0;
            drop_packet_pulse_q  <= 1'b0;
            poll_response_pulse_q <= 1'b0;
            run_start_pulse_q    <= 1'b0;
            run_abort_pulse_q    <= 1'b0;
            rx_ack_commit_pulse_q <= 1'b0;
            rx_ack_only_pulse_q   <= 1'b0;
            rx_nack_drop_pulse_q  <= 1'b0;
            rx_busy_hold_pulse_q  <= 1'b0;
            rx_clear_response_pulse_q <= 1'b0;
        end else begin
            start_test_pulse_q  <= 1'b0;
            clear_stats_pulse_q <= 1'b0;
            sw_reset_pulse_q    <= 1'b0;
            build_packet_pulse_q <= 1'b0;
            send_once_pulse_q    <= 1'b0;
            accept_packet_pulse_q <= 1'b0;
            retry_packet_pulse_q <= 1'b0;
            drop_packet_pulse_q  <= 1'b0;
            poll_response_pulse_q <= 1'b0;
            run_start_pulse_q    <= 1'b0;
            run_abort_pulse_q    <= 1'b0;
            rx_ack_commit_pulse_q <= 1'b0;
            rx_ack_only_pulse_q   <= 1'b0;
            rx_nack_drop_pulse_q  <= 1'b0;
            rx_busy_hold_pulse_q  <= 1'b0;
            rx_clear_response_pulse_q <= 1'b0;

            if (reg_wr_en) begin
                case (reg_wr_addr)
                    8'h00: begin
                        start_test_pulse_q  <= IS_TX ? reg_wr_data[0] : 1'b0;
                        clear_stats_pulse_q <= IS_TX ? reg_wr_data[1] : reg_wr_data[0];
                        sw_reset_pulse_q    <= IS_TX ? reg_wr_data[2] : reg_wr_data[1];
                        build_packet_pulse_q <= IS_TX ? reg_wr_data[3] : 1'b0;
                        send_once_pulse_q    <= IS_TX ? reg_wr_data[4] : 1'b0;
                        accept_packet_pulse_q <= IS_TX ? reg_wr_data[5] : 1'b0;
                        retry_packet_pulse_q <= IS_TX ? reg_wr_data[6] : 1'b0;
                        drop_packet_pulse_q  <= IS_TX ? reg_wr_data[7] : 1'b0;
                        poll_response_pulse_q <= IS_TX ? reg_wr_data[8] : 1'b0;
                        run_start_pulse_q    <= IS_TX ? 1'b0 : reg_wr_data[2];
                        run_abort_pulse_q    <= IS_TX ? 1'b0 : reg_wr_data[3];
                        rx_ack_commit_pulse_q <= IS_TX ? 1'b0 : reg_wr_data[4];
                        rx_ack_only_pulse_q   <= IS_TX ? 1'b0 : reg_wr_data[5];
                        rx_nack_drop_pulse_q  <= IS_TX ? 1'b0 : reg_wr_data[6];
                        rx_busy_hold_pulse_q  <= IS_TX ? 1'b0 : reg_wr_data[7];
                        rx_clear_response_pulse_q <= IS_TX ? 1'b0 : reg_wr_data[8];
                    end
                    8'h04: if (IS_TX) cfg_payload_len_q <= reg_wr_data[15:0];
                    8'h08: if (IS_TX) cfg_packet_num_q <= reg_wr_data[15:0];
                    8'h0C: begin
                        cfg_pattern_type_q <= reg_wr_data[7:0];
                        cfg_retry_enable_q <= reg_wr_data[8];
                        cfg_cpu_managed_enable_q <= reg_wr_data[9];
                        cfg_max_retry_q    <= reg_wr_data[15:12];
                    end
                    8'h10: if (!IS_TX) cfg_spi_clock_div_q <= reg_wr_data[15:0];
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
                        8'h0C: reg_rd_data_q <= {16'h0000, cfg_max_retry_q, 1'b0, 1'b1, cfg_cpu_managed_enable_q, cfg_retry_enable_q, cfg_pattern_type_q};
                        8'h10: reg_rd_data_q <= {16'h0000, FIXED_SPI_CLOCK_DIV};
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
                        8'h54: reg_rd_data_q <= stat13;
                        8'h58: reg_rd_data_q <= stat14;
                        8'h5C: reg_rd_data_q <= stat15;
                        8'h60: reg_rd_data_q <= stat16;
                        8'h64: reg_rd_data_q <= stat17;
                        8'h68: reg_rd_data_q <= stat18;
                        8'h6C: reg_rd_data_q <= stat19;
                        default: reg_rd_data_q <= 32'h0000_0000;
                    endcase
                end else begin
                    case (reg_rd_addr)
                        8'h04: reg_rd_data_q <= status_value;
                        8'h0C: reg_rd_data_q <= {16'h0000, cfg_max_retry_q, 1'b0, 1'b0, cfg_cpu_managed_enable_q, cfg_retry_enable_q, cfg_pattern_type_q};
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
                        8'h54: reg_rd_data_q <= stat13;
                        8'h58: reg_rd_data_q <= stat14;
                        8'h5C: reg_rd_data_q <= stat15;
                        8'h60: reg_rd_data_q <= stat16;
                        8'h64: reg_rd_data_q <= stat17;
                        8'h68: reg_rd_data_q <= stat18;
                        8'h6C: reg_rd_data_q <= stat19;
                        default: reg_rd_data_q <= 32'h0000_0000;
                    endcase
                end
            end
        end
    end

endmodule
