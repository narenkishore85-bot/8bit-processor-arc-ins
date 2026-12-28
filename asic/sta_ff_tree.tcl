# MNX-8 Pre-Layout Sequential STA Script (Tool-Independent OpenSTA/OpenROAD Tcl)
# Target Netlist : asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v
# Constraints    : asic/constraints/mnx8_sky130.sdc (50.0 ns provisional clock)
# Liberty        : asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib

read_liberty asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v
link_design processor_top

read_sdc asic/constraints/mnx8_sky130.sdc

# Constraint & setup audit (writes explicit header since OpenSTA emits empty output on 0 issues)
exec sh -c "echo '=== OpenSTA check_setup -verbose (empty below = 0 constraint warnings) ===' > asic/reports/sta/ff_tree_check_setup.rpt"
check_setup -verbose >> asic/reports/sta/ff_tree_check_setup.rpt
report_check_types -max_slew -max_capacitance -max_fanout -violators >> asic/reports/sta/ff_tree_check_setup.rpt

report_clock_properties > asic/reports/sta/ff_tree_clocks.rpt
report_wns > asic/reports/sta/ff_tree_wns_tns.rpt
report_tns >> asic/reports/sta/ff_tree_wns_tns.rpt

# Full design worst paths (includes I/O-constrained debug paths)
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > asic/reports/sta/ff_tree_setup_critical.rpt
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > asic/reports/sta/ff_tree_hold_summary.rpt

# Dedicated internal register-to-register setup and hold critical paths
report_checks -from [all_registers] -to [all_registers] -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > asic/reports/sta/ff_tree_reg2reg_setup.rpt
report_checks -from [all_registers] -to [all_registers] -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > asic/reports/sta/ff_tree_reg2reg_hold.rpt

exec sh -c "echo '=== OpenSTA Unconstrained Paths (empty below = 0 unconstrained paths) ===' > asic/reports/sta/ff_tree_unconstrained.rpt"
report_checks -unconstrained -path_delay max -digits 4 >> asic/reports/sta/ff_tree_unconstrained.rpt
exit
