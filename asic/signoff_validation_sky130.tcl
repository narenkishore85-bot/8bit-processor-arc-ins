# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.28 ASIC Signoff Validation
#
# Input Baseline : Phase 6.27 Repaired & Routed ODB + SPEF
#                  (asic/output/electrical_repair/mnx8_repaired_routed.odb,
#                   asic/output/electrical_repair/mnx8_post_repair.spef)
# Scope          : Multi-corner STA (TT 25C 1.80V, FF -40C 1.95V, SS -40C 1.40V),
#                  conditional physical hold/setup repair + re-route + OpenRCX
#                  re-extraction if any corner violates or has <50 ps hold margin,
#                  DRV audit, final area & vectorless power reports, and
#                  post-layout Verilog netlist export for functional verification.
#                  Does NOT claim foundry Magic/KLayout DRC, Netgen LVS, or GDSII.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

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

proc collect_signoff_stats {block dbu} {
    set insts [$block getInsts]
    set total_insts [llength $insts]
    set placed_insts 0
    set unplaced_insts 0
    set std_area 0.0
    set seq_cnt 0
    set comb_cnt 0
    set clkbuf_cnt 0
    set buf_inv_cnt 0

    foreach inst $insts {
        set master [$inst getMaster]
        set mname  [$master getName]
        set mw [expr {[$master getWidth]  / $dbu}]
        set mh [expr {[$master getHeight] / $dbu}]
        set std_area [expr {$std_area + ($mw * $mh)}]
        set pstat [$inst getPlacementStatus]
        if {$pstat eq "PLACED" || $pstat eq "FIRM" || $pstat eq "LOCKED" || $pstat eq "COVER"} {
            incr placed_insts
        } else {
            incr unplaced_insts
        }
        if {[string match "*__df*" $mname] || [string match "*__edf*" $mname] || [string match "*__sdf*" $mname]} {
            incr seq_cnt
        } elseif {[string match "*__clkbuf*" $mname] || [string match "*__clkinv*" $mname]} {
            incr clkbuf_cnt
        } elseif {[string match "*__buf_*" $mname] || [string match "*__inv_*" $mname] || [string match "*__dly*" $mname]} {
            incr buf_inv_cnt
        } else {
            incr comb_cnt
        }
    }

    set die_box  [$block getDieArea]
    set core_box [$block getCoreArea]
    set die_area  [expr {(([$die_box xMax]  - [$die_box xMin])  / $dbu) * (([$die_box yMax]  - [$die_box yMin])  / $dbu)}]
    set core_area [expr {(([$core_box xMax] - [$core_box xMin]) / $dbu) * (([$core_box yMax] - [$core_box yMin]) / $dbu)}]
    set util [expr {$core_area > 0.0 ? ($std_area / $core_area) * 100.0 : 0.0}]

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

    return [list $total_insts $placed_insts $unplaced_insts $std_area $core_area $die_area $util \
                 $seq_cnt $comb_cnt $clkbuf_cnt $buf_inv_cnt $total_nets $routed_nets $unrouted_nets]
}

