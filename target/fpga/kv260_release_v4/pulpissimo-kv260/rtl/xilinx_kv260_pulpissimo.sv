// KV260 board integration. Exercise RTL is kept in the existing source stage.
module xilinx_kv260_pulpissimo (
  input wire pulp_reset_n,
  input wire pulp_jtag_tck,
  input wire pulp_jtag_tms,
  input wire pulp_jtag_tdi,
  input wire pulp_jtag_trst_n,
  output wire pulp_jtag_tdo,
  inout wire pulp_uart_tx_pad,
  inout wire pulp_uart_rx_pad
);
  wire ps_ref_clk;
  wire ps_reset_n;
  wire pulp_jtag_tck_buf;
  wire pulp_global_reset_n = ps_reset_n & pulp_reset_n;
  wire bootsel0 = 1'b0;
  wire bootsel1 = 1'b0;
  wire clock_bypass = 1'b0;
  wire [31:2] unused_io;

  // E12 is an HDGC input: it must reach the clock network through BUFGCE
  // before driving the BUFGCTRLs inferred from the PULP JTAG clock muxes.
  // Keep this buffer during optimization; CE is permanently enabled.
  (* DONT_TOUCH = "TRUE" *)
  BUFGCE #(
    .CE_TYPE("SYNC"),
    .IS_CE_INVERTED(1'b0),
    .IS_I_INVERTED(1'b0),
    .SIM_DEVICE("ULTRASCALE_PLUS")
  ) i_jtag_clk_buf (
    .I(pulp_jtag_tck),
    .CE(1'b1),
    .O(pulp_jtag_tck_buf)
  );

  // Dedicated PS MIO/DDR connections are part of the SOM board preset.
  // Software initialization of PS clocks/resets is required on real hardware.
  kv260_ps_wrapper i_ps_clock (
    .pl_clk0_o(ps_ref_clk),
    .pl_resetn0_o(ps_reset_n)
  );

  pulpissimo #(
    .CORE_TYPE(3),
    .USE_FPU(1'b0),
    .USE_HWPE(1'b1),
    .SIM_STDOUT(1'b0)
  ) i_pulpissimo (
    .pad_ref_clk(ps_ref_clk),
    .pad_reset_n(pulp_global_reset_n),
    .pad_clk_byp_en(clock_bypass),
    .pad_bootsel0(bootsel0),
    .pad_bootsel1(bootsel1),
    .pad_jtag_tck(pulp_jtag_tck_buf),
    .pad_jtag_tms(pulp_jtag_tms),
    .pad_jtag_tdi(pulp_jtag_tdi),
    .pad_jtag_tdo(pulp_jtag_tdo),
    .pad_jtag_trstn(pulp_jtag_trst_n),
    .pad_hyper_csn(),
    .pad_hyper_reset_n(),
    .pad_hyper_ck(),
    .pad_hyper_ckn(),
    .pad_hyper_dq(),
    .pad_hyper_rwds(),
    .pad_io({unused_io, pulp_uart_rx_pad, pulp_uart_tx_pad})
  );
endmodule
