# Runs in the parent reporting session and as impl_1 pre-opt hook.
# Operating mode: fixed MMCM clocks, all PULP clock bypasses disabled.
proc kv260_post_synth_constraints {} {
    if {![info exists ::kv260_ps_ref_hz] || ![string is integer -strict $::kv260_ps_ref_hz] || $::kv260_ps_ref_hz <= 0} {
        error "Actual PS reference frequency missing; use the project-generated pre-opt hook."
    }
    set expected_period [expr {1.0e9 / $::kv260_ps_ref_hz}]
    set ps [get_cells -hierarchical -quiet -filter {REF_NAME == PS8}]
    if {[llength $ps] != 1} {error "Expected one PS8 primitive, found [llength $ps]."}
    set ps_clock_pin [get_pins -quiet -of_objects $ps -filter {REF_PIN_NAME == "PLCLK[0]"}]
    if {[llength $ps_clock_pin] != 1} {error {PS8 PLCLK[0] pin not found.}}
    set ps_clock [get_clocks -quiet -of_objects $ps_clock_pin]
    if {[llength $ps_clock] == 0} {
        create_clock -name kv260_ps_ref_clk -period $expected_period $ps_clock_pin
        set ps_clock [get_clocks kv260_ps_ref_clk]
    }
    if {[llength $ps_clock] != 1} {error "Ambiguous PS PLCLK0 clock: $ps_clock"}
    if {abs([get_property PERIOD $ps_clock] - $expected_period) > 0.01} {
        error "PS PLCLK0 period differs from configuration: PERIOD=[get_property PERIOD $ps_clock], EXPECTED=$expected_period"
    }
    # All three bypass inputs share this legacy JTAG control after constant
    # propagation. Query its driver if rebuilt synthesis renamed input pins.
    set bypass_net [get_nets -hierarchical -quiet -filter {NAME =~ *s_jtag_global_clk_byp_en}]
    set drivers {}
    if {[llength $bypass_net] > 0} {
        set drivers [get_pins -quiet -of_objects $bypass_net -filter {DIRECTION == OUT}]
    }
    if {[llength $drivers] > 0} {
        set_case_analysis 0 $drivers
        puts "KV260_JTAG_CLOCK_BYPASS_DISABLED_AT=$drivers"
    } else {
        foreach name {soc_clk_byp_en_i per_clk_byp_en_i slow_clk_byp_en_i} {
            set pin [get_pins -quiet i_pulpissimo/i_clock_gen/$name]
            if {[llength $pin] == 1} {
                set_case_analysis 0 $pin
            } else {
                error "Fixed-clock mode pin missing: i_pulpissimo/i_clock_gen/$name"
            }
        }
    }

    set source [get_pins -quiet i_pulpissimo/i_clock_gen/i_slow_clk_mngr/inst/mmcme4_adv_inst/CLKOUT0]
    set target [get_pins -quiet i_pulpissimo/i_clock_gen/i_slow_clk_div/s_slow_clock]
    if {[llength $source] != 1 || [llength $target] != 1} {
        error "Slow divider/source hierarchy differs from reviewed design. Inspect slow-clock pins."
    }
    set master [get_clocks -quiet -of_objects $source]
    if {[llength $master] != 1} {error "Slow MMCM clock ambiguous: $master"}
    if {[llength [get_clocks -quiet pulp_slow_clk]] == 0} {
        create_generated_clock -name pulp_slow_clk -source $source \
            -master_clock $master -divide_by 256 -add $target
    }

    # No blanket clock-group cuts here. JTAG/RTC CDC and asynchronous I/O stay
    # visible until the routed reports establish the necessary exceptions.
    # In particular the 16 MHz and 10 MHz outputs remain related clocks.
    puts "KV260_FIXED_CLOCK_MODE_CONSTRAINTS_APPLIED"
}
kv260_post_synth_constraints