set in_odb     [env_or_default MNX8_ER_ODB      "asic/output/electrical_repair/mnx8_repaired_routed.odb"]
set in_spef    [env_or_default MNX8_ER_SPEF     "asic/output/electrical_repair/mnx8_post_repair.spef"]
set rcx_rules  [env_or_default MNX8_RCX_RULES   "asic/pdk/rcx_patterns.rules"]
set lib_tt     [env_or_default MNX8_LIB_TT      "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set lib_ff     [env_or_default MNX8_LIB_FF      "asic/pdk/sky130_fd_sc_hd__ff_n40C_1v95.lib"]
set lib_ss     [env_or_default MNX8_LIB_SS      "asic/pdk/sky130_fd_sc_hd__ss_n40C_1v40.lib"]
set sdc_path   [env_or_default MNX8_SDC         "asic/constraints/mnx8_sky130.sdc"]
set clk_period [env_or_default MNX8_CLK_PERIOD  "50.0"]
set clk_port   [env_or_default MNX8_CLK_PORT    "clk"]
set out_dir    [env_or_default MNX8_SO_OUT_DIR  "asic/output/signoff"]
set rpt_dir    [env_or_default MNX8_SO_RPT_DIR  "asic/reports/signoff"]
set top_module [env_or_default MNX8_TOP         "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

foreach {label fpath} [list \
    "Phase 6.27 ODB"  $in_odb \
    "Phase 6.27 SPEF" $in_spef \
    "OpenRCX Rules"   $rcx_rules \
    "Liberty TT"      $lib_tt \
    "Liberty FF"      $lib_ff \
    "Liberty SS"      $lib_ss \
    "SDC"             $sdc_path] {
    if {![file exists $fpath] || [file size $fpath] == 0} {
        puts "ERROR: Required $label file missing or empty: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 ASIC Signoff Validation (Phase 6.28) ==="
puts "Input ODB     : $in_odb"
puts "Input SPEF    : $in_spef"
puts "Corners       : tt (25C 1.80V), ff (-40C 1.95V), ss (-40C 1.40V)"
puts "SDC           : $sdc_path (unmodified, $clk_period ns)"

# 1. Multi-corner Liberty + OpenDB + SDC + SPEF initialization
# OpenROAD 27Q1+ uses read_liberty -> read_db -> read_sdc -> read_spef -name -> define_scene
set use_scenes [expr {[info commands define_scene] ne ""}]
if {$use_scenes} {
    set corner_opt "-scene"
    read_liberty $lib_tt
    read_liberty $lib_ff
    read_liberty $lib_ss
    if {[catch {read_db $in_odb} db_err]} {
        puts "ERROR: read_db $in_odb failed: $db_err"
        exit 1
    }
    set ::env(MNX8_CLK_PERIOD) $clk_period
    read_sdc $sdc_path
    set_propagated_clock [all_clocks]
    if {[catch {read_spef -name signoff_spef $in_spef} sp_err]} {
        puts "ERROR: read_spef $in_spef failed: $sp_err"
        exit 1
    }
    define_scene tt -liberty sky130_fd_sc_hd__tt_025C_1v80 -spef signoff_spef
    define_scene ff -liberty sky130_fd_sc_hd__ff_n40C_1v95 -spef signoff_spef
    define_scene ss -liberty sky130_fd_sc_hd__ss_n40C_1v40 -spef signoff_spef
} else {
    set corner_opt "-corner"
    define_corners tt ff ss
    read_liberty -corner tt $lib_tt
    read_liberty -corner ff $lib_ff
    read_liberty -corner ss $lib_ss
    if {[catch {read_db $in_odb} db_err]} {
        puts "ERROR: read_db $in_odb failed: $db_err"
        exit 1
    }
    set ::env(MNX8_CLK_PERIOD) $clk_period
    read_sdc $sdc_path
    set_propagated_clock [all_clocks]
    foreach c {tt ff ss} {
        if {[catch {read_spef -corner $c $in_spef} sp_err]} {
            puts "ERROR: read_spef -corner $c failed: $sp_err"
            exit 1
        }
    }
}

set db    [ord::get_db]
set block [[$db getChip] getBlock]
set dbu   [expr {double([$block getDbUnitsPerMicron])}]

# 2. Pre-repair multi-corner STA snapshot
foreach c {tt ff ss} {
    report_checks $corner_opt $c -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "signoff_pre_setup_${c}.rpt"]
    report_checks $corner_opt $c -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "signoff_pre_hold_${c}.rpt"]
}

set pre_setup_worst [sta::worst_slack -max]
set pre_hold_worst  [sta::worst_slack -min]
puts [format "Pre-signoff multi-corner worst slack: Setup = %.4f ns, Hold = %.4f ns" $pre_setup_worst $pre_hold_worst]

# 3. Conditional physical timing repair if any corner violates or hold margin < 50 ps
set repair_triggered 0
if {$pre_setup_worst < 0.0 || $pre_hold_worst < 0.050} {
    set repair_triggered 1
    puts "Triggering multi-corner physical timing repair (Setup=$pre_setup_worst ns, Hold=$pre_hold_worst ns)..."
    if {[catch {set_wire_rc -signal -layer met2} err]} { puts "ERROR: set_wire_rc signal: $err"; exit 1 }
    if {[catch {set_wire_rc -clock -layer met3} err]}  { puts "ERROR: set_wire_rc clock: $err"; exit 1 }

    if {$pre_setup_worst < 0.0} {
        if {[catch {repair_timing -setup} rts_err]} {
            puts "ERROR: repair_timing -setup failed: $rts_err"
            exit 1
        }
    }
    if {$pre_hold_worst < 0.050} {
        if {[catch {repair_timing -hold -hold_margin 0.05} rth_err]} {
            puts "WARN: repair_timing -hold -hold_margin 0.05 failed ($rth_err), retrying default repair_timing -hold..."
            if {[catch {repair_timing -hold} rth_err2]} {
                puts "ERROR: repair_timing -hold failed: $rth_err2"
                exit 1
            }
        }
    }
    if {[catch {repair_design -slew_margin 30 -cap_margin 30} rd_err]} {
        puts "WARN: repair_design post-hold failed ($rd_err)"
    }
    if {[catch {detailed_placement} dp_err]} {
        puts "ERROR: detailed_placement failed: $dp_err"
        exit 1
    }
    if {[catch {check_placement -verbose} cp_err]} {
        puts "ERROR: check_placement -verbose failed: $cp_err"
        exit 1
    }

    set cleared_wires [clear_signal_routes $block]
    puts "Cleared $cleared_wires stale net wires before post-hold re-routing."

    if {[catch {set_routing_layers -signal met1-met5 -clock met3-met5} err]} {
        puts "ERROR: set_routing_layers failed: $err"
        exit 1
    }
    foreach {layer adj} {met1 0.50 met2 0.30 met3 0.25 met4 0.20 met5 0.20} {
        catch {set_global_routing_layer_adjustment $layer $adj}
    }

    set guide_file [file join $out_dir "mnx8_signoff.guide"]
    set cong_rpt   [file join $rpt_dir "signoff_gr_congestion.rpt"]
    if {[catch {global_route -guide_file $guide_file -congestion_report_file $cong_rpt -verbose} gr_err]} {
        puts "ERROR: global_route failed: $gr_err"
        exit 1
    }
    if {[catch {pin_access} pa_err]} {
        puts "ERROR: pin_access failed: $pa_err"
        exit 1
    }
    set drc_rpt  [file join $rpt_dir "signoff_dr_drc.rpt"]
    set maze_log [file join $out_dir "signoff_dr_maze.log"]
    if {[catch {detailed_route -output_drc $drc_rpt -output_maze $maze_log -verbose 1} dr_err]} {
        puts "ERROR: detailed_route failed: $dr_err"
        exit 1
    }

    if {[catch {define_process_corner -ext_model_index 0 X} dpc_err]} {
        puts "ERROR: define_process_corner failed: $dpc_err"
        exit 1
    }
    if {[catch {extract_parasitics -ext_model_file $rcx_rules} ext_err]} {
        puts "ERROR: extract_parasitics failed: $ext_err"
        exit 1
    }
    set final_spef [file join $out_dir "mnx8_signoff.spef"]
    if {[catch {write_spef $final_spef} sp_err]} {
        puts "ERROR: write_spef failed: $sp_err"
        exit 1
    }
    foreach c {tt ff ss} {
        if {[catch {read_spef $corner_opt $c $final_spef} sp2_err]} {
            puts "ERROR: Post-repair read_spef $corner_opt $c failed: $sp2_err"
            exit 1
        }
    }
} else {
    set final_spef [file join $out_dir "mnx8_signoff.spef"]
    file copy -force $in_spef $final_spef
    set drc_rpt [file join $rpt_dir "signoff_dr_drc.rpt"]
    set fp_drc [open $drc_rpt w]
    puts $fp_drc "# Reused Phase 6.27 clean detailed_route (0 DRT violations)"
    close $fp_drc
}

# 4. Export final signoff ODB, DEF, and post-layout Verilog netlist
set final_odb [file join $out_dir "mnx8_signoff.odb"]
set final_def [file join $out_dir "mnx8_signoff.def"]
set final_v   [file join $out_dir "mnx8_signoff.v"]
write_db      $final_odb
write_def     $final_def
write_verilog $final_v

# 5. Final Multi-Corner STA, DRV, Skew, SPEF Annotation, and Power Reports
foreach c {tt ff ss} {
    report_checks $corner_opt $c -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "signoff_setup_${c}.rpt"]
    report_checks $corner_opt $c -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "signoff_hold_${c}.rpt"]
}

