# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.27 Post-Route Electrical Repair (DRV Closure)
#
# Input Baseline : Phase 6.25 Extracted ODB & SPEF
#                  (asic/output/parasitic_extraction/mnx8_extracted.odb,
#                   asic/output/parasitic_extraction/mnx8_post_route.spef)
# Scope          : Reproduce baseline DRV/timing, inspect violating drivers/nets,
#                  run repair_design, legalize (detailed_placement), re-route,
#                  re-extract with OpenRCX, and run post-repair STA + DRV + DRC.
#                  Does NOT modify RTL/SDC or overwrite Phase 6.26 artifacts.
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

proc collect_phys_stats {block dbu} {
    set insts [$block getInsts]
    set total_insts [llength $insts]
    set placed_insts 0
    set unplaced_insts 0
    set std_area 0.0
    foreach inst $insts {
        set master [$inst getMaster]
        set mw [expr {[$master getWidth]  / $dbu}]
        set mh [expr {[$master getHeight] / $dbu}]
        set std_area [expr {$std_area + ($mw * $mh)}]
        set pstat [$inst getPlacementStatus]
        if {$pstat eq "PLACED" || $pstat eq "FIRM" || $pstat eq "LOCKED" || $pstat eq "COVER"} {
            incr placed_insts
        } else {
            incr unplaced_insts
        }
    }

    set nets [$block getNets]
    set total_nets 0
    set routed_nets 0
    set unrouted_nets 0
    foreach net $nets {
        if {[$net isSpecial]} { continue }
        set iterm_cnt [llength [$net getITerms]]
        set bterm_cnt [llength [$net getBTerms]]
        if {[expr {$iterm_cnt + $bterm_cnt}] < 2} { continue }
        incr total_nets
        if {[$net getWire] ne "NULL" && [$net getWire] ne ""} {
            incr routed_nets
        } else {
            incr unrouted_nets
        }
    }
    return [list $total_insts $placed_insts $unplaced_insts $std_area $total_nets $routed_nets $unrouted_nets]
}

proc dump_violating_net_details {block out_file} {
    set fp [open $out_file w]
    puts $fp "=== MNX-8 Violating Driver / Net Inspection (Pre-Repair) ==="
    foreach inst_name {"_4852_" "_5816_"} {
        set inst [$block findInst $inst_name]
        if {$inst eq "NULL" || $inst eq ""} {
            puts $fp "Instance $inst_name : NOT FOUND in OpenDB"
            continue
        }
        set master [[$inst getMaster] getName]
        puts $fp "Instance $inst_name ($master):"
        foreach it [$inst getITerms] {
            set mterm [$it getMTerm]
            set pname [$mterm getName]
            set pdir  [$mterm getIoType]
            set net   [$it getNet]
            if {$net eq "NULL" || $net eq ""} {
                puts $fp "  Pin $pname ($pdir) -> UNCONNECTED"
                continue
            }
            set nname [$net getName]
            set loads {}
            foreach nit [$net getITerms] {
                set ninst [$nit getInst]
                set nmterm [$nit getMTerm]
                if {[$nmterm getIoType] eq "INPUT"} {
                    lappend loads "[$ninst getName]/[$nmterm getName] ([[$ninst getMaster] getName])"
                }
            }
            foreach nbt [$net getBTerms] {
                if {[$nbt getIoType] eq "OUTPUT"} {
                    lappend loads "PORT:[$nbt getName]"
                }
            }
            puts $fp "  Pin $pname ($pdir) -> Net $nname (loads: [llength $loads])"
            foreach ld $loads {
                puts $fp "    - $ld"
            }
        }
    }
    close $fp
}

