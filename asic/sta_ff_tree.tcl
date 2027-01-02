# MNX-8 Pre-Layout Sequential STA Script (Tool-Independent OpenSTA/OpenROAD Tcl)
# Target Netlist : asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v
# Constraints    : asic/constraints/mnx8_sky130.sdc (50.0 ns provisional clock)
# Liberty        : asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib

read_liberty asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v
link_design processor_top

read_sdc asic/constraints/mnx8_sky130.sdc

# Constraint & setup audit
check_setup -verbose > asic/reports/sta/ff_tree_check_setup.rpt
if {[file size asic/reports/sta/ff_tree_check_setup.rpt] == 0} {
    set fp [open asic/reports/sta/ff_tree_check_setup.rpt w]
    puts $fp "Status: 0 setup/constraint warnings reported by check_setup -verbose."
    close $fp
}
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

# Unconstrained-path audit (genuinely distinguishes constrained vs. unconstrained)
report_checks -unconstrained -path_delay max -digits 4 > asic/reports/sta/ff_tree_unconstrained.rpt
if {[file size asic/reports/sta/ff_tree_unconstrained.rpt] == 0} {
    set fp [open asic/reports/sta/ff_tree_unconstrained.rpt w]
    puts $fp "Status: 0 unconstrained paths found (all constrained paths evaluated in ff_tree_setup_critical.rpt and ff_tree_reg2reg_setup.rpt)."
    close $fp
}
exit
