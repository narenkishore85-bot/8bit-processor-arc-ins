# MNX-8 Pre-Layout Power Estimation Script (OpenSTA, 20 MHz / 50.0 ns SDC)
# Target Netlist : asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v
# Constraints    : asic/constraints/mnx8_sky130.sdc
# Liberty        : asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib

read_liberty asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v
link_design processor_top
read_sdc asic/constraints/mnx8_sky130.sdc

# 1. Vectorless power estimates at 10%, 20%, and 50% switching activity (50% duty)
set_power_activity -global -activity 0.10 -duty 0.50
report_power -digits 6 > asic/reports/sta/ff_tree_power_vec_010.rpt

set_power_activity -global -activity 0.20 -duty 0.50
report_power -digits 6 > asic/reports/sta/ff_tree_power_vec_020.rpt

set_power_activity -global -activity 0.50 -duty 0.50
report_power -digits 6 > asic/reports/sta/ff_tree_power_vec_050.rpt

# 2. VCD-annotated power if simulation VCD exists
unset_power_activity -global
if {[file exists output/sky130_gate_tb.vcd]} {
    read_vcd -scope gate_level_tb/DUT output/sky130_gate_tb.vcd
    report_activity_annotation > asic/reports/sta/ff_tree_power_vcd_annotation.rpt
    report_power -digits 6 > asic/reports/sta/ff_tree_power_vcd.rpt
}
exit
