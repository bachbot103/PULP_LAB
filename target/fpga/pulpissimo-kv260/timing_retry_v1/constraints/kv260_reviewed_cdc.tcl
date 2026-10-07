# Candidate constraints for the reviewed KV260 v3 checkpoint, Vivado 2022.2.
# No CDC waivers, clock groups, multicycle constraints, or RTL changes.
namespace eval kv260_retry {}

proc kv260_retry::one_clock {name expected_period tolerance} {
    set obj [get_clocks -quiet $name]
    if {[llength $obj] != 1} {error "Expected exactly one clock: $name"}
    set period [get_property PERIOD $obj]
    if {abs($period - $expected_period) > $tolerance} {
        error "Unexpected $name period: $period ns"
    }
    return $obj
}

proc kv260_retry::one_cell {name} {
    # Exact filter comparison also handles literal brackets in register names.
    set obj [get_cells -quiet -hierarchical -filter [format {NAME == "%s"} $name]]
    if {[llength $obj] != 1} {error "Expected exactly one cell: $name"}
    return $obj
}

proc kv260_retry::apply_cdc {} {
    set soc [kv260_retry::one_clock clk_out1_xilinx_clk_mngr 62.515 0.05]
    set per [kv260_retry::one_clock clk_out2_xilinx_clk_mngr 100.024 0.05]
    set jtag [kv260_retry::one_clock pulp_jtag_clk 1000.0 0.01]
    set slow [kv260_retry::one_clock pulp_slow_clk 30517.268 2.0]
    set cpu [kv260_retry::one_cell {i_pulpissimo/i_soc_domain/i_pulp_soc/fc_subsystem_i/FC_CORE.FC_CORE_i/sleep_unit_i/core_clock_gate_i/i_core_clock_buffer}]
    if {[get_property REF_NAME $cpu] ne "BUFGCE"} {
        error "Unexpected CPU clock buffer primitive"
    }

    set lint {i_pulpissimo/i_soc_domain/i_pulp_soc/i_lint_jtag/dbg_module_i/i_dbg_lint/lint_biu_i}
    set sync_cells {}
    foreach leaf {str_sync_wbff1_reg str_sync_wbff2_reg rdy_sync_tff1_reg rdy_sync_tff2_reg} {
        set sync_cells [concat $sync_cells [kv260_retry::one_cell "$lint/$leaf"]]
    }
    set slow_base {i_pulpissimo/i_soc_domain/i_pulp_soc/soc_peripherals_i/i_ref_clk_sync/i_pulp_sync}
    set slow_first [kv260_retry::one_cell "$slow_base/r_reg_reg\[0\]"]
    set sync_cells [concat $sync_cells $slow_first]
    set sync_cells [concat $sync_cells [kv260_retry::one_cell "$slow_base/r_reg_reg\[1\]"]]
    foreach cell $sync_cells {
        if {![string match FD* [get_property REF_NAME $cell]]} {
            error "Expected a flip-flop synchronizer: $cell"
        }
    }
    set slow_d [get_pins -quiet -of_objects $slow_first -filter {REF_PIN_NAME == D}]
    if {[llength $slow_d] != 1} {error "Missing slow clock first-stage D pin"}

    # LINT and DMI use a bundled-data request/acknowledge protocol.
    # Half the faster clock period is a conservative candidate datapath budget.
    # This bounds delay; it does not prove metastability or protocol correctness.
    # Legacy JTAG configuration/status is still subject to CDC review. Configure
    # legacy control while the CPU is halted/reset, then hold it stable.
    # In particular, legacy clock bypass must remain zero as in the v3 hook.
    set budget [expr {min([get_property PERIOD $soc], [get_property PERIOD $jtag]) / 2.0}]
    set_property ASYNC_REG TRUE $sync_cells
    set_max_delay -datapath_only $budget -from $jtag -to $soc
    set_max_delay -datapath_only $budget -from $soc -to $jtag

    # The divided reference clock enters the known two-flop synchronizer.
    # Limit ONLY its first-stage input, not every slow-clock crossing.
    set_max_delay -datapath_only $budget -from $slow -to $slow_d
    puts "KV260_CDC_DATAPATH_BUDGET_NS=$budget"
    puts "KV260_ASYNC_REG_CELLS=[llength $sync_cells]"
    puts "KV260_SOC_PER_TIMING_REMAINS_RELATED=1"
    return $budget
}
