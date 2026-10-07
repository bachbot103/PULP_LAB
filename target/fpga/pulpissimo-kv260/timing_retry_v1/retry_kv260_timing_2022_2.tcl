# Run from Vivado 2022.2 batch mode with two Tcl arguments:
#   existing *_physopt.dcp   new output directory
# Reuses placed design. Never opens/modifies the original project or writes a bitstream.
namespace eval kv260_retry {}
set kv260_retry_script_dir [file dirname [file normalize [info script]]]
source [file join $kv260_retry_script_dir constraints kv260_reviewed_cdc.tcl]

proc kv260_retry::is_within {child parent} {
    set c [file split [string tolower [file normalize $child]]]
    set p [file split [string tolower [file normalize $parent]]]
    expr {[llength $c] >= [llength $p] && [lrange $c 0 [expr {[llength $p]-1}]] eq $p}
}

proc kv260_retry::timing_reports {directory} {
    file mkdir $directory
    report_timing_summary -delay_type min_max -report_unconstrained -max_paths 20 -file [file join $directory timing_summary.rpt]
    report_timing -delay_type min -max_paths 30 -nworst 1 -path_type full_clock_expanded -file [file join $directory hold_paths.rpt]
    report_timing -delay_type max -max_paths 20 -nworst 1 -path_type full_clock_expanded -file [file join $directory setup_paths.rpt]
    report_clock_interaction -delay_type max -file [file join $directory clock_interaction_setup.rpt]
    report_clock_interaction -delay_type min -file [file join $directory clock_interaction_hold.rpt]
}

proc kv260_retry::worst_slack {type} {
    set paths [get_timing_paths -quiet -delay_type $type -max_paths 1 -nworst 1]
    if {[llength $paths] == 0} {return "NO_TIMED_PATH"}
    return [get_property SLACK [lindex $paths 0]]
}

proc kv260_retry::main {args} {
    if {[llength $args] != 2} {error "Usage: -tclargs EXISTING_physopt.dcp NEW_OUTPUT_DIR"}
    if {[version -short] ne "2022.2"} {error "Use Vivado 2022.2 for this retry"}
    set input [file normalize [lindex $args 0]]
    set output [file normalize [lindex $args 1]]
    if {![file isfile $input]} {error "Checkpoint not found: $input"}
    if {![string match *_physopt.dcp [file tail $input]]} {
        error "Use the pre-route *_physopt.dcp, not the routed checkpoint"
    }
    if {[file exists $output]} {error "Output path already exists; choose a new timestamp: $output"}
    set project_root [file dirname [file dirname [file dirname $input]]]
    if {[kv260_retry::is_within $output $project_root] || [kv260_retry::is_within $project_root $output]} {
        error "Output must be outside and must not contain the original project directory"
    }
    file mkdir $output
    set context [open [file join $output retry_context.txt] w]
    puts $context "Vivado=[version -short]"
    puts $context "Input_checkpoint=$input"
    puts $context "Output_directory=$output"
    puts $context "Original_project_is_not_modified=1"
    puts $context "Source_RTL_is_not_modified=1"
    puts $context "Bitstream_is_not_generated=1"
    close $context

    open_checkpoint $input
    if {[get_property PART [current_design]] ne "xck26-sfvc784-2LV-c"} {
        error "Unexpected FPGA part; this script targets the reviewed KV260 v3 design"
    }
    kv260_retry::timing_reports [file join $output reports 00_original_placed]
    set budget [kv260_retry::apply_cdc]
    file copy [file join $::kv260_retry_script_dir constraints kv260_reviewed_cdc.tcl] [file join $output applied_cdc_script.tcl]
    kv260_retry::timing_reports [file join $output reports 01_cdc_constrained]
    report_exceptions -coverage -file [file join $output reports 01_cdc_constrained exception_coverage.rpt]
    write_checkpoint [file join $output kv260_cdc_constrained_placed.dcp]

    # Insert data-path delay to reduce real hold violations before routing.
    # No register retiming, clock bypass, or artificial multicycle exemptions.
    puts "KV260_TIMING_RETRY_STAGE=AGGRESSIVE_HOLD_FIX"
    phys_opt_design -aggressive_hold_fix
    kv260_retry::timing_reports [file join $output reports 02_hold_optimized]
    write_checkpoint [file join $output kv260_hold_optimized.dcp]

    # First try the normal router after CDC constraints and hold optimization.
    # Do not disable the router's hold-expansion bailout in this attempt.
    puts "KV260_TIMING_RETRY_STAGE=ROUTE"
    route_design
    write_checkpoint [file join $output kv260_timing_retry_routed.dcp]
    set final [file join $output reports 03_routed]
    kv260_retry::timing_reports $final
    report_route_status -file [file join $final route_status.rpt]
    report_cdc -details -all_checks_per_endpoint -file [file join $final cdc_details.rpt]
    report_drc -file [file join $final drc.rpt]
    report_methodology -file [file join $final methodology.rpt]
    check_timing -verbose -file [file join $final check_timing.rpt]
    report_utilization -file [file join $final utilization.rpt]
    report_clocks -file [file join $final clocks.rpt]
    report_exceptions -coverage -file [file join $final exception_coverage.rpt]
    set setup [kv260_retry::worst_slack max]
    set hold [kv260_retry::worst_slack min]
    set result [open [file join $output result.txt] w]
    puts $result "SETUP_WORST_SLACK_NS=$setup"
    puts $result "HOLD_WORST_SLACK_NS=$hold"
    puts $result "JTAG_DATAPATH_BUDGET_NS=$budget"
    puts $result "REVIEW_ROUTE_STATUS_DRC_CDC_AND_UNCONSTRAINED_PATHS=1"
    puts $result "THIS_RESULT_IS_NOT_FPGA_SIGNOFF=1"
    close $result
    puts "KV260_TIMING_RETRY_ROUTE_DONE"
    puts "SETUP_WORST_SLACK_NS=$setup"
    puts "HOLD_WORST_SLACK_NS=$hold"
    close_design
}

if {[catch {kv260_retry::main {*}$argv} err options]} {
    puts stderr "KV260_TIMING_RETRY_FAILED: $err"
    if {[dict exists $options -errorinfo]} {puts stderr [dict get $options -errorinfo]}
    exit 1
}
exit 0
