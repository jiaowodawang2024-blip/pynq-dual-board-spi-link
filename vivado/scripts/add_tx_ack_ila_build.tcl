set project_path "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.xpr"
set ip_name "ila_tx_ack"
set bd_name "tx_pynq_bd"
set module_cell "pynq_spi_link_tx_top_0"
set old_bd_ila "ila_tx_pins"
set ila_stub "E:/Xilinx/rtl/ila_tx_ack_stub.v"
set module_ip_name "tx_pynq_bd_pynq_spi_link_tx_top_0_0"
set module_wrapper "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.srcs/sources_1/bd/tx_pynq_bd/ip/${module_ip_name}/synth/${module_ip_name}.v"
set module_dcp "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.srcs/sources_1/bd/tx_pynq_bd/ip/${module_ip_name}/${module_ip_name}.dcp"
set rtl_dir "E:/Xilinx/rtl"
set core_clk_mhz 100.0
set core_clk_hz 100000000
set ila_depth 32768

proc set_freq_hz_if_present {objects hz} {
    foreach obj $objects {
        if {[llength $obj] == 0} {
            continue
        }
        catch {set_property CONFIG.FREQ_HZ $hz $obj}
        catch {set_property FREQ_HZ $hz $obj}
    }
}

proc assert_freq_hz_if_present {label obj expected_hz} {
    if {[llength $obj] == 0} {
        error "Missing BD object for $label"
    }
    set freq_hz ""
    catch {set freq_hz [get_property CONFIG.FREQ_HZ $obj]}
    if {$freq_hz eq ""} {
        catch {set freq_hz [get_property FREQ_HZ $obj]}
    }
    if {$freq_hz ne "" && [expr {int($freq_hz) != int($expected_hz)}]} {
        error "$label FREQ_HZ is $freq_hz, expected $expected_hz"
    }
}

proc force_tx_bd_core_clock {module_cell core_clk_mhz core_clk_hz} {
    set ps [get_bd_cells -quiet processing_system7_0]
    if {[llength $ps] != 1} {
        error "Cannot find processing_system7_0 in TX BD"
    }
    set_property -dict [list \
        CONFIG.PCW_USE_M_AXI_GP0 {1} \
        CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $core_clk_mhz \
    ] $ps

    set clock_objects [list]
    foreach pin_name [list \
        processing_system7_0/M_AXI_GP0_ACLK \
        ps7_0_axi_periph/ACLK \
        ps7_0_axi_periph/S00_ACLK \
        ps7_0_axi_periph/M00_ACLK \
        rst_ps7_0_50M/slowest_sync_clk \
        ${module_cell}/S_AXI_ACLK \
        ila_tx_pins/clk \
    ] {
        foreach pin [get_bd_pins -quiet $pin_name] {
            lappend clock_objects $pin
        }
    }
    foreach intf_name [list \
        processing_system7_0/M_AXI_GP0 \
        ps7_0_axi_periph/S00_AXI \
        ps7_0_axi_periph/M00_AXI \
        ${module_cell}/S_AXI \
    ] {
        foreach intf [get_bd_intf_pins -quiet $intf_name] {
            lappend clock_objects $intf
        }
    }
    set_freq_hz_if_present $clock_objects $core_clk_hz
}

proc assert_tx_bd_core_clock {module_cell core_clk_mhz core_clk_hz} {
    set ps [get_bd_cells -quiet processing_system7_0]
    set ps_freq [get_property CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $ps]
    if {[expr {abs(double($ps_freq) - double($core_clk_mhz)) > 0.001}]} {
        error "FCLK_CLK0 is $ps_freq MHz, expected $core_clk_mhz MHz"
    }
    assert_freq_hz_if_present "${module_cell}/S_AXI_ACLK" \
        [get_bd_pins -quiet ${module_cell}/S_AXI_ACLK] $core_clk_hz
    assert_freq_hz_if_present "${module_cell}/S_AXI" \
        [get_bd_intf_pins -quiet ${module_cell}/S_AXI] $core_clk_hz
}

open_project $project_path

set stale_ila_dcp [get_files -quiet "*ila_tx_ack_synth_1/ila_tx_ack.dcp"]
if {[llength $stale_ila_dcp] != 0} {
    remove_files $stale_ila_dcp
}

