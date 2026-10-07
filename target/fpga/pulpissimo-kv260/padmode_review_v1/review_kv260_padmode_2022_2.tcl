# Diagnostic STA only. No synthesis, optimization, routing, bitstream or hardware access.
# Usage: -tclargs RETRY_ROUTED_DCP NEW_OUTPUT_DIRECTORY
namespace eval kv260_padmode {}

proc kv260_padmode::one_cell {name} {
    set obj [get_cells -quiet -hierarchical -filter [format {NAME == "%s"} $name]]
    if {[llength $obj] != 1} {error "Expected one cell: $name"}
    return $obj
}
proc kv260_padmode::one_pin {cell ref} {
    set obj [get_pins -quiet -of_objects $cell -filter [format {REF_PIN_NAME == %s} $ref]]
    if {[llength $obj] != 1} {error "Expected one $ref pin on $cell"}
    return $obj
}
proc kv260_padmode::fix_slow_boundary {} {
    set soc [get_clocks -quiet clk_out1_xilinx_clk_mngr]
    if {[llength $soc] != 1 || abs([get_property PERIOD $soc]-62.515) > 0.05} {
        error "Unexpected SoC clock"
    }
    set first [kv260_padmode::one_cell {i_pulpissimo/i_soc_domain/i_pulp_soc/soc_peripherals_i/i_ref_clk_sync/i_pulp_sync/r_reg_reg[0]}]
    set buffer [kv260_padmode::one_cell {i_pulpissimo/i_clock_gen/i_slow_clk_div/i_clk_bypass_mux/i_BUFGMUX}]
    if {[get_property REF_NAME $buffer] ne "BUFGCTRL"} {error "Unexpected slow clock buffer primitive"}
    set source [kv260_padmode::one_pin $buffer O]
    set dest [kv260_padmode::one_pin $first D]
    # This is a clock waveform used AS DATA at a synchronizer input. The source
    # is a buffer output, not a register clocked by pulp_slow_clk. The previous
    # -from [get_clocks pulp_slow_clk] matched zero endpoints in the user report.
    # Use the explicit source pin; preserve first-to-second-stage synchronous STA.
    set budget [expr {floor([get_property PERIOD $soc]*500.0)/1000.0}]
    set_max_delay -datapath_only $budget -from $source -to $dest
    puts "KV260_SLOW_PIN_BOUNDARY_BUDGET_NS=$budget"
}

proc kv260_padmode::pad_pin_map {} {
    set base {i_pulpissimo/i_padframe/i_pulpissimo_pads/i_all_pads/i_all_pads_muxer/i_regfile}
    set objs [get_cells -quiet -hierarchical -filter {NAME =~ */i_regfile/u_pad_io*_mux_sel/q_reg*}]
    set result [dict create]
    foreach cell $objs {
        set name [get_property NAME $cell]
        set tail [string range $name [expr {[string length $base]+1}] end]
        if {![string equal [string range $name 0 [expr {[string length $base]-1}]] $base]} {continue}
        if {![regexp {^u_pad_io([0-9][0-9])_mux_sel/q_reg\[([0-5])\]$} $tail -> pad bit]} {continue}
        scan $pad %d index
        if {$index < 0 || $index > 31} {error "Unexpected pad index: $index"}
        if {![string match FD* [get_property REF_NAME $cell]]} {error "Expected pad mux FF: $name"}
        if {[dict exists $result $index $bit]} {error "Duplicate pad mux bit: $index/$bit"}
        dict set result $index $bit [kv260_padmode::one_pin $cell Q]
    }
    # Validate every pad/bit BEFORE setting any case-analysis constraints.
    for {set pad 0} {$pad < 32} {incr pad} {
        for {set bit 0} {$bit < 6} {incr bit} {
            if {![dict exists $result $pad $bit]} {error "Missing pad mux FF: pad=$pad bit=$bit"}
        }
    }
    return $result
}

proc kv260_padmode::apply_mode {mode out} {
    set pins [kv260_padmode::pad_pin_map]
    set plan {}
    for {set pad 0} {$pad < 32} {incr pad} {
        if {$mode eq "unused_gpio" && $pad < 2} {continue}
        set value 14
        if {$mode eq "uart" && $pad == 0} {set value 57}
        if {$mode eq "uart" && $pad == 1} {set value 56}
        for {set bit 0} {$bit < 6} {incr bit} {
            lappend plan [list [dict get $pins $pad $bit] [expr {($value >> $bit) & 1}] $pad $bit $value]
        }
    }
    set manifest [open [file join $out pad_case_analysis.tsv] w]
    puts $manifest "PAD\tBIT\tMUX_VALUE\tCASE_BIT\tQ_PIN"
    foreach row $plan {
        lassign $row pin value pad bit mux
        set_case_analysis $value $pin
        puts $manifest "$pad\t$bit\t$mux\t$value\t$pin"
    }
    close $manifest
    puts "KV260_PADMODE=$mode CASE_BITS=[llength $plan]"
}

