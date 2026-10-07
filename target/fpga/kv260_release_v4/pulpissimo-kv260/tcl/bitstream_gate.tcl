# Generation gate for the first JTAG/UART + internal-L2/HWPE lab image.
# This does not constitute full peripheral or CDC signoff.
namespace eval kv260_gate {}
proc kv260_gate::read_file {path} {
    set h [open $path r]; set value [read $h]; close $h; return $value
}
proc kv260_gate::summary {text} {
    set start [string first {| Design Timing Summary} $text]
    if {$start < 0} {error "Cannot find Design Timing Summary; refusing to infer pass."}
    foreach line [split [string range $text $start end] \n] {
        set values [regexp -all -inline {\S+} $line]
        if {[llength $values] != 12} {continue}
        set numeric 1
        foreach v $values {if {![string is double -strict $v]} {set numeric 0; break}}
        if {$numeric} {
            return [dict create WNS [lindex $values 0] SETUP_FAIL [lindex $values 2] \
                WHS [lindex $values 4] HOLD_FAIL [lindex $values 6] \
                WPWS [lindex $values 8] PULSE_FAIL [lindex $values 10]]
        }
    }
    error "Cannot parse timing summary; refusing bitstream generation."
}
proc kv260_gate::severe_drc {text} {
    set severe {}
    foreach line [split $text \n] {
        if {[regexp {^\|\s*([^|]+)\|\s*(Error|Critical Warning)\s*\|} $line -> rule severity]} {
            lappend severe [list [string trim $rule] $severity]
        }
    }
    return $severe
}
proc kv260_gate::coverage_scope {text} {
    # Only the retained, physically unavailable HyperBus and camera interfaces
    # may remain outside clock coverage for this first lab image. Preserve all
    # such entries in reports; do not add timing waivers to hide them.
    set problem {}
    set allowed {}
    set section {}
    set expected {}
    set observed [dict create no_clock 0 unconstrained_internal_endpoints 0]
    foreach line [split $text \n] {
        if {[regexp {^[0-9]+\. checking ([a-z_]+) \(([0-9]+)\)} $line -> name count]} {
            set section $name
            if {$name in {no_clock unconstrained_internal_endpoints}} {dict set expected $name $count}
        }
        if {$section ni {no_clock unconstrained_internal_endpoints}} {continue}
        set line [string trim $line]
        if {![regexp {^[[:alnum:]_][^[:space:]]*/[^[:space:]]+$} $line]} {continue}
        dict incr observed $section
        if {[regexp {/i_udma_subsystem/(hyper|cpi)\[} $line]} {
            lappend allowed [list $section $line]
        } else {
            lappend problem [list $section $line]
        }
    }
    foreach name {no_clock unconstrained_internal_endpoints} {
        if {![dict exists $expected $name] || [dict get $expected $name] != [dict get $observed $name]} {
            lappend problem [list PARSE_ERROR "Cannot account for all $name entries"]
        }
    }
    return [dict create allowed $allowed problem $problem]
}
proc kv260_gate::check {reports output} {
    set timing [kv260_gate::read_file [file join $reports routed_timing_summary.rpt]]
    set check [kv260_gate::read_file [file join $reports routed_check_timing.rpt]]
    set drc [kv260_gate::read_file [file join $reports routed_drc.rpt]]
    set bit_drc [kv260_gate::read_file [file join $reports bitstream_drc.rpt]]
    set method [kv260_gate::read_file [file join $reports routed_methodology.rpt]]
    set routing [kv260_gate::read_file [file join $reports routed_route_status.rpt]]
    set metrics [kv260_gate::summary $timing]
    set reasons {}
    foreach key {WNS WHS WPWS} {
        if {[dict get $metrics $key] < 0} {lappend reasons "$key is negative"}
    }
    foreach key {SETUP_FAIL HOLD_FAIL PULSE_FAIL} {
        if {[dict get $metrics $key] != 0} {lappend reasons "$key is nonzero"}
    }
    # Also catch tiny negative slack that might round to 0.000 in reports.
    foreach type {max min} {
        if {[llength [get_timing_paths -quiet -delay_type $type -max_paths 1 -nworst 1 -slack_lesser_than 0.0]]>0} {
            lappend reasons "Negative $type timing path remains"
        }
    }
    foreach text [list $drc $bit_drc] {
        if {[llength [kv260_gate::severe_drc $text]]>0} {
            lappend reasons "Error/Critical Warning in DRC"
        }
    }
    if {[string first TIMING-13 $method]>=0} {lappend reasons "Path segmentation TIMING-13 remains"}
    if {![regexp {nets with routing errors\.+\s*:\s*([0-9]+)} $routing -> errors] || $errors != 0} {
        lappend reasons "Routing errors present or routing status unrecognized"
    }
    if {![regexp {routable nets\.+\s*:\s*([0-9]+)} $routing -> routable] ||
        ![regexp {fully routed nets\.+\s*:\s*([0-9]+)} $routing -> routed] ||
        $routable <= 0 || $routable != $routed} {
        lappend reasons "Design not fully routed"
    }
    set scope [kv260_gate::coverage_scope $check]
    if {[llength [dict get $scope problem]]>0} {
        lappend reasons "Clock/endpoint coverage gap outside unsupported HyperBus/camera"
    }
    kv260_write [file join $reports clock_coverage_outside_scope.tsv] [join [dict get $scope allowed] \n]
    kv260_write [file join $reports clock_coverage_blockers.tsv] [join [dict get $scope problem] \n]
    set status [expr {[llength $reasons]==0 ? "PASS_FOR_LAB_IMAGE" : "BLOCKED"}]
    kv260_write [file join $output bitstream_gate.txt] \
        "STATUS=$status\nMETRICS=$metrics\nREASONS=[join $reasons {; }]\nPAD_CASE_ANALYSIS_USED=0\nSOC_PER_POLICY=EXERCISE_ASYNCHRONOUS\nUNSUPPORTED_PERIPHERAL_COVERAGE_ENTRIES=[llength [dict get $scope allowed]]\nFULL_CDC_SIGNOFF=0\nFULL_PERIPHERAL_SIGNOFF=0\nHARDWARE_TESTED=0"
    if {[llength $reasons]>0} {error "Bitstream gate blocked: [join $reasons {; }]. See reports and bitstream_gate.txt."}
    return $metrics
}
