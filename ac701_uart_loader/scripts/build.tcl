# Run with Vivado in batch mode. Pass sim, sim-dot, sim-crc, sim-aes, project or bit as the first Tcl argument.
set action [lindex $argv 0]
if {$argc != 1 || $action ni {sim sim-dot sim-crc sim-aes project bit}} {
    error "Expected one argument: sim, sim-dot, sim-crc, sim-aes, project or bit"
}
set root [file dirname [file dirname [file normalize [info script]]]]
set repo [file dirname $root]
set out [file join $root build uart_loader]
set simulation [expr {$action in {sim sim-dot sim-crc sim-aes}}]
set testbench tb_ac701_cva6_soc
set fixtures {test_a.hex test_b.hex}
set args {}
set simulation_defines {XSIM VERILATOR}
if {$action eq "sim"} {
    set out [file join $out simulation]
    set args {--simulation}
} elseif {$action eq "sim-dot"} {
    set out [file join $out simulation_dot]
    set testbench tb_ac701_accelerator
    set fixtures {dot_product_demo.mem}
    set args {--preload-demo dot_product_demo}
} elseif {$action eq "sim-crc"} {
    set out [file join $out simulation_crc]
    set testbench tb_ac701_accelerator
    set fixtures {crc32_demo.mem}
    set args {--preload-demo crc32_demo}
    lappend simulation_defines CRC32_SIM
} elseif {$action eq "sim-aes"} {
    set out [file join $out simulation_aes]
    set testbench tb_ac701_accelerator
    set fixtures {aes128_demo.mem}
    set args {--preload-demo aes128_demo}
    lappend simulation_defines AES128_SIM
}
set result [exec python3 [file join $root scripts build_rom.py] $out {*}$args]
if {$result ne ""} { puts $result }