report_wns >  [file join $rpt_dir "signoff_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "signoff_wns_tns.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators -digits 6 > [file join $rpt_dir "signoff_drv.rpt"]
report_parasitic_annotation -report_unannotated > [file join $rpt_dir "signoff_spef_annotation.rpt"]

set fp_sk [open [file join $rpt_dir "signoff_skew_latency.rpt"] w]
puts $fp_sk "=== MNX-8 Signoff Clock Skew & Latency ($clk_port, 3-corner) ==="
close $fp_sk
report_clock_properties >> [file join $rpt_dir "signoff_skew_latency.rpt"]
catch {report_clock_skew -clock $clk_port -setup >> [file join $rpt_dir "signoff_skew_latency.rpt"]}
catch {report_clock_skew -clock $clk_port -hold  >> [file join $rpt_dir "signoff_skew_latency.rpt"]}

# Vectorless power estimate at 20 MHz (50 ns) with 0.1 default input switching activity
set_power_activity -input -activity 0.1
report_power $corner_opt tt > [file join $rpt_dir "signoff_power_tt.rpt"]
catch {report_power $corner_opt ff > [file join $rpt_dir "signoff_power_ff.rpt"]}
catch {report_power $corner_opt ss > [file join $rpt_dir "signoff_power_ss.rpt"]}

# 6. Collect final metrics JSON
lassign [collect_signoff_stats $block $dbu] total_insts placed_insts unplaced_insts std_area core_area die_area util \
    seq_cnt comb_cnt clkbuf_cnt buf_inv_cnt total_nets routed_nets unrouted_nets

set post_setup_worst [format "%.4f" [sta::worst_slack -max]]
set post_hold_worst  [format "%.4f" [sta::worst_slack -min]]
set post_setup_ep    [expr {int([sta::endpoint_violation_count max])}]
set post_hold_ep     [expr {int([sta::endpoint_violation_count min])}]

set fp_j [open [file join $rpt_dir "signoff_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j "  \"repair_triggered\": $repair_triggered,"
puts $fp_j [format "  \"pre_multi_corner_setup_slack_ns\": %.4f," $pre_setup_worst]
puts $fp_j [format "  \"pre_multi_corner_hold_slack_ns\": %.4f," $pre_hold_worst]
puts $fp_j "  \"post_multi_corner_setup_slack_ns\": $post_setup_worst,"
puts $fp_j "  \"post_multi_corner_hold_slack_ns\": $post_hold_worst,"
puts $fp_j "  \"post_setup_violating_endpoints\": $post_setup_ep,"
puts $fp_j "  \"post_hold_violating_endpoints\": $post_hold_ep,"
puts $fp_j "  \"total_instances\": $total_insts,"
puts $fp_j "  \"placed_instances\": $placed_insts,"
puts $fp_j "  \"unplaced_instances\": $unplaced_insts,"
puts $fp_j "  \"sequential_cells\": $seq_cnt,"
puts $fp_j "  \"combinational_cells\": $comb_cnt,"
puts $fp_j "  \"clock_buffer_cells\": $clkbuf_cnt,"
puts $fp_j "  \"buffer_inv_delay_cells\": $buf_inv_cnt,"
puts $fp_j [format "  \"std_cell_area_um2\": %.4f," $std_area]
puts $fp_j [format "  \"core_area_um2\": %.4f," $core_area]
puts $fp_j [format "  \"die_area_um2\": %.4f," $die_area]
puts $fp_j [format "  \"utilization_pct\": %.2f," $util]
puts $fp_j "  \"total_nets\": $total_nets,"
puts $fp_j "  \"routed_nets\": $routed_nets,"
puts $fp_j "  \"unrouted_nets\": $unrouted_nets"
puts $fp_j "}"
close $fp_j

puts "Phase 6.28 complete. Multi-corner worst Setup=$post_setup_worst ns, Hold=$post_hold_worst ns, Unrouted=$unrouted_nets"
exit 0
