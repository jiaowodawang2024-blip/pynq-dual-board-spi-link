set part_name "xc7z020clg400-1"
set report_dir "E:/Xilinx/scripts/tryrun_tx_fixed_div_200_20260624_183413/module_ref_ooc"
set rtl_dir "E:/Xilinx/rtl"
set bd_ip_dir "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.srcs/sources_1/bd/tx_pynq_bd/ip/tx_pynq_bd_pynq_spi_link_tx_top_0_0"
set module_ref_top "tx_pynq_bd_pynq_spi_link_tx_top_0_0"
set module_ref_wrapper [file join $bd_ip_dir synth tx_pynq_bd_pynq_spi_link_tx_top_0_0.v]
set module_ref_dcp [file join $bd_ip_dir tx_pynq_bd_pynq_spi_link_tx_top_0_0.dcp]
set backup_dcp [file join $report_dir tx_pynq_bd_pynq_spi_link_tx_top_0_0.before_fixed_div.dcp]
set fixed_ooc_xdc [file join $report_dir tx_pynq_fixed_div_module_ref_ooc_200mhz.xdc]

file mkdir $report_dir

proc assert_file_contains {path needle} {
    if {![file exists $path]} {
        error "Required file not found: $path"
    }
    set fp [open $path r]
    set text [read $fp]
    close $fp
    if {[string first $needle $text] < 0} {
        error "Content check failed: missing '$needle' in $path"
    }
}

puts "INFO: Checking current fixed-divider RTL before module-ref OOC synthesis"
assert_file_contains [file join $rtl_dir spi_link_tx_top.v] "FIXED_SPI_CLOCK_DIV"
assert_file_contains [file join $rtl_dir spi_link_tx_top.v] ".clock_div(16'h0000)"
assert_file_contains [file join $rtl_dir spi_link_tx_fifo_auto_top.v] "module spi_link_tx_fifo_auto_top"
assert_file_contains [file join $rtl_dir sync_sdp_byte_ram.v] "module sync_sdp_byte_ram"
assert_file_contains [file join $rtl_dir pynq_spi_link_tx_top.v] "spi_link_tx_fifo_auto_top"
assert_file_contains [file join $rtl_dir spi_master_phy.v] "parameter \[15:0\] SPI_CLOCK_DIV"
assert_file_contains [file join $rtl_dir spi_master_phy.v] "FIXED_DIV"
assert_file_contains [file join $rtl_dir simple_reg_if.v] "FIXED_SPI_CLOCK_DIV"

foreach required_file [list \
    $module_ref_wrapper \
    [file join $rtl_dir crc16_ccitt.v] \
    [file join $rtl_dir sync_sdp_byte_ram.v] \
    [file join $rtl_dir simple_reg_if.v] \
    [file join $rtl_dir spi_link_tx_fifo_auto_top.v] \
    [file join $rtl_dir spi_link_tx_top.v] \
    [file join $rtl_dir spi_master_phy.v] \
    [file join $rtl_dir tx_packet_builder.v] \
    [file join $rtl_dir tx_stat_counter.v] \
    [file join $rtl_dir tx_test_pattern_gen.v] \
    [file join $rtl_dir pynq_spi_link_tx_top.v] \
] {
    if {![file exists $required_file]} {
        error "Required OOC source file not found: $required_file"
    }
}

if {[file exists $module_ref_dcp]} {
    file copy -force $module_ref_dcp $backup_dcp
    puts "INFO: Backed up previous module-ref DCP to $backup_dcp"
}

set xdc_fp [open $fixed_ooc_xdc w]
puts $xdc_fp "create_clock -period 5.000 -name S_AXI_ACLK \[get_ports S_AXI_ACLK\]"
close $xdc_fp

create_project tx_fixed_div_module_ref_ooc $report_dir -part $part_name -force
set_property target_language Verilog [current_project]

read_verilog [list \
    [file join $rtl_dir crc16_ccitt.v] \
    [file join $rtl_dir sync_sdp_byte_ram.v] \
    [file join $rtl_dir simple_reg_if.v] \
    [file join $rtl_dir spi_link_tx_fifo_auto_top.v] \
    [file join $rtl_dir spi_link_tx_top.v] \
    [file join $rtl_dir spi_master_phy.v] \
    [file join $rtl_dir tx_packet_builder.v] \
    [file join $rtl_dir tx_stat_counter.v] \
    [file join $rtl_dir tx_test_pattern_gen.v] \
    [file join $rtl_dir pynq_spi_link_tx_top.v] \
    $module_ref_wrapper \
]
read_xdc $fixed_ooc_xdc

puts "INFO: Synthesizing current fixed-divider module-ref DCP at 200 MHz OOC"
synth_design -top $module_ref_top -part $part_name -mode out_of_context -flatten_hierarchy rebuilt

foreach absent_ref [list tx_packet_builder tx_test_pattern_gen spi_link_tx_top] {
    set cells [get_cells -quiet -hier -filter "REF_NAME == $absent_ref"]
    if {[llength $cells] != 0} {
        error "FIFO-only OOC netlist unexpectedly contains $absent_ref cells: $cells"
    }
}

set bram_cells [concat [get_cells -quiet -hier -filter {REF_NAME == RAMB18E1}] \
                       [get_cells -quiet -hier -filter {REF_NAME == RAMB36E1}]]
if {[llength $bram_cells] < 2} {
    error "FIFO-only OOC netlist requires at least two block RAM cells; found [llength $bram_cells]: $bram_cells"
}
set fifo_stage_ram64 {}
foreach cell [get_cells -quiet -hier] {
    set ref_name [get_property REF_NAME $cell]
    set cell_name [get_property NAME $cell]
    if {[string match "RAM64*" $ref_name] &&
        (([string first "u_fifo_ram" $cell_name] >= 0) ||
         ([string first "u_stage_ram" $cell_name] >= 0))} {
        lappend fifo_stage_ram64 $cell
    }
}
if {[llength $fifo_stage_ram64] != 0} {
    error "FIFO/staging RAM unexpectedly inferred distributed RAM64 cells: $fifo_stage_ram64"
}
puts "INFO: FIFO-only OOC BRAM check passed: [llength $bram_cells] RAMB18E1/RAMB36E1 cells"

write_checkpoint -force $module_ref_dcp
write_checkpoint -force [file join $report_dir tx_pynq_bd_pynq_spi_link_tx_top_0_0.fixed_div.dcp]
report_timing_summary -delay_type max -file [file join $report_dir tx_pynq_bd_pynq_spi_link_tx_top_0_0_ooc_timing_summary.rpt]
report_utilization -file [file join $report_dir tx_pynq_bd_pynq_spi_link_tx_top_0_0_ooc_utilization.rpt]

puts "INFO: Wrote fixed-divider module-ref DCP to $module_ref_dcp"
close_project
