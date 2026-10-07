# KV260 v4. Clock bypass is disabled by board RTL, not by case analysis.
# No pad-mux case analysis and no DRC/CDC waivers.
namespace eval kv260_v4 {}
proc kv260_v4::one_cell {name} {
    set cells [get_cells -quiet -hierarchical -filter [format {NAME == "%s"} $name]]
    if {[llength $cells] != 1} {error "Expected one cell: $name"}
    return $cells
}
proc kv260_v4::one_pin {cell ref} {
    set pins [get_pins -quiet -of_objects $cell -filter [format {REF_PIN_NAME == "%s"} $ref]]
    if {[llength $pins] != 1} {error "Expected one $ref pin on $cell"}
    return $pins
}
proc kv260_v4::clock_at {pin} {
    set clocks [get_clocks -quiet -of_objects $pin]
    if {[llength $clocks] != 1} {error "Expected one clock at $pin: $clocks"}
    return $clocks
}
proc kv260_post_synth_constraints {} {
    if {![info exists ::kv260_ps_ref_hz] || ![string is integer -strict $::kv260_ps_ref_hz] || $::kv260_ps_ref_hz <= 0} {
        error "Use the project-generated hook with the actual PS clock frequency."
    }
    set ps [get_cells -quiet -hierarchical -filter {REF_NAME == PS8}]
    if {[llength $ps] != 1} {error "Expected one PS8 primitive."}
    set ps_pin [kv260_v4::one_pin $ps {PLCLK[0]}]
    set ps_clk [get_clocks -quiet -of_objects $ps_pin]
    set expected [expr {1.0e9 / $::kv260_ps_ref_hz}]
    if {[llength $ps_clk] == 0} {
        create_clock -name kv260_ps_ref_clk -period $expected $ps_pin
        set ps_clk [get_clocks kv260_ps_ref_clk]
    }
    if {[llength $ps_clk] != 1 || abs([get_property PERIOD $ps_clk]-$expected) > 0.01} {
        error "PS clock metadata does not match configured PLCLK0."
    }
    set base i_pulpissimo/i_clock_gen
    set soc_pin [get_pins -quiet $base/i_clk_manager/inst/mmcme4_adv_inst/CLKOUT0]
    set per_pin [get_pins -quiet $base/i_clk_manager/inst/mmcme4_adv_inst/CLKOUT1]
    set slow_pin [get_pins -quiet $base/i_slow_clk_mngr/inst/mmcme4_adv_inst/CLKOUT0]
    foreach pin [list $soc_pin $per_pin $slow_pin] {
        if {[llength $pin] != 1} {error "MMCM hierarchy differs from reviewed target."}
    }
    set soc [kv260_v4::clock_at $soc_pin]
    set per [kv260_v4::clock_at $per_pin]
    set slow_master [kv260_v4::clock_at $slow_pin]
    if {abs([get_property PERIOD $soc]-62.5)>0.2 || abs([get_property PERIOD $per]-100.0)>0.2} {
        error "Unexpected SoC/peripheral frequency."
    }
    set jtag [get_clocks -quiet pulp_jtag_clk]
    if {[llength $jtag] != 1 || abs([get_property PERIOD $jtag]-1000.0)>0.01} {
        error "Initial JTAG contract must be 1 MHz."
    }
    # /256 is fixed in the FPGA adapter. Clock at FF Q covers gate-status FF
    # and downstream buffers; the v3 clock after buffers missed this FF.
    set div_cell [kv260_v4::one_cell $base/i_slow_clk_div/t_ff1_q_reg]
    set div_q [kv260_v4::one_pin $div_cell Q]
    if {[llength [get_clocks -quiet pulp_slow_clk]] == 0} {
        create_generated_clock -name pulp_slow_clk -source $slow_pin \
            -master_clock $slow_master -divide_by 256 $div_q
    }
    # Match SoC/peripheral policy in the exercise Zybo XDC. Same-domain
    # CPU/HWPE timing remains checked. CDC reports are NOT waived.
    set_clock_groups -name kv260_soc_per_async -asynchronous -group $soc -group $per
    # Keep reviewed bundled-data bounds for JTAG. Do not add the original
    # blanket JTAG clock group, which would override these max delays.
    set budget [expr {min([get_property PERIOD $soc],[get_property PERIOD $jtag])/2.0}]
    set_max_delay -datapath_only $budget -from $jtag -to $soc
    set_max_delay -datapath_only $budget -from $soc -to $jtag
    set lint i_pulpissimo/i_soc_domain/i_pulp_soc/i_lint_jtag/dbg_module_i/i_dbg_lint/lint_biu_i
    set syncs {}
    foreach leaf {str_sync_wbff1_reg str_sync_wbff2_reg rdy_sync_tff1_reg rdy_sync_tff2_reg} {
        lappend syncs [kv260_v4::one_cell $lint/$leaf]
    }
    set slow_base i_pulpissimo/i_soc_domain/i_pulp_soc/soc_peripherals_i/i_ref_clk_sync/i_pulp_sync
    set first [kv260_v4::one_cell [format {%s/r_reg_reg[0]} $slow_base]]
    lappend syncs $first [kv260_v4::one_cell [format {%s/r_reg_reg[1]} $slow_base]]
    foreach cell $syncs {
        if {![string match FD* [get_property REF_NAME $cell]]} {error "Expected synchronizer flip-flop: $cell"}
    }
    set_property ASYNC_REG TRUE $syncs
    set_false_path -to [kv260_v4::one_pin $first D]
    foreach pattern {
        */i_apb_adv_timer/u_tim*/u_in_stage/r_ls_clk_sync_reg*
        */i_apb_timer_unit/s_ref_clk*
        */u_evnt_gen/r_ls_sync_reg*
    } {
        set cells [get_cells -quiet -hierarchical -filter [format {NAME =~ %s && REF_NAME =~ FD*} $pattern]]
        if {[llength $cells]>0} {set_property ASYNC_REG TRUE $cells}
    }
    puts "KV260_SOC_PER_POLICY=EXERCISE_ASYNCHRONOUS"
    puts "KV260_JTAG_DATAPATH_BUDGET_NS=$budget"
    puts "KV260_SLOW_CLOCK_ROOT=$div_q"
    puts "KV260_SLOW_FIRST_STAGE_EXCEPTION=[kv260_v4::one_pin $first D]"
    puts "KV260_PAD_CASE_ANALYSIS_USED=0"
    puts "KV260_V4_CONSTRAINTS_APPLIED"
}
kv260_post_synth_constraints