if {![file exists $ila_stub]} {
    error "Cannot find ILA synthesis stub $ila_stub"
}
if {[llength [get_files -quiet $ila_stub]] == 0} {
    add_files -norecurse $ila_stub
}

set bd_file [get_files -quiet "*/${bd_name}.bd"]
if {[llength $bd_file] == 0} {
    error "Cannot find ${bd_name}.bd in project"
}
open_bd_design $bd_file
force_tx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz
set old_ila_cell [get_bd_cells -quiet $old_bd_ila]
if {[llength $old_ila_cell] != 0} {
    puts "INFO: Removing old BD ILA $old_bd_ila"
    delete_bd_objs $old_ila_cell
    validate_bd_design
    save_bd_design
}

if {[llength [get_ips -quiet $ip_name]] == 0} {
    puts "INFO: Creating $ip_name"
    create_ip -name ila -vendor xilinx.com -library ip -version 6.2 -module_name $ip_name
} else {
    puts "INFO: Reusing existing $ip_name"
}

set ip [get_ips $ip_name]
set ip_file {}
foreach candidate [get_files -quiet -of_objects $ip] {
    if {[string equal -nocase [file extension $candidate] ".xci"]} {
        lappend ip_file $candidate
    }
}
if {[llength $ip_file] == 0} {
    set ip_file [get_files -quiet "*/${ip_name}.xci"]
}
if {[llength $ip_file] != 1} {
    error "Expected one ${ip_name}.xci for $ip_name, found: $ip_file"
}
set_property generate_synth_checkpoint 1 $ip_file
set_property -dict [list \
    CONFIG.C_NUM_OF_PROBES {16} \
    CONFIG.C_DATA_DEPTH $ila_depth \
    CONFIG.C_PROBE0_WIDTH {1} \
    CONFIG.C_PROBE1_WIDTH {1} \
    CONFIG.C_PROBE2_WIDTH {1} \
    CONFIG.C_PROBE3_WIDTH {1} \
    CONFIG.C_PROBE4_WIDTH {4} \
    CONFIG.C_PROBE5_WIDTH {1} \
    CONFIG.C_PROBE6_WIDTH {1} \
    CONFIG.C_PROBE7_WIDTH {1} \
    CONFIG.C_PROBE8_WIDTH {8} \
    CONFIG.C_PROBE9_WIDTH {4} \
    CONFIG.C_PROBE10_WIDTH {1} \
    CONFIG.C_PROBE11_WIDTH {1} \
    CONFIG.C_PROBE12_WIDTH {1} \
    CONFIG.C_PROBE13_WIDTH {1} \
    CONFIG.C_PROBE14_WIDTH {8} \
    CONFIG.C_PROBE15_WIDTH {1} \
] $ip
if {[expr {int([get_property CONFIG.C_DATA_DEPTH $ip]) != int($ila_depth)}]} {
    error "$ip C_DATA_DEPTH is [get_property CONFIG.C_DATA_DEPTH $ip], expected $ila_depth"
}

set_property generate_synth_checkpoint 1 $ip_file
generate_target all $ip_file
export_ip_user_files -of_objects $ip_file -no_script -sync -force -quiet
update_compile_order -fileset sources_1

puts "INFO: Building ILA synthesis checkpoint"
create_ip_run -force $ip_file
set ila_run "${ip_name}_synth_1"
set ila_status [get_property STATUS [get_runs $ila_run]]
set ila_dcp "[get_property DIRECTORY [get_runs $ila_run]]/${ip_name}.dcp"
if {![file exists $ila_dcp] || [string first "synth_design Complete" $ila_status] < 0} {
    reset_run $ila_run
    launch_runs $ila_run -jobs 8
    wait_on_run $ila_run
    set ila_status [get_property STATUS [get_runs $ila_run]]
}
puts "INFO: $ila_run status: $ila_status"
if {[string first "synth_design Complete" $ila_status] < 0} {
    error "$ila_run did not complete successfully"
}
if {![file exists $ila_dcp]} {
    error "Cannot find ILA synthesis checkpoint $ila_dcp"
}