set extracted_odb [env_or_default MNX8_EXTRACTED_ODB "asic/output/parasitic_extraction/mnx8_extracted.odb"]
set pre_spef      [env_or_default MNX8_PRE_SPEF      "asic/output/parasitic_extraction/mnx8_post_route.spef"]
set rcx_rules     [env_or_default MNX8_RCX_RULES     "asic/pdk/rcx_patterns.rules"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set clk_port      [env_or_default MNX8_CLK_PORT      "clk"]
set out_dir       [env_or_default MNX8_ER_OUT_DIR    "asic/output/electrical_repair"]
set rpt_dir       [env_or_default MNX8_ER_RPT_DIR    "asic/reports/electrical_repair"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

foreach {label fpath} [list \
    "Extracted ODB" $extracted_odb \
    "Baseline SPEF" $pre_spef \
    "OpenRCX Rules" $rcx_rules \
    "Liberty"       $lib_path \
    "SDC"           $sdc_path] {
    if {![file exists $fpath] || [file size $fpath] == 0} {
        puts "ERROR: Required $label file missing or empty: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Post-Route Electrical Repair (Phase 6.27) ==="
puts "Input ODB     : $extracted_odb"
puts "Baseline SPEF : $pre_spef"
puts "OpenRCX Rules : $rcx_rules"
puts "SDC           : $sdc_path (unmodified, $clk_period ns)"

# 1. Load Liberty, Phase 6.25 Extracted ODB, unmodified SDC, and baseline SPEF
read_liberty $lib_path
if {[catch {read_db $extracted_odb} db_err]} {
    puts "ERROR: read_db $extracted_odb failed: $db_err"
    exit 1
}
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path
set_propagated_clock [all_clocks]

if {[catch {read_spef $pre_spef} sp_err]} {
    puts "ERROR: Baseline read_spef failed: $sp_err"
    exit 1
}

set db    [ord::get_db]
set block [[$db getChip] getBlock]
set dbu   [expr {double([$block getDbUnitsPerMicron])}]

# 2. Reproduce baseline STA & inspect violating nets
lassign [collect_phys_stats $block $dbu] pre_insts pre_placed pre_unplaced pre_area pre_nets pre_routed pre_unrouted
set pre_setup_wns [safe_sta_val {sta::worst_slack -max}]
set pre_hold_wns  [safe_sta_val {sta::worst_slack -min}]
if {[catch {set pre_setup_ep [expr {int([sta::endpoint_violation_count max])}]} err]} { puts "ERROR: $err"; exit 1 }
if {[catch {set pre_hold_ep  [expr {int([sta::endpoint_violation_count min])}]} err]} { puts "ERROR: $err"; exit 1 }

report_wns > [file join $rpt_dir "er_pre_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "er_pre_wns_tns.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators -digits 6 > [file join $rpt_dir "er_pre_drv.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "er_pre_setup.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "er_pre_hold.rpt"]
dump_violating_net_details $block [file join $rpt_dir "er_violating_nets.rpt"]

# 3. Targeted Electrical Repair (repair_design) & Legalization
if {[catch {set_wire_rc -signal -layer met2} err]} { puts "ERROR: set_wire_rc signal: $err"; exit 1 }
if {[catch {set_wire_rc -clock -layer met3} err]}  { puts "ERROR: set_wire_rc clock: $err"; exit 1 }

if {[catch {repair_design -slew_margin 30 -cap_margin 30} rd_err]} {
    puts "WARN: repair_design with 30% margins failed ($rd_err), retrying default repair_design..."
    if {[catch {repair_design} rd_err2]} {
        puts "ERROR: repair_design failed: $rd_err2"
        exit 1
    }
}

if {[catch {detailed_placement} dp_err]} {
    puts "ERROR: detailed_placement failed: $dp_err"
    exit 1
}
if {[catch {check_placement -verbose} cp_err]} {
    puts "ERROR: check_placement -verbose failed: $cp_err"
    exit 1
}

# 4. Clear stale pre-repair routes, run global_route + GR-parasitic repair_design pass, then detailed_route
proc clear_signal_routes {block} {
    set cleared 0
    foreach net [$block getNets] {
        if {[$net isSpecial]} { continue }
        set w [$net getWire]
        if {$w ne "NULL" && $w ne ""} {
            odb::dbWire_destroy $w
            incr cleared
        }
        catch {$net clearGuides}
    }
    return $cleared
}

set cleared_wires [clear_signal_routes $block]
puts "Cleared $cleared_wires stale pre-repair net wires before global routing."

if {[catch {set_routing_layers -signal met1-met5 -clock met3-met5} err]} {
    puts "ERROR: set_routing_layers failed: $err"
    exit 1
}
foreach {layer adj} {met1 0.50 met2 0.30 met3 0.25 met4 0.20 met5 0.20} {
    catch {set_global_routing_layer_adjustment $layer $adj}
}

set guide_file [file join $out_dir "mnx8_repaired.guide"]
set cong_rpt   [file join $rpt_dir "er_gr_congestion.rpt"]
if {[catch {global_route -guide_file $guide_file -congestion_report_file $cong_rpt -verbose} gr_err]} {
    puts "ERROR: global_route (pass 1) failed: $gr_err"
    exit 1
}

if {[catch {estimate_parasitics -global_routing} ep_err]} {
    puts "WARN: estimate_parasitics -global_routing failed ($ep_err), skipping GR repair pass"
} else {
    if {[catch {repair_design -slew_margin 25 -cap_margin 25} rd2_err]} {
        puts "WARN: post-GR repair_design failed: $rd2_err"
    }
    if {[catch {detailed_placement} dp2_err]} {
        puts "ERROR: detailed_placement (pass 2) failed: $dp2_err"
        exit 1
    }
    if {[catch {check_placement -verbose} cp2_err]} {
        puts "ERROR: check_placement -verbose (pass 2) failed: $cp2_err"
        exit 1
    }
    clear_signal_routes $block
    if {[catch {global_route -guide_file $guide_file -congestion_report_file $cong_rpt -verbose} gr2_err]} {
        puts "ERROR: global_route (pass 2) failed: $gr2_err"
        exit 1
    }
}

if {[catch {pin_access} pa_err]} {
    puts "ERROR: pin_access failed: $pa_err"
    exit 1
}

set drc_rpt  [file join $rpt_dir "er_dr_drc.rpt"]
set maze_log [file join $out_dir "er_dr_maze.log"]
if {[catch {detailed_route -output_drc $drc_rpt -output_maze $maze_log -verbose 1} dr_err]} {
    puts "ERROR: detailed_route failed: $dr_err"
    exit 1
}

# 5. Re-extract parasitics using OpenRCX & export SPEF / ODB / DEF
if {[catch {define_process_corner -ext_model_index 0 X} dpc_err]} {
    puts "ERROR: define_process_corner failed: $dpc_err"
    exit 1
}
if {[catch {extract_parasitics -ext_model_file $rcx_rules} ext_err]} {
    puts "ERROR: extract_parasitics failed: $ext_err"
    exit 1
}

set post_spef [file join $out_dir "mnx8_post_repair.spef"]
set post_odb  [file join $out_dir "mnx8_repaired_routed.odb"]
set post_def  [file join $out_dir "mnx8_repaired_routed.def"]

if {[catch {write_spef $post_spef} sp_err]} {
    puts "ERROR: write_spef failed: $sp_err"
    exit 1
}
write_db  $post_odb
write_def $post_def

# 6. Post-repair STA using freshly extracted SPEF
if {[catch {read_spef $post_spef} sp2_err]} {
    puts "ERROR: Post-repair read_spef failed: $sp2_err"
    exit 1
}

report_parasitic_annotation -report_unannotated > [file join $rpt_dir "er_post_spef_annotation.rpt"]
report_wns > [file join $rpt_dir "er_post_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "er_post_wns_tns.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators -digits 6 > [file join $rpt_dir "er_post_drv.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "er_post_setup.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "er_post_hold.rpt"]

set fp_sk [open [file join $rpt_dir "er_post_skew_latency.rpt"] w]
puts $fp_sk "=== MNX-8 Post-Repair Clock Skew & Latency ($clk_port) ==="
close $fp_sk
report_clock_properties >> [file join $rpt_dir "er_post_skew_latency.rpt"]
catch {report_clock_skew -clock $clk_port -setup >> [file join $rpt_dir "er_post_skew_latency.rpt"]}
catch {report_clock_skew -clock $clk_port -hold  >> [file join $rpt_dir "er_post_skew_latency.rpt"]}

# 7. Collect post-repair metrics
lassign [collect_phys_stats $block $dbu] post_insts post_placed post_unplaced post_area post_nets post_routed post_unrouted
set post_setup_wns [safe_sta_val {sta::worst_slack -max}]
set post_hold_wns  [safe_sta_val {sta::worst_slack -min}]
if {[catch {set post_setup_ep [expr {int([sta::endpoint_violation_count max])}]} err]} { puts "ERROR: $err"; exit 1 }
if {[catch {set post_hold_ep  [expr {int([sta::endpoint_violation_count min])}]} err]} { puts "ERROR: $err"; exit 1 }

set fp_j [open [file join $rpt_dir "er_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j "  \"pre_instances\": $pre_insts,"
puts $fp_j "  \"post_instances\": $post_insts,"
puts $fp_j [format "  \"pre_std_cell_area_um2\": %.4f," $pre_area]
puts $fp_j [format "  \"post_std_cell_area_um2\": %.4f," $post_area]
puts $fp_j "  \"pre_setup_slack_ns\": \"$pre_setup_wns\","
puts $fp_j "  \"post_setup_slack_ns\": \"$post_setup_wns\","
puts $fp_j "  \"pre_hold_slack_ns\": \"$pre_hold_wns\","
puts $fp_j "  \"post_hold_slack_ns\": \"$post_hold_wns\","
puts $fp_j "  \"pre_setup_violating_endpoints\": $pre_setup_ep,"
puts $fp_j "  \"post_setup_violating_endpoints\": $post_setup_ep,"
puts $fp_j "  \"pre_hold_violating_endpoints\": $pre_hold_ep,"
puts $fp_j "  \"post_hold_violating_endpoints\": $post_hold_ep,"
puts $fp_j "  \"post_placed_instances\": $post_placed,"
puts $fp_j "  \"post_unplaced_instances\": $post_unplaced,"
puts $fp_j "  \"post_total_nets\": $post_nets,"
puts $fp_j "  \"post_routed_nets\": $post_routed,"
puts $fp_j "  \"post_unrouted_nets\": $post_unrouted"
puts $fp_j "}"
close $fp_j

puts "Phase 6.27 complete. Post-repair Setup=$post_setup_wns ns, Hold=$post_hold_wns ns, Unrouted=$post_unrouted"
exit 0