proc kv260_padmode::reports {out detailed} {
    report_timing_summary -delay_type min_max -report_unconstrained -max_paths 10 -file [file join $out timing_summary.rpt]
    report_timing -delay_type max -max_paths 20 -nworst 1 -path_type full_clock_expanded -file [file join $out setup_paths.rpt]
    report_timing -delay_type min -max_paths 10 -nworst 1 -path_type full_clock_expanded -file [file join $out hold_paths.rpt]
    report_clock_interaction -delay_type max -file [file join $out clock_interaction_setup.rpt]
    report_clock_interaction -delay_type min -file [file join $out clock_interaction_hold.rpt]
    report_exceptions -coverage -file [file join $out exception_coverage.rpt]
    set table [open [file join $out failing_setup_endpoints.tsv] w]
    puts $table "SLACK_NS\tSTARTPOINT_PIN\tENDPOINT_PIN"
    set failures [get_timing_paths -quiet -delay_type max -slack_lesser_than 0 -max_paths 10000 -nworst 1]
    foreach path $failures {
        puts $table "[get_property SLACK $path]\t[get_property STARTPOINT_PIN $path]\t[get_property ENDPOINT_PIN $path]"
    }
    close $table
    set result [open [file join $out result.txt] w]
    foreach {type label} {max SETUP min HOLD} {
        set worst [get_timing_paths -quiet -delay_type $type -max_paths 1 -nworst 1]
        set slack NO_TIMED_PATH
        if {[llength $worst] > 0} {set slack [get_property SLACK [lindex $worst 0]]}
        puts $result "${label}_WORST_SLACK_NS=$slack"
    }
    puts $result "FAILING_SETUP_ENDPOINTS_COLLECTED=[llength $failures]"
    puts $result "COLLECTION_LIMIT=10000"
    puts $result "THIS_MODE_ANALYSIS_IS_NOT_HARDWARE_SIGNOFF=1"
    close $result
    if {$detailed} {
        check_timing -verbose -file [file join $out check_timing.rpt]
        report_cdc -details -all_checks_per_endpoint -file [file join $out cdc_details.rpt]
        report_methodology -file [file join $out methodology.rpt]
        report_drc -file [file join $out drc.rpt]
        report_route_status -file [file join $out route_status.rpt]
    }
}

proc kv260_padmode::main {args} {
    if {[llength $args] != 2} {error "Usage: -tclargs RETRY_ROUTED_DCP NEW_OUTPUT_DIRECTORY"}
    if {[version -short] ne "2022.2"} {error "Use Vivado 2022.2"}
    set input [file normalize [lindex $args 0]]
    set output [file normalize [lindex $args 1]]
    if {![file isfile $input] || [file tail $input] ne "kv260_timing_retry_routed.dcp"} {
        error "Use kv260_timing_retry_routed.dcp from the completed retry"
    }
    if {[file exists $output]} {error "Choose a new output directory"}
    set parent [file split [string tolower [file dirname $input]]]
    set child [file split [string tolower $output]]
    if {[lrange $child 0 [expr {[llength $parent]-1}]] eq $parent || [lrange $parent 0 [expr {[llength $child]-1}]] eq $child} {
        error "Output must be outside the input checkpoint directory"
    }
    file mkdir $output
    set ctx [open [file join $output review_context.txt] w]
    puts $ctx "VIVADO=[version -short]\nINPUT_CHECKPOINT=$input\nSOURCE_RTL_MODIFIED=0\nINPUT_CHECKPOINT_MODIFIED=0\nSYNTHESIS_LAUNCHED=0\nROUTING_LAUNCHED=0\nBITSTREAM_GENERATED=0\nCASE_ANALYSIS_ONLY_IN_TEMPORARY_DESIGN_MEMORY=1"
    close $ctx
    # Reopen the original routed checkpoint for each stage, so case constraints
    # from one mode never leak into the next mode. Original CDC constraints stay.
    foreach {stage mode detailed} {
        00_retry_original original 0
        01_slow_pin_boundary slow_only 0
        02_unused_pads_gpio unused_gpio 1
        03_reset_gpio reset_gpio 0
        04_uart_runtime uart 1
    } {
        puts "KV260_PADMODE_STAGE=$stage"
        open_checkpoint $input
        if {[get_property PART [current_design]] ne "xck26-sfvc784-2LV-c"} {error "Unexpected FPGA part"}
        set dir [file join $output reports $stage]
        file mkdir $dir
        if {$mode ne "original"} {kv260_padmode::fix_slow_boundary}
        if {$mode ni {original slow_only}} {kv260_padmode::apply_mode $mode $dir}
        kv260_padmode::reports $dir $detailed
        close_design
    }
    puts "KV260_PADMODE_REVIEW_DONE"
}
if {[catch {kv260_padmode::main {*}$argv} err opts]} {
    puts stderr "KV260_PADMODE_REVIEW_FAILED: $err"
    if {[dict exists $opts -errorinfo]} {puts stderr [dict get $opts -errorinfo]}
    exit 1
}
exit 0
