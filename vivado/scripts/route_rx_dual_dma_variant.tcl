# Re-route the current RX dual DMA implementation from the post-physopt DCP.
# Usage:
#   vivado -mode batch -source route_rx_dual_dma_variant.tcl \
#          -tclargs <route_directive> <post_route_physopt_directive|none> <label>

set impl_dir "D:/Task/Unfinished/Prj/pynq/rxddma_bld/rxddma.runs/impl_1"
set out_root "D:/Task/Unfinished/Prj/pynq/rxddma_route_variants"

set route_directive [lindex $argv 0]
set phys_directive  [lindex $argv 1]
set label           [lindex $argv 2]

if {$route_directive eq ""} {
    set route_directive "NoTimingRelaxation"
}
if {$phys_directive eq ""} {
    set phys_directive "none"
}
if {$label eq ""} {
    set label "${route_directive}_${phys_directive}"
}

set label [string map {" " "_" "/" "_" "\\" "_" ":" "_"} $label]
set out_dir "$out_root/$label"
file mkdir $out_dir

puts "ROUTE_VARIANT_START route=$route_directive phys=$phys_directive out=$out_dir"

open_checkpoint "$impl_dir/rx_dma_bd_wrapper_physopt.dcp"

route_design -directive $route_directive

if {$phys_directive ne "none"} {
    puts "ROUTE_VARIANT_POST_ROUTE_PHYSOPT directive=$phys_directive"
    phys_opt_design -directive $phys_directive
}

write_checkpoint -force "$out_dir/rx_dma_bd_wrapper_routed.dcp"
report_route_status -file "$out_dir/rx_dma_bd_wrapper_route_status.rpt"
report_timing_summary -max_paths 20 -report_unconstrained \
    -file "$out_dir/rx_dma_bd_wrapper_timing_summary_routed.rpt" \
    -warn_on_violation
report_drc -file "$out_dir/rx_dma_bd_wrapper_drc_routed.rpt"

set setup_paths [get_timing_paths -setup -max_paths 1 -quiet]
if {[llength $setup_paths] > 0} {
    set wns [get_property SLACK [lindex $setup_paths 0]]
} else {
    set wns "NA"
}
puts "ROUTE_VARIANT_RESULT route=$route_directive phys=$phys_directive WNS=$wns out=$out_dir"

if {$wns ne "NA" && $wns >= 0.0} {
    write_bitstream -force "$out_dir/rx_dma_bd_wrapper.bit"
    puts "ROUTE_VARIANT_BITSTREAM $out_dir/rx_dma_bd_wrapper.bit"
}

close_design
