set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]
set project_dir [file normalize [file join $repo_root build/vivado/rx]]

create_project -force spi_link_rx_top $project_dir -part xc7z020clg400-1

set rtl_files [list \
    crc16_ccitt.v \
    rx_ack_generator.v \
    rx_crc_checker.v \
    rx_packet_parser.v \
    rx_pattern_checker.v \
    rx_stat_counter.v \
    simple_reg_if.v \
    spi_link_rx_top.v \
    spi_slave_phy.v \
    fpga_rx_board_top.v \
    pynq_spi_link_rx_top.v \
]
foreach rtl_file $rtl_files {
    add_files -norecurse [file join $repo_root rtl $rtl_file]
}

add_files -fileset constrs_1 -norecurse \
    [file join $repo_root vivado/constraints/rx_pynq_z2.xdc]
import_files -norecurse [file join $repo_root vivado/ip/vio_0/vio_0.xci]
import_files -norecurse [file join $repo_root vivado/ip/ila_0/ila_0.xci]

set ips [get_ips -quiet]
if {[llength $ips] != 0} {
    foreach ip $ips {
        if {[catch {upgrade_ip $ip} upgrade_result]} {
            puts "INFO: IP $ip does not need upgrade or cannot be upgraded: $upgrade_result"
        } else {
            puts "INFO: Upgraded IP $ip"
        }
    }
}

set_property top fpga_rx_board_top [current_fileset]
update_compile_order -fileset sources_1
generate_target all [get_ips -quiet]

puts "INFO: RX project created at $project_dir"
