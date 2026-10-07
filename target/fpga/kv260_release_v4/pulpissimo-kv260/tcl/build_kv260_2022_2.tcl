# Project-mode synthesis, implementation and gated lab bitstream generation.
# Usage: -tclargs EXISTING_SOURCE_STAGE NEW_OUTPUT_DIRECTORY [JOBS]
set kv260_target_dir [file normalize [file join [file dirname [info script]] ..]]

proc kv260_write {path contents} {
    set channel [open $path w]
    puts $channel $contents
    close $channel
}

proc kv260_signature {path} {
    set channel [open $path r]
    set contents [read $channel]
    close $channel
    if {![regexp {(?s)(module pulpissimo_padframe_all_pads_pads.*?\);)} $contents -> signature]} {
        error "Physical pad module signature missing: $path"
    }
    regsub -all {//[^\n]*} $signature {} signature
    regsub -all {\s+} $signature {} signature
    return $signature
}

proc kv260_check_run {name} {
    set status [get_property STATUS [get_runs $name]]
    puts "KV260_RUN_STATUS=$name:$status"
    if {![string match *Complete* $status] || [get_property PROGRESS [get_runs $name]] ne "100%"} {
        error "Run $name did not complete; inspect its runme.log. STATUS=$status"
    }
}

proc kv260_reports {reports prefix} {
    report_utilization -file [file join $reports ${prefix}_utilization.rpt]
    report_utilization -hierarchical -file [file join $reports ${prefix}_utilization_hierarchical.rpt]
    report_clocks -file [file join $reports ${prefix}_clocks.rpt]
    report_clock_interaction -file [file join $reports ${prefix}_clock_interaction.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained \
        -file [file join $reports ${prefix}_timing_summary.rpt]
    report_drc -file [file join $reports ${prefix}_drc.rpt]
    report_cdc -file [file join $reports ${prefix}_cdc.rpt]
    report_io -file [file join $reports ${prefix}_io.rpt]
    check_timing -verbose -file [file join $reports ${prefix}_check_timing.rpt]
}

proc kv260_build {} {
    global argv kv260_target_dir
    puts "KV260_BOARD_TARGET_REV=4"
    if {[llength $argv] < 2 || [llength $argv] > 3} {
        error "Usage: -tclargs EXISTING_SOURCE_STAGE NEW_OUTPUT_DIRECTORY [JOBS]"
    }
    if {[version -short] ne "2022.2"} {error "Use Vivado 2022.2."}
    set stage [file normalize [lindex $argv 0]]
    set output [file normalize [lindex $argv 1]]
    set jobs 4
    if {[llength $argv] == 3} {set jobs [lindex $argv 2]}
    if {![string is integer -strict $jobs] || $jobs < 1 || $jobs > 32} {error "JOBS must be 1..32."}
    if {[file exists $output]} {error "Choose a NEW output directory: $output"}
    foreach source_root [list $stage $kv260_target_dir] {
        foreach pair [list [list $source_root $output] [list $output $source_root]] {
            lassign $pair parent child
            set p [file split [string tolower $parent]]
            set c [file split [string tolower $child]]
            if {[lrange $c 0 [expr {[llength $p]-1}]] eq $p} {
                error "Source, target and output must be separate directory trees."
            }
        }
    }
    foreach name {compile_windows.tcl add_sources_kv260.tcl cv32e40x_clock_gate_xilinx.sv source_inventory.json} {
        if {![file isfile [file join $stage $name]]} {error "Missing source stage file: $name"}
    }
    set original_pads [file join $stage hw padframe pulpissimo_padframe_fpga_autogen src pulpissimo_padframe_all_pads_pads.sv]
    set board_pads [file join $kv260_target_dir rtl kv260_padframe_pads.sv]
    if {[kv260_signature $original_pads] ne [kv260_signature $board_pads]} {
        error "Pad leaf API differs from the supplied source; do not use this target without reviewing the new padframe."
    }
    set part xck26-sfvc784-2LV-c
    set board xilinx.com:kv260_som:part0:1.4
    if {[llength [get_parts -quiet $part]] != 1} {error "K26 part missing."}
    if {[llength [get_board_parts -quiet $board]] != 1} {error "KV260 SOM board definition missing."}
    create_project pulpissimo_kv260 $output -part $part
    set_property board_part $board [current_project]
    set_property target_language Verilog [current_project]
    set_property xpm_libraries {XPM_MEMORY XPM_CDC} [current_project]
    update_ip_catalog
    if {[llength [get_ipdefs -all -quiet xilinx.com:ip:clk_wiz:6.0]] == 0} {error "Clocking Wizard 6.0 unavailable."}
    source [file join $stage add_sources_kv260.tcl]
    # Replace ONLY the FPGA clock adapter in this project. Original stage and
    # exercise RTL stay untouched. Verify it against the supplied reference.
    set old_clock [get_files -quiet -all *clock_gen_fpga.sv]
    if {[llength $old_clock] != 1} {error "Expected one original FPGA clock adapter."}
    set fh [open [lindex $old_clock 0] r]; set old_text [read $fh]; close $fh
    set fh [open [file join $kv260_target_dir reference clock_gen_fpga_original.sv] r]
    set ref_text [read $fh]; close $fh
    if {[string map {\r {}} $old_text] ne [string map {\r {}} $ref_text]} {
        error "Stage clock adapter differs from the reviewed exercise source."
    }
    remove_files $old_clock
    add_files -norecurse [file join $kv260_target_dir rtl clock_gen_kv260.sv]
    set fs [get_filesets sources_1]
    set definitions [get_property verilog_define $fs]
    if {[lsearch -exact $definitions SYNTHESIS] < 0} {lappend definitions SYNTHESIS}
    if {[lsearch -exact $definitions EXTERNAL_CLOCK] >= 0} {error "This target expects the existing internal FPGA clock generator."}
    set_property verilog_define $definitions $fs
    set old [get_files -quiet -all *pulpissimo_padframe_all_pads_pads.sv]
    if {[llength $old] != 1} {error "Expected one upstream physical pad leaf: $old"}
    remove_files $old
    add_files -norecurse [list $board_pads [file join $kv260_target_dir rtl xilinx_kv260_pulpissimo.sv]]
    set_property top xilinx_kv260_pulpissimo $fs
    set_property generic {} $fs

    source [file join $kv260_target_dir tcl ps_clock.tcl]
    set ps_ref_hz [kv260_create_ps_clock]
    set ps_ref_mhz [expr {$ps_ref_hz / 1000000.0}]

    create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name xilinx_clk_mngr
    set_property -dict [list CONFIG.PRIMITIVE MMCM CONFIG.PRIM_SOURCE No_buffer \
        CONFIG.PRIM_IN_FREQ $ps_ref_mhz CONFIG.NUM_OUT_CLKS 2 CONFIG.CLKOUT2_USED true \
        CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 16.0 CONFIG.CLKOUT2_REQUESTED_OUT_FREQ 10.0 \
        CONFIG.USE_RESET true CONFIG.RESET_TYPE ACTIVE_LOW CONFIG.RESET_PORT resetn \
        CONFIG.USE_LOCKED true CONFIG.LOCKED_PORT locked] [get_ips xilinx_clk_mngr]
    create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name xilinx_slow_clk_mngr
    set_property -dict [list CONFIG.PRIMITIVE MMCM CONFIG.PRIM_SOURCE No_buffer \
        CONFIG.PRIM_IN_FREQ $ps_ref_mhz CONFIG.NUM_OUT_CLKS 1 \
        CONFIG.CLKOUT1_REQUESTED_OUT_FREQ [expr {32768.0*256.0/1000000.0}] \
        CONFIG.USE_RESET true CONFIG.RESET_TYPE ACTIVE_LOW CONFIG.RESET_PORT resetn \
        CONFIG.USE_SAFE_CLOCK_STARTUP true CONFIG.USE_LOCKED false] [get_ips xilinx_slow_clk_mngr]
    foreach name {xilinx_clk_mngr xilinx_slow_clk_mngr} {
        set xci [get_files -quiet ${name}.xci]
        if {[llength $xci] != 1} {error "Expected one XCI for $name"}
        set_property generate_synth_checkpoint false $xci
        generate_target all [get_ips $name]
    }

    add_files -fileset constrs_1 -norecurse [file join $kv260_target_dir constraints kv260_pmod.xdc]
    # Embed this project's actual PS reference frequency into its own hook.
    # The implementation child process does not inherit parent Tcl globals.
    set template [open [file join $kv260_target_dir tcl post_synth_constraints.tcl] r]
    set hook_body [read $template]
    close $template
    set hook [file join $output kv260_post_synth_constraints.tcl]
    kv260_write $hook "set ::kv260_ps_ref_hz [list $ps_ref_hz]\n$hook_body"
    set_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY rebuilt [get_runs synth_1]
    set_property STEPS.OPT_DESIGN.TCL.PRE $hook [get_runs impl_1]
    set_property STEPS.ROUTE_DESIGN.TCL.PRE [file join $kv260_target_dir tcl pre_route_hold.tcl] [get_runs impl_1]
    update_compile_order -fileset sources_1
    set reports [file join $output reports]
    file mkdir $reports
    kv260_write [file join $reports target_setup.txt] "TARGET_REV=4\nPART=$part\nBOARD_PART=$board\nSOURCE_STAGE=$stage\nTARGET_SOURCES=$kv260_target_dir\nCORE_TYPE=3\nUSE_FPU=0\nUSE_HWPE=1\nSIM_STDOUT=0\nEXERCISE_RTL_FILES_MODIFIED=0\nPS_REF_REQUESTED_MHZ=100.0\nPS_REF_ACTUAL_HZ=$ps_ref_hz\nPS_REF_ACTUAL_MHZ=$ps_ref_mhz\nSOC_REQUESTED_MHZ=16.0\nPER_REQUESTED_MHZ=10.0\nSLOW_REQUESTED_HZ=32768.0\nPHYSICAL_CARRIER_REVISION_NOT_YET_CONFIRMED=1\nASYNC_IO_DATAPATH_BOUNDS_APPLIED=1\nBOOTSEL=00\nCLOCK_BYPASS_HARDWARE_DISABLED=1\nPAD_CASE_ANALYSIS_USED=0\nSOC_PER_POLICY=EXERCISE_ASYNCHRONOUS\nHARDWARE_PS_INITIALIZATION_REQUIRED=1"
    puts "KV260_BOARD_SYNTHESIS_START"
    launch_runs synth_1 -jobs $jobs
    wait_on_run synth_1
    kv260_check_run synth_1
    open_run synth_1
    set blackboxes [get_cells -hierarchical -quiet -filter {IS_BLACKBOX == 1}]
    kv260_write [file join $reports blackboxes.txt] [join $blackboxes \n]
    if {[llength $blackboxes] != 0} {error "Unresolved black boxes; inspect reports/blackboxes.txt."}
    source $hook
    write_checkpoint [file join $output pulpissimo_kv260_board_synth.dcp]
    kv260_reports $reports synthesis
    close_design

    puts "KV260_IMPLEMENTATION_START"
    launch_runs impl_1 -to_step route_design -jobs $jobs
    wait_on_run impl_1
    kv260_check_run impl_1
    open_run impl_1
    write_checkpoint [file join $output pulpissimo_kv260_routed.dcp]
    kv260_reports $reports routed
    report_route_status -file [file join $reports routed_route_status.rpt]
    report_methodology -file [file join $reports routed_methodology.rpt]
    # Emit complete CDC detail and exception coverage without any waivers.
    report_cdc -details -all_checks_per_endpoint -file [file join $reports routed_cdc_details.rpt]
    report_exceptions -coverage -file [file join $reports routed_exception_coverage.rpt]
    report_drc -ruledeck bitstream_checks -file [file join $reports bitstream_drc.rpt]
    source [file join $kv260_target_dir tcl bitstream_gate.tcl]
    set metrics [kv260_gate::check $reports $output]
    puts "KV260_BITSTREAM_GATE_PASS=$metrics"

    # Hardware handoff supports PS initialization in task 38. The .bit is
    # supplied separately; this XSA is exported without embedding a bitstream.
    write_hw_platform -fixed -file [file join $output pulpissimo_kv260.xsa]
    set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
    write_bitstream -bin_file [file join $output xilinx_kv260_pulpissimo.bit]
    if {![file isfile [file join $output xilinx_kv260_pulpissimo.bit]] ||
        [file size [file join $output xilinx_kv260_pulpissimo.bit]] == 0} {
        error "write_bitstream did not produce a nonempty .bit file."
    }
    kv260_write [file join $reports implementation_result.txt] "TARGET_REV=4\nROUTING_RUN_COMPLETED=1\nTIMING_GATE_PASS_FOR_LAB_IMAGE=1\nMETRICS=$metrics\nBITSTREAM_GENERATED=1\nXSA_GENERATED=1\nBOOTSEL=00\nPAD_CASE_ANALYSIS_USED=0\nFULL_CDC_SIGNOFF=0\nFULL_PERIPHERAL_SIGNOFF=0\nHARDWARE_TESTED=0"
    puts "KV260_TASK37_BITSTREAM_DONE"
    puts "BITSTREAM=[file join $output xilinx_kv260_pulpissimo.bit]"
    puts "HARDWARE_HANDOFF=[file join $output pulpissimo_kv260.xsa]"
    puts "REPORTS=$reports"
    close_project
}

if {[catch {kv260_build} message options]} {
    puts stderr "KV260_BOARD_BUILD_FAILED: $message"
    if {[dict exists $options -errorinfo]} {puts stderr [dict get $options -errorinfo]}
    exit 1
}
exit 0
