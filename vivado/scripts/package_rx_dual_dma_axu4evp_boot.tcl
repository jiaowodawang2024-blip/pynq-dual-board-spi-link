set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir ../..]]

set default_bit [file join $repo_root artifacts rx axu4evp spi_link_rx_dual_dma_axu4evp.bit]
set default_boot_work [file join $repo_root artifacts rx axu4evp boot components]
set default_out_dir [file join $repo_root artifacts rx axu4evp boot]
set default_stage_dir ""
if {$::tcl_platform(platform) eq "windows"} {
    set default_stage_dir "E:/Xilinx/rx_dual_dma_axu4evp_boot"
}

set bit_file $default_bit
set boot_work_dir $default_boot_work
set out_dir $default_out_dir
set stage_dir $default_stage_dir
set bootgen_exe [auto_execok bootgen]

if {[info exists ::env(RX_AXU4EVP_BIT_FILE)]} {
    set bit_file [file normalize $::env(RX_AXU4EVP_BIT_FILE)]
}
if {[info exists ::env(AXU4EVP_BOOT_WORK_DIR)]} {
    set boot_work_dir [file normalize $::env(AXU4EVP_BOOT_WORK_DIR)]
}
if {[info exists ::env(AXU4EVP_BOOT_OUT_DIR)]} {
    set out_dir [file normalize $::env(AXU4EVP_BOOT_OUT_DIR)]
}
if {[info exists ::env(AXU4EVP_BOOT_STAGE_DIR)]} {
    set stage_dir [file normalize $::env(AXU4EVP_BOOT_STAGE_DIR)]
}
if {[info exists ::env(BOOTGEN_EXE)]} {
    set bootgen_exe [file normalize $::env(BOOTGEN_EXE)]
}
if {$bootgen_exe eq ""} {
    error "bootgen was not found on PATH. Run this from a Vivado/Vitis command environment or set BOOTGEN_EXE."
}

foreach path [list $bit_file $boot_work_dir] {
    if {![file exists $path]} {
        error "Required BOOT packaging input is missing: $path"
    }
}

set fsbl [file join $boot_work_dir fsbl.elf]
set pmufw [file join $boot_work_dir pmufw.elf]
set bl31 [file join $boot_work_dir bl31.elf]
set uboot [file join $boot_work_dir u-boot.elf]
foreach path [list $fsbl $pmufw $bl31 $uboot] {
    if {![file exists $path]} {
        error "Required boot component is missing: $path"
    }
}

file mkdir $out_dir
set bif_file [file join $out_dir rx_dual_dma_axu4evp.bif]
set boot_file [file join $out_dir BOOT_rx_dual_dma_axu4evp.BIN]

proc write_boot_bif {path fsbl pmufw bit_file bl31 uboot} {
    set fh [open $path w]
    puts $fh "the_ROM_image:"
    puts $fh "{"
    puts $fh "    \[fsbl_config\] a53_x64"
    puts $fh "    \[bootloader\] $fsbl"
    puts $fh "    \[pmufw_image\] $pmufw"
    puts $fh "    \[destination_device=pl\] $bit_file"
    puts $fh "    \[destination_cpu=a53-0, exception_level=el-3, trustzone\] $bl31"
    puts $fh "    \[destination_cpu=a53-0, exception_level=el-2\] $uboot"
    puts $fh "}"
    close $fh
}

write_boot_bif $bif_file \
    [file join components fsbl.elf] \
    [file join components pmufw.elf] \
    [file join .. spi_link_rx_dual_dma_axu4evp.bit] \
    [file join components bl31.elf] \
    [file join components u-boot.elf]

set bootgen_bif_file [file join $out_dir rx_dual_dma_axu4evp_bootgen.bif]
set bootgen_boot_file $boot_file

if {$stage_dir ne ""} {
    file mkdir $stage_dir
    set staged_bit [file join $stage_dir [file tail $bit_file]]
    set staged_fsbl [file join $stage_dir fsbl.elf]
    set staged_pmufw [file join $stage_dir pmufw.elf]
    set staged_bl31 [file join $stage_dir bl31.elf]
    set staged_uboot [file join $stage_dir u-boot.elf]
    file copy -force $bit_file $staged_bit
    file copy -force $fsbl $staged_fsbl
    file copy -force $pmufw $staged_pmufw
    file copy -force $bl31 $staged_bl31
    file copy -force $uboot $staged_uboot
    set bootgen_bif_file [file join $stage_dir rx_dual_dma_axu4evp.bif]
    set bootgen_boot_file [file join $stage_dir BOOT_rx_dual_dma_axu4evp.BIN]
    write_boot_bif $bootgen_bif_file \
        $staged_fsbl $staged_pmufw $staged_bit $staged_bl31 $staged_uboot
    puts "INFO: BOOT packaging staged under $stage_dir"
} else {
    write_boot_bif $bootgen_bif_file \
        $fsbl $pmufw $bit_file $bl31 $uboot
}

exec -- $bootgen_exe -arch zynqmp -image $bootgen_bif_file -w -o $bootgen_boot_file

if {$bootgen_boot_file ne $boot_file} {
    file copy -force $bootgen_boot_file $boot_file
}

puts "INFO: Wrote $boot_file"
puts "INFO: BIF used $bif_file"
puts "INFO: This script does not copy to the SD card and does not program hardware."