open_bd_design $bd_file
set cell [get_bd_cells -quiet $module_cell]
if {[llength $cell] == 0} {
    error "Cannot find BD cell ${module_cell}"
}
puts "INFO: Updating module reference ${module_cell}"
if {[catch {update_module_reference $cell} update_result]} {
    puts "WARNING: update_module_reference failed or is not required: $update_result"
} else {
    puts "INFO: update_module_reference result: $update_result"
}
validate_bd_design
assert_tx_bd_core_clock $module_cell $core_clk_mhz $core_clk_hz
save_bd_design
puts "INFO: Regenerating BD output products"
generate_target all $bd_file
export_ip_user_files -of_objects $bd_file -no_script -sync -force -quiet
update_compile_order -fileset sources_1

if {![file exists $module_wrapper]} {
    error "Cannot find module-reference wrapper $module_wrapper"
}

puts "INFO: Rebuilding module-reference OOC DCP with TX ILA black box"
close_project
create_project -in_memory -part xc7z020clg400-1
set_property verilog_define {TX_ACK_ILA} [current_fileset]
read_verilog [list \
    "${rtl_dir}/crc16_ccitt.v" \
    "${rtl_dir}/simple_reg_if.v" \
    "${rtl_dir}/spi_link_tx_fifo_auto_top.v" \
    "${rtl_dir}/spi_link_tx_top.v" \
    "${rtl_dir}/spi_master_phy.v" \
    "${rtl_dir}/tx_packet_builder.v" \
    "${rtl_dir}/tx_stat_counter.v" \
    "${rtl_dir}/tx_test_pattern_gen.v" \
    "${rtl_dir}/pynq_spi_link_tx_top.v" \
    $ila_stub \
    $module_wrapper \
]
synth_design -top $module_ip_name -part xc7z020clg400-1 -mode out_of_context
set ila_cells [get_cells -quiet -hier -filter {REF_NAME == ila_tx_ack}]
if {[llength $ila_cells] != 1} {
    error "Expected one ila_tx_ack black box in OOC design, found: $ila_cells"
}
write_checkpoint -force $module_dcp
close_project
open_project $project_path

foreach stale_run [get_runs -quiet "*${module_cell}*synth_1"] {
    puts "INFO: Removing stale automatic OOC run [get_property NAME $stale_run]"
    delete_runs $stale_run
}

puts "INFO: Resetting top-level runs"
reset_run synth_1
reset_run impl_1

puts "INFO: Launching top-level synthesis"
launch_runs synth_1 -jobs 8
wait_on_run synth_1
set synth_status [get_property STATUS [get_runs synth_1]]
puts "INFO: synth_1 status: $synth_status"
if {[string first "synth_design Complete" $synth_status] < 0} {
    error "synth_1 did not complete successfully"
}

set ila_cell "tx_pynq_bd_i/pynq_spi_link_tx_top_0/inst/u_spi_link_tx_top/u_ila_tx_ack"
set impl_dir "E:/Xilinx/spi_link_tx_top/spi_link_tx_top/spi_link_tx_top.runs/impl_1"
set bit_file "${impl_dir}/tx_pynq_bd_wrapper.bit"
set ltx_file "${impl_dir}/tx_pynq_bd_wrapper.ltx"
file mkdir $impl_dir

puts "INFO: Opening synthesized design and stitching ILA DCP"
open_run synth_1 -name synth_1
if {[llength [get_cells -quiet $ila_cell]] != 1} {
    error "Cannot find synthesized ILA black box $ila_cell"
}
read_checkpoint -cell $ila_cell $ila_dcp
set unresolved {}
foreach bb [get_cells -quiet -hier -filter {IS_BLACKBOX == 1}] {
    if {[file tail $bb] ne "dbg_hub" && [get_property REF_NAME $bb] ne "dbg_hub"} {
        lappend unresolved $bb
    }
}
if {[llength $unresolved] != 0} {
    error "Unresolved black boxes after ILA stitching: $unresolved"
}

puts "INFO: Running custom top-level implementation"
opt_design
place_design
phys_opt_design
route_design
report_drc -file "${impl_dir}/tx_pynq_bd_wrapper_drc_routed.rpt"
report_utilization -file "${impl_dir}/tx_pynq_bd_wrapper_utilization_placed.rpt"
report_timing_summary -file "${impl_dir}/tx_pynq_bd_wrapper_timing_summary_routed.rpt"
write_checkpoint -force "${impl_dir}/tx_pynq_bd_wrapper_routed.dcp"
write_debug_probes -force $ltx_file
write_bitstream -force $bit_file

puts "INFO: TX ACK ILA build complete"
puts "INFO: bit=$bit_file"
puts "INFO: ltx=$ltx_file"
close_project
