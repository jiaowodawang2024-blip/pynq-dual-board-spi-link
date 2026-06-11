set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]

if {[info exists ::env(RX_BIT_FILE)]} {
    set rx_bit_file [file normalize $::env(RX_BIT_FILE)]
} else {
    set rx_bit_file [file join $repo_root artifacts/rx/fpga_rx_board_top.bit]
}

if {[info exists ::env(RX_LTX_FILE)]} {
    set rx_ltx_file [file normalize $::env(RX_LTX_FILE)]
} else {
    set rx_ltx_file [file join $repo_root artifacts/rx/fpga_rx_board_top.ltx]
}

set capture_dir [file join $repo_root build/captures]
file mkdir $capture_dir