proc read_manifest {file mappings} {
    upvar 1 sources sources includes includes
    set stream [open $file r]
    set lines [split [read $stream] "\n"]
    close $stream
    foreach line $lines {
        regsub {//.*$} $line {} line
        set line [string trim [string map $mappings $line]]
        if {$line eq ""} { continue }
        if {[string match "+incdir+*" $line]} {
            lappend includes [string range $line 8 end]
        } elseif {[string match "-F *" $line]} {
            read_manifest [string trim [string range $line 3 end]] $mappings
        } else {
            if {![file isfile $line]} { error "Missing RTL source: $line" }
            lappend sources $line
        }
    }
}

set project_dir [file join $out [expr {$simulation ? "uart_sim" : "project_aes"}]]
create_project -force cva6_ac701 $project_dir -part xc7a200tfbg676-2
set_param general.maxThreads 1
set_property source_mgmt_mode None [current_project]
set sources {}
set includes {}
read_manifest [file join $repo core Flist.cva6] [list \
    {${CVA6_REPO_DIR}} $repo \
    {${TARGET_CFG}} cv64a6_imafdc_sv39 \
    {${HPDCACHE_DIR}} [file join $repo core cache_subsystem hpdcache]]
# The core manifest uses the simulation SRAM wrapper. Follow the upstream
# FPGA flow and select its inferable single-port SRAM implementation.
set sim_sram [file join $repo common local util tc_sram_wrapper.sv]
set fpga_sram [file join $repo common local util tc_sram_fpga_wrapper.sv]
set wrapper_index [lsearch -exact $sources $sim_sram]
if {$wrapper_index < 0} { error "CVA6 SRAM wrapper missing from manifest" }
lset sources $wrapper_index $fpga_sram
lappend sources [file join $repo vendor pulp-platform fpga-support rtl SyncSpRamBeNx64.sv]

lappend sources [file join $repo vendor pulp-platform axi src axi_intf.sv] \
    [file join $repo corev_apu axi_mem_if src axi2mem.sv]
set common [file join $repo vendor pulp-platform common_cells src]
lappend sources [file join $common spill_register_flushable.sv] \
    [file join $common spill_register.sv] \
    [file join $repo vendor pulp-platform axi src axi_demux.sv]
set apu [file join $repo corev_apu fpga src]
lappend sources [file join $common deprecated fifo_v2.sv] \
    [file join $common deprecated fifo_v1.sv] \
    [file join $apu axi_slice src axi_single_slice.sv]
foreach channel {aw ar w r b} {
    lappend sources [file join $apu axi_slice src axi_${channel}_buffer.sv]
}
lappend sources [file join $apu axi2apb src axi2apb_64_32.sv]
foreach module {slib_clock_div slib_counter slib_edge_detect slib_fifo
                slib_input_filter slib_input_sync slib_mv_filter
                uart_baudgen uart_interrupt uart_receiver uart_transmitter apb_uart} {
    lappend sources [file join $apu apb_uart src ${module}.sv]
}
set rtl [glob -directory [file join $root rtl] *.sv *.v]
add_files -norecurse [concat $sources $rtl [file join $out boot_test.mem]]
set_property include_dirs $includes [get_filesets sources_1]
set_property top ac701_top [get_filesets sources_1]
add_files -fileset constrs_1 [file join $root constraints ac701.xdc]
add_files -fileset sim_1 [file join $root sim ${testbench}.sv]
set_property top $testbench [get_filesets sim_1]
if {$simulation} {
    # Use CVA6's lightweight tracer in XSIM. Its class-based tracer prevents
    # the XSIM 2025.2 kernel from starting on this target.
    set_property verilog_define $simulation_defines [get_filesets sim_1]
    launch_simulation -step compile
    cd [file join $project_dir cva6_ac701.sim sim_1 behav xsim]
    foreach fixture $fixtures {
        file copy -force [file join $out $fixture] [pwd]
    }
    set snapshot ${testbench}_behav
    # A fresh, non-debug snapshot avoids a kernel startup error with debug metadata.
    exec xelab --relax --mt 4 -L xil_defaultlib -L uvm -L unisims_ver \
        -L unimacro_ver -L secureip --snapshot $snapshot \
        xil_defaultlib.$testbench xil_defaultlib.glbl > elaborate.log 2>@1
    set sim_log [file join [pwd] simulate.log]
    set result_file [file join [pwd] boot_result.txt]
    file delete -force $result_file
    # The normal XSIM launcher uses localhost sockets.
    if {[catch {exec xsim $snapshot -runall -onerror quit -onfinish quit -log $sim_log 2>@1} message]} {
        puts $message
    }
    if {![file isfile $result_file]} {
        set kernel_log [file join $out sim-kernel.log]
        set vivado_root [file dirname [file dirname [file normalize [lindex [auto_execok vivado] 0]]]]
        puts "XSIM launcher produced no result. Running the snapshot kernel. See $kernel_log"
        exec python3 [file join $root scripts run_xsim_kernel.py] $snapshot $vivado_root > $kernel_log 2>@1
    }
    if {![file isfile $result_file]} {
        error "CVA6 boot simulation did not report PASS. See $sim_log and build/sim-kernel.log"
    }
    set stream [open $result_file r]
    set content [string trim [read $stream]]
    close $stream
    puts $content
    exit
}

set_property STEPS.SYNTH_DESIGN.ARGS.RETIMING true [get_runs synth_1]
if {$action eq "project"} {
    puts "GUI project ready: [file join $project_dir cva6_ac701.xpr]"
    exit
}
launch_runs impl_1 -to_step route_design -jobs 1
wait_on_run impl_1
if {[get_property STATUS [get_runs impl_1]] ne "route_design Complete!"} {
    error "Implementation failed. See $project_dir/cva6_ac701.runs/"
}
open_run impl_1
report_clocks -file [file join $out clocks.rpt]
check_timing -file [file join $out check_timing.rpt]
report_timing_summary -file [file join $out timing.rpt]
report_utilization -file [file join $out utilization.rpt]
report_drc -file [file join $out drc.rpt]
foreach delay_type {max min} {
    set paths [get_timing_paths -delay_type $delay_type -max_paths 1]
    if {[llength $paths] == 0 || [get_property SLACK $paths] < 0} {
        error "Routed design has missing or failing $delay_type timing. See build/timing.rpt"
    }
}
write_bitstream -force [file join $out ac701_top.bit]
