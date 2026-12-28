# ==============================================================================
# MNX-8 SKY130 HD Synopsys Design Constraints (SDC)
# Target Design : processor_top (asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v)
# Library       : sky130_fd_sc_hd__tt_025C_1v80.lib (Units: ns, pF)
# ==============================================================================

# Configurable provisional clock period (ns).
# 50.0 ns (20 MHz) is a conservative provisional engineering assumption,
# NOT a verified Fmax or sign-off timing target.
if {![info exists ::env(MNX8_CLK_PERIOD)]} {
    set CLK_PERIOD 50.0
} else {
    set CLK_PERIOD $::env(MNX8_CLK_PERIOD)
}

# 1. Primary Clock Definition
create_clock -name clk -period $CLK_PERIOD [get_ports clk]

# Pre-CTS clock uncertainty (jitter + assumed skew margin) and transition
set_clock_uncertainty -setup 0.25 [get_clocks clk]
set_clock_uncertainty -hold  0.10 [get_clocks clk]
set_clock_transition  0.15 [get_clocks clk]

# 2. Synchronous Inputs (reset, dbg_reg_sel[2:0])
# Note: reset is synchronous active-high across all sequential modules in MNX-8
# and is intentionally constrained as a normal synchronous timing path (no false_path).
set non_clk_inputs [get_ports {reset dbg_reg_sel[*]}]
set IN_DELAY_MAX [expr {$CLK_PERIOD * 0.20}]
set IN_DELAY_MIN 0.50

set_input_delay  -clock clk -max $IN_DELAY_MAX $non_clk_inputs
set_input_delay  -clock clk -min $IN_DELAY_MIN $non_clk_inputs
set_input_transition 0.15 $non_clk_inputs
set_driving_cell -lib_cell sky130_fd_sc_hd__buf_2 -pin X $non_clk_inputs

# 3. Read-Only Debug Outputs
set all_outputs [get_ports {dbg_pc[*] dbg_instruction[*] dbg_reg_val[*] dbg_flags[*] dbg_halted dbg_state[*]}]
set OUT_DELAY_MAX [expr {$CLK_PERIOD * 0.20}]
set OUT_DELAY_MIN 0.50

set_output_delay -clock clk -max $OUT_DELAY_MAX $all_outputs
set_output_delay -clock clk -min $OUT_DELAY_MIN $all_outputs
set_load 0.0334 $all_outputs
