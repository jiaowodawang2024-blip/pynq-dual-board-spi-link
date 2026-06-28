`timescale 1ns/1ps

module sim_spi_link_dual_rx_dma;

    spi_link_dual_rx_dma u_spi_link_dual_rx_dma (
    );

    initial begin
        if ("on" == `FSDB_KNOB) begin
            $fsdbDumpfile("simul_data/wave_form.fsdb");
            $fsdbDumpvars(0, sim_spi_link_dual_rx_dma);
        end
        #100;
        $finish;
    end

endmodule
