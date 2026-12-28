# MNX-8 Pre-Layout Static Timing Constraints (100 ns / 10 MHz)
create_clock -name clk -period 100.0 [get_ports clk]
set_clock_uncertainty 0.25 [get_clocks clk]
set_clock_transition 0.15 [get_clocks clk]

# Non-clock inputs: reset, dbg_reg_sel[2:0]
set non_clk_inputs [get_ports {reset dbg_reg_sel[*]}]
set_input_delay  -clock clk -max 20.0 $non_clk_inputs
set_input_delay  -clock clk -min  2.0 $non_clk_inputs
set_driving_cell -lib_cell sky130_fd_sc_hd__buf_2 -pin X $non_clk_inputs

# Read-only debug outputs
set all_outputs [get_ports {dbg_pc[*] dbg_instruction[*] dbg_reg_val[*] dbg_flags[*] dbg_halted dbg_state[*]}]
set_output_delay -clock clk -max 20.0 $all_outputs
set_output_delay -clock clk -min  2.0 $all_outputs
set_load 0.0334 $all_outputs
