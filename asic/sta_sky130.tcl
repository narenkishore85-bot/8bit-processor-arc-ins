# MNX-8 Pre-Layout OpenSTA Script (SKY130 HD, 100 ns / 10 MHz)
read_liberty asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog asic/output/mnx8_sky130_mapped.v
link_design processor_top

read_sdc asic/sta_mnx8.sdc

check_setup -verbose > asic/reports/sta/check_setup.rpt
report_wns > asic/reports/sta/wns_tns.rpt
report_tns >> asic/reports/sta/wns_tns.rpt
report_checks -path_delay max -fields {slew cap input_pins nets fanout} -format full_clock_expanded -digits 4 > asic/reports/sta/setup_critical.rpt
report_checks -path_delay min -fields {slew cap input_pins nets fanout} -format full_clock_expanded -digits 4 > asic/reports/sta/hold_summary.rpt
report_checks -unconstrained -path_delay max -digits 4 > asic/reports/sta/unconstrained.rpt
exit
