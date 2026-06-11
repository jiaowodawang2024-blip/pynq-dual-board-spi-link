set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
set project_dir [file normalize [file join $repo_root build/vivado/tx]]

create_project -force spi_link_tx_top $project_dir -part xc7z020clg400-1

set rtl_files [list \
    crc16_ccitt.v \
    simple_reg_if.v \
    spi_link_tx_top.v \
    spi_master_phy.v \
    tx_packet_builder.v \
    tx_stat_counter.v \
    tx_test_pattern_gen.v \
    pynq_spi_link_tx_top.v \
]
foreach rtl_file $rtl_files {
    add_files -norecurse [file join $repo_root rtl $rtl_file]
}

add_files -fileset constrs_1 -norecurse \
    [file join $repo_root vivado/constraints/tx_pynq_z2.xdc]
import_files -norecurse [file join $repo_root vivado/bd/tx_pynq_bd.bd]

set bd_file [get_files -quiet "*/tx_pynq_bd.bd"]
open_bd_design $bd_file
set module_cell [get_bd_cells -quiet pynq_spi_link_tx_top_0]
if {[llength $module_cell] == 0} {
    error "Cannot find pynq_spi_link_tx_top_0 in tx_pynq_bd"
}
if {[catch {update_module_reference $module_cell} update_result]} {
    puts "INFO: Module reference already matches repository RTL: $update_result"
} else {
    puts "INFO: Updated module reference: $update_result"
}
validate_bd_design
save_bd_design
generate_target all $bd_file

set wrapper [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper
set_property top tx_pynq_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1

puts "INFO: TX project created at $project_dir"
