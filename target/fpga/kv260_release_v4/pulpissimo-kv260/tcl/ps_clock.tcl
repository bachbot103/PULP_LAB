proc kv260_create_ps_clock {} {
    create_bd_design kv260_ps
    set definitions [get_ipdefs -quiet xilinx.com:ip:zynq_ultra_ps_e:*]
    if {[llength $definitions] != 1} {error "Zynq UltraScale+ PS IP missing or ambiguous: $definitions"}
    set ps [create_bd_cell -type ip -vlnv [get_property VLNV $definitions] ps_0]
    apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e \
        -config {apply_board_preset "1"} $ps
    set configuration [list \
        CONFIG.PSU__FPGA_PL0_ENABLE 1 \
        CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ 100.0 \
        CONFIG.PSU__USE__M_AXI_GP0 0 \
        CONFIG.PSU__USE__M_AXI_GP1 0 \
        CONFIG.PSU__USE__M_AXI_GP2 0 \
        CONFIG.PSU__USE__IRQ0 0 \
        CONFIG.PSU__USE__IRQ1 0 \
        CONFIG.PSU__GPIO_EMIO__PERIPHERAL__ENABLE 0]
    foreach key {PSU__USE__S_AXI_GP0 PSU__USE__S_AXI_GP1 PSU__USE__S_AXI_GP2 PSU__USE__S_AXI_GP3 PSU__USE__S_AXI_GP4 PSU__USE__S_AXI_GP5 PSU__USE__S_AXI_GP6 PSU__USE__S_AXI_ACE PSU__USE__S_AXI_ACP} {
        lappend configuration CONFIG.$key 0
    }
    set_property -dict $configuration $ps
    foreach name {pl_clk0 pl_resetn0} {
        if {[llength [get_bd_pins -quiet ps_0/$name]] != 1} {
            error "PS output ps_0/$name missing after board preset; inspect PS configuration."
        }
    }
    # Refresh PS clock metadata before exporting the clock. A requested
    # 100 MHz can become 99.999001 MHz with the SOM clock/PLL divisors.
    validate_bd_design
    set ps_clock_pin [get_bd_pins ps_0/pl_clk0]
    set actual_hz [get_property CONFIG.FREQ_HZ $ps_clock_pin]
    if {![string is integer -strict $actual_hz] || $actual_hz <= 0} {
        error "Invalid PS PLCLK0 frequency metadata: '$actual_hz'"
    }
    if {abs($actual_hz - 100000000.0) > 100000.0} {
        error "PS PLCLK0 frequency unexpectedly far from 100 MHz: $actual_hz Hz"
    }
    create_bd_port -dir O -type clk pl_clk0_o
    set_property CONFIG.FREQ_HZ $actual_hz [get_bd_ports pl_clk0_o]
    create_bd_port -dir O -type rst pl_resetn0_o
    set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports pl_resetn0_o]
    connect_bd_net [get_bd_pins ps_0/pl_clk0] [get_bd_ports pl_clk0_o]
    connect_bd_net [get_bd_pins ps_0/pl_resetn0] [get_bd_ports pl_resetn0_o]
    validate_bd_design
    save_bd_design
    set bd [get_files -quiet */kv260_ps.bd]
    if {[llength $bd] != 1} {error "Expected one kv260_ps block design."}
    set_property generate_synth_checkpoint false $bd
    generate_target all $bd
    set wrappers [make_wrapper -files $bd -top]
    add_files -norecurse $wrappers
    puts "KV260_PS_ACTUAL_FREQ_HZ=$actual_hz"
    puts "KV260_PS_CLOCK_BD_CREATED"
    return $actual_hz
}
