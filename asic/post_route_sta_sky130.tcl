# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.26 Post-Route Static Timing Analysis (OpenSTA)
#
# Inputs : Routed netlist exported from mnx8_extracted.odb,
#          Phase 6.25 SPEF (asic/output/parasitic_extraction/mnx8_post_route.spef),
#          sky130_fd_sc_hd__tt_025C_1v80.lib, and unmodified mnx8_sky130.sdc
# Scope  : Single-corner (tt_025C_1v80) post-route STA with real OpenRCX SPEF.
#          Does NOT modify RTL/SDC, reroute, repair timing, or claim signoff.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

proc safe_sta_val {cmd_str} {
    set val "NA"
    if {[catch {set val [format "%.4f" [eval $cmd_str]]}]} {
        set val "NA"
    }
    return $val
}

proc safe_sta_int {cmd_str} {
    set val -1
    if {[catch {set val [expr {int([eval $cmd_str])}]}]} {
        set val -1
    }
    return $val
}

set extracted_odb [env_or_default MNX8_EXTRACTED_ODB "asic/output/parasitic_extraction/mnx8_extracted.odb"]
set spef_path     [env_or_default MNX8_SPEF          "asic/output/parasitic_extraction/mnx8_post_route.spef"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set sdc_path    [env_or_default MNX8_SDC         "asic/constraints/mnx8_sky130.sdc"]
set clk_period  [env_or_default MNX8_CLK_PERIOD  "50.0"]
set clk_port    [env_or_default MNX8_CLK_PORT    "clk"]
set rpt_dir     [env_or_default MNX8_PR_STA_RPT  "asic/reports/post_route_sta"]
set top_module  [env_or_default MNX8_TOP         "processor_top"]

file mkdir $rpt_dir

foreach {label fpath} [list \
    "Extracted ODB"  $extracted_odb \
    "SPEF"           $spef_path \
    "Liberty"        $lib_path \
    "SDC"            $sdc_path] {
    if {![file exists $fpath] || [file size $fpath] == 0} {
        puts "ERROR: Required $label file missing or empty: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Post-Route STA (Phase 6.26) ==="
puts "Extracted ODB  : $extracted_odb (with embedded SKY130 tech/cell LEF)"
puts "SPEF           : $spef_path"
puts "Liberty        : $lib_path"
puts "SDC            : $sdc_path (unmodified, $clk_period ns)"

# 1. Read Liberty and Phase 6.25 Extracted ODB (embeds tech LEF, cell LEF, and routed design)
read_liberty $lib_path
if {[catch {read_db $extracted_odb} db_err]} {
    puts "ERROR: read_db $extracted_odb failed: $db_err"
    exit 1
}

set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path
set_propagated_clock [all_clocks]

# 2. Load Phase 6.25 OpenRCX SPEF
if {[catch {read_spef $spef_path} sp_err]} {
    puts "ERROR: read_spef failed: $sp_err"
    exit 1
}

# 3. Parasitic annotation coverage
report_parasitic_annotation -report_unannotated > [file join $rpt_dir "pr_sta_spef_annotation.rpt"]

# 4. Constraint, unconstrained-path, and DRV checks
check_setup -verbose > [file join $rpt_dir "pr_sta_check_setup.rpt"]
if {[file size [file join $rpt_dir "pr_sta_check_setup.rpt"]] == 0} {
    set fp [open [file join $rpt_dir "pr_sta_check_setup.rpt"] w]
    puts $fp "Status: 0 setup/constraint warnings reported by check_setup -verbose."
    close $fp
}

report_checks -unconstrained -path_delay max -digits 4 > [file join $rpt_dir "pr_sta_unconstrained.rpt"]
if {[file size [file join $rpt_dir "pr_sta_unconstrained.rpt"]] == 0} {
    set fp [open [file join $rpt_dir "pr_sta_unconstrained.rpt"] w]
    puts $fp "Status: 0 unconstrained paths found."
    close $fp
}

report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "pr_sta_drv.rpt"]

# 5. Setup & Hold WNS, TNS, and critical paths
report_wns > [file join $rpt_dir "pr_sta_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "pr_sta_wns_tns.rpt"]

report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "pr_sta_setup_critical.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "pr_sta_hold_critical.rpt"]

report_checks -from [all_registers] -to [all_registers] -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "pr_sta_reg2reg_setup.rpt"]
report_checks -from [all_registers] -to [all_registers] -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "pr_sta_reg2reg_hold.rpt"]

# 6. Clock skew and latency
set fp_sk [open [file join $rpt_dir "pr_sta_skew_latency.rpt"] w]
puts $fp_sk "=== MNX-8 Post-Route Clock Skew & Latency ($clk_port) ==="
close $fp_sk
report_clock_properties >> [file join $rpt_dir "pr_sta_skew_latency.rpt"]
catch {report_clock_skew -clock $clk_port -setup >> [file join $rpt_dir "pr_sta_skew_latency.rpt"]}
catch {report_clock_skew -clock $clk_port -hold  >> [file join $rpt_dir "pr_sta_skew_latency.rpt"]}

# 7. Extract summary metrics
set setup_wns [safe_sta_val {sta::worst_slack -max}]
set hold_wns  [safe_sta_val {sta::worst_slack -min}]
set setup_tns [safe_sta_val {sta::total_negative_slack -max}]
set hold_tns  [safe_sta_val {sta::total_negative_slack -min}]

if {[catch {set setup_ep [expr {int([sta::endpoint_violation_count max])}]} ep_max_err]} {
    puts "ERROR: sta::endpoint_violation_count max failed: $ep_max_err"
    exit 1
}
if {[catch {set hold_ep [expr {int([sta::endpoint_violation_count min])}]} ep_min_err]} {
    puts "ERROR: sta::endpoint_violation_count min failed: $ep_min_err"
    exit 1
}

set setup_closed 0
set hold_closed  0
if {$setup_wns ne "NA" && $setup_wns >= 0.0} { set setup_closed 1 }
if {$hold_wns  ne "NA" && $hold_wns  >= 0.0} { set hold_closed  1 }
set timing_closed [expr {$setup_closed && $hold_closed}]

set fp_sum [open [file join $rpt_dir "pr_sta_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Post-Route STA Summary (Phase 6.26)"
puts $fp_sum "======================================================================"
puts $fp_sum "Extracted ODB          : $extracted_odb"
puts $fp_sum "SPEF                   : $spef_path"
puts $fp_sum "Corner / Liberty       : tt_025C_1v80 (single-corner)"
puts $fp_sum [format "Clock Target           : %s / %.2f ns (%.2f MHz)" $clk_port $clk_period [expr {1000.0 / $clk_period}]]
puts $fp_sum "Setup Worst Slack      : $setup_wns ns (TNS: $setup_tns ns, violating endpoints: $setup_ep)"
puts $fp_sum "Hold Worst Slack       : $hold_wns ns (TNS: $hold_tns ns, violating endpoints: $hold_ep)"
puts $fp_sum "Post-Route STA Closure : [expr {$timing_closed ? "PASS" : "FAIL"}]"
puts $fp_sum "======================================================================"
close $fp_sum

set fp_j [open [file join $rpt_dir "pr_sta_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"clock_port\": \"$clk_port\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j [format "  \"clock_mhz\": %.4f," [expr {1000.0 / $clk_period}]]
puts $fp_j "  \"corner\": \"tt_025C_1v80\","
puts $fp_j "  \"setup_worst_slack_ns\": \"$setup_wns\","
puts $fp_j "  \"hold_worst_slack_ns\": \"$hold_wns\","
puts $fp_j "  \"setup_tns_ns\": \"$setup_tns\","
puts $fp_j "  \"hold_tns_ns\": \"$hold_tns\","
puts $fp_j "  \"setup_violating_endpoints\": $setup_ep,"
puts $fp_j "  \"hold_violating_endpoints\": $hold_ep,"
puts $fp_j "  \"setup_closed\": [expr {$setup_closed ? "true" : "false"}],"
puts $fp_j "  \"hold_closed\": [expr {$hold_closed ? "true" : "false"}],"
puts $fp_j "  \"timing_closed\": [expr {$timing_closed ? "true" : "false"}]"
puts $fp_j "}"
close $fp_j

puts "Post-route STA complete. Setup=$setup_wns ns, Hold=$hold_wns ns"
if {!$timing_closed} {
    puts "ERROR: Post-route timing violations detected (setup=$setup_wns ns, hold=$hold_wns ns)."
    exit 2
}
exit 0
