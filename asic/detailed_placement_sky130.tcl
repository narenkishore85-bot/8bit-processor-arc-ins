# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.20 OpenROAD Detailed Placement & Legalization
#
# Input Baseline : Phase 6.19 Global Placement (asic/output/global_placement/mnx8_global_placed.odb)
# Scope          : Detailed placement & placement legality verification ONLY.
#                  Does NOT run CTS, global routing, detailed routing, or post-route STA.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

proc compute_hpwl_um {block dbu} {
    set total_hpwl 0.0
    set net_count 0
    foreach net [$block getNets] {
        set ntype [$net getSigType]
        if {$ntype eq "POWER" || $ntype eq "GROUND"} {
            continue
        }
        set has_pt 0
        set min_x 0; set max_x 0
        set min_y 0; set max_y 0

        foreach iterm [$net getITerms] {
            set pstat [[$iterm getInst] getPlacementStatus]
            if {$pstat eq "NONE" || $pstat eq "UNPLACED"} { continue }
            set b [$iterm getBBox]
            set px [expr {([$b xMin] + [$b xMax]) / 2.0}]
            set py [expr {([$b yMin] + [$b yMax]) / 2.0}]
            if {!$has_pt} {
                set min_x $px; set max_x $px; set min_y $py; set max_y $py; set has_pt 1
            } else {
                if {$px < $min_x} { set min_x $px }
                if {$px > $max_x} { set max_x $px }
                if {$py < $min_y} { set min_y $py }
                if {$py > $max_y} { set max_y $py }
            }
        }

        foreach bterm [$net getBTerms] {
            foreach bpin [$bterm getBPins] {
                foreach box [$bpin getBoxes] {
                    set px [expr {([$box xMin] + [$box xMax]) / 2.0}]
                    set py [expr {([$box yMin] + [$box yMax]) / 2.0}]
                    if {!$has_pt} {
                        set min_x $px; set max_x $px; set min_y $py; set max_y $py; set has_pt 1
                    } else {
                        if {$px < $min_x} { set min_x $px }
                        if {$px > $max_x} { set max_x $px }
                        if {$py < $min_y} { set min_y $py }
                        if {$py > $max_y} { set max_y $py }
                    }
                }
            }
        }

        if {$has_pt} {
            set total_hpwl [expr {$total_hpwl + (($max_x - $min_x) + ($max_y - $min_y)) / $dbu}]
            incr net_count
        }
    }
    return [list $total_hpwl $net_count]
}

proc collect_stats {block dbu} {
    set insts [$block getInsts]
    set total_insts [llength $insts]
    set placed_insts 0
    set unplaced_insts 0
    set std_cell_area 0.0
    foreach inst $insts {
        set master [$inst getMaster]
        set mw [expr {[$master getWidth]  / $dbu}]
        set mh [expr {[$master getHeight] / $dbu}]
        set std_cell_area [expr {$std_cell_area + ($mw * $mh)}]
        set pstat [$inst getPlacementStatus]
        if {$pstat eq "PLACED" || $pstat eq "FIRM" || $pstat eq "LOCKED" || $pstat eq "COVER"} {
            incr placed_insts
        } else {
            incr unplaced_insts
        }
    }

    set bterms [$block getBTerms]
    set total_pins [llength $bterms]
    set placed_pins 0
    set unplaced_pins {}
    foreach bt $bterms {
        if {[llength [$bt getBPins]] > 0} {
            incr placed_pins
        } else {
            lappend unplaced_pins [$bt getName]
        }
    }

    set core_box [$block getCoreArea]
    set core_area [expr {(([$core_box xMax] - [$core_box xMin]) / $dbu) * (([$core_box yMax] - [$core_box yMin]) / $dbu)}]
    set util [expr {$core_area > 0.0 ? ($std_cell_area / $core_area) * 100.0 : 0.0}]
    lassign [compute_hpwl_um $block $dbu] hpwl net_cnt

    return [list $total_insts $placed_insts $unplaced_insts $std_cell_area $util $total_pins $placed_pins $unplaced_pins $hpwl $net_cnt]
}

set gp_odb        [env_or_default MNX8_GP_ODB        "asic/output/global_placement/mnx8_global_placed.odb"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set expected_pins [env_or_default MNX8_EXPECTED_PINS "45"]
set out_dir       [env_or_default MNX8_DP_OUT_DIR    "asic/output/detailed_placement"]
set rpt_dir       [env_or_default MNX8_DP_RPT_DIR    "asic/reports/detailed_placement"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

set warnings {}

foreach {label fpath} [list \
    "Global Placement ODB" $gp_odb \
    "Liberty"              $lib_path \
    "SDC"                  $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Detailed Placement & Legalization (Phase 6.20) ==="
puts "Input GP ODB      : $gp_odb"
puts "Liberty           : $lib_path"
puts "SDC               : $sdc_path"
puts "Clock Period (ns) : $clk_period"
puts "Expected I/O Pins : $expected_pins"

# 1. Load Liberty, Phase 6.19 globally placed ODB, and SDC (50.0 ns / 20 MHz)
read_liberty $lib_path
read_db $gp_odb
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path

if {[catch {set_wire_rc -signal -layer met2} err]} {
    lappend warnings "set_wire_rc (signal met2): $err"
}
if {[catch {set_wire_rc -clock -layer met3} err]} {
    lappend warnings "set_wire_rc (clock met3): $err"
}

set db    [ord::get_db]
set block [[$db getChip] getBlock]
set dbu   [expr {double([$block getDbUnitsPerMicron])}]

set die_box  [$block getDieArea]
set core_box [$block getCoreArea]
set die_w    [expr {([$die_box xMax]  - [$die_box xMin])  / $dbu}]
set die_h    [expr {([$die_box yMax]  - [$die_box yMin])  / $dbu}]
set core_w   [expr {([$core_box xMax] - [$core_box xMin]) / $dbu}]
set core_h   [expr {([$core_box yMax] - [$core_box yMin]) / $dbu}]

# 2. Measure BEFORE detailed placement baseline
lassign [collect_stats $block $dbu] pre_total pre_placed pre_unplaced pre_area pre_util pre_pins pre_placed_pins pre_unplaced_pins pre_hpwl pre_nets

# 3. Run OpenROAD detailed placement (legalization)
if {[catch {detailed_placement} dp_err]} {
    puts "ERROR: detailed_placement failed: $dp_err"
    exit 1
}

# 4. Run OpenROAD placement legality check
set legality_status "PASS"
set legality_detail ""
if {[catch {check_placement -verbose} chk_err]} {
    set legality_status "FAIL"
    set legality_detail $chk_err
    lappend warnings "check_placement -verbose failed: $chk_err"
    puts "WARN: check_placement reported issue: $chk_err"
}

# 5. Estimate placement parasitics (pre-CTS, no routing)
set est_status "ok"
if {[catch {estimate_parasitics -placement} est_err]} {
    set est_status "warning"
    lappend warnings "estimate_parasitics -placement: $est_err"
}

# 6. Export detailed placed ODB and DEF
set odb_file [file join $out_dir "mnx8_detailed_placed.odb"]
set def_file [file join $out_dir "mnx8_detailed_placed.def"]
write_db  $odb_file
write_def $def_file

# 7. Measure AFTER detailed placement
lassign [collect_stats $block $dbu] post_total post_placed post_unplaced post_area post_util post_pins post_placed_pins post_unplaced_pins post_hpwl post_nets
set hpwl_delta [expr {$post_hpwl - $pre_hpwl}]
set hpwl_pct   [expr {$pre_hpwl > 0.0 ? ($hpwl_delta / $pre_hpwl) * 100.0 : 0.0}]

set cells_ok [expr {$post_total > 0 && $post_unplaced == 0}]
set pins_ok  [expr {$post_pins == $expected_pins && $post_placed_pins == $expected_pins}]
if {!$cells_ok} { lappend warnings "Unplaced cells after DP: $post_unplaced / $post_total" }
if {!$pins_ok}  { lappend warnings "I/O pin mismatch after DP: placed=$post_placed_pins total=$post_pins expected=$expected_pins" }

# 8. Timing, area, clock, and electrical DRV reports
report_design_area > [file join $rpt_dir "dp_area.rpt"]
report_clock_properties > [file join $rpt_dir "dp_clocks.rpt"]
report_wns > [file join $rpt_dir "dp_timing_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "dp_timing_wns_tns.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "dp_setup_critical.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "dp_hold_summary.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "dp_drv_violators.rpt"]

# 9. Legality report
set fp_leg [open [file join $rpt_dir "dp_legality.rpt"] w]
puts $fp_leg "=== MNX-8 Detailed Placement Legality Report (Phase 6.20) ==="
puts $fp_leg "check_placement -verbose status : $legality_status"
puts $fp_leg "All standard cells placed       : [expr {$cells_ok ? "PASS" : "FAIL"}] ($post_placed / $post_total, unplaced: $post_unplaced)"
puts $fp_leg "All $expected_pins I/O pins placed       : [expr {$pins_ok ? "PASS" : "FAIL"}] ($post_placed_pins / $post_pins)"
puts $fp_leg "Estimate parasitics (-placement): $est_status"
if {[llength $post_unplaced_pins] > 0} {
    puts $fp_leg "Unplaced pins: $post_unplaced_pins"
}
if {$legality_detail ne ""} {
    puts $fp_leg ""
    puts $fp_leg "check_placement detail:"
    puts $fp_leg $legality_detail
}
if {[llength $warnings] > 0} {
    puts $fp_leg ""
    puts $fp_leg "Warnings:"
    foreach w $warnings { puts $fp_leg "  - $w" }
} else {
    puts $fp_leg ""
    puts $fp_leg "Warnings: None"
}
close $fp_leg

# 10. Before-vs-after summary report
set fp_sum [open [file join $rpt_dir "dp_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Detailed Placement Summary (Phase 6.20)"
puts $fp_sum "======================================================================"
puts $fp_sum [format "Die Dimensions        : %.2f um x %.2f um" $die_w $die_h]
puts $fp_sum [format "Core Dimensions       : %.2f um x %.2f um" $core_w $core_h]
puts $fp_sum [format "Clock Constraint      : %.2f ns (%.2f MHz)" $clk_period [expr {1000.0 / $clk_period}]]
puts $fp_sum ""
puts $fp_sum [format "Cells (GP -> DP)      : %d -> %d (placed: %d -> %d, unplaced: %d -> %d)" $pre_total $post_total $pre_placed $post_placed $pre_unplaced $post_unplaced]
puts $fp_sum [format "Std-Cell Area         : %.4f um^2 -> %.4f um^2" $pre_area $post_area]
puts $fp_sum [format "Core Utilization      : %.2f %% -> %.2f %%" $pre_util $post_util]
puts $fp_sum [format "I/O Pins Placed       : %d/%d -> %d/%d (expected: %d)" $pre_placed_pins $pre_pins $post_placed_pins $post_pins $expected_pins]
puts $fp_sum [format "Total HPWL (GP -> DP) : %.2f um -> %.2f um (delta: %+.2f um, %+.2f %%)" $pre_hpwl $post_hpwl $hpwl_delta $hpwl_pct]
puts $fp_sum "Legality Check        : $legality_status"
puts $fp_sum "OpenDB Export         : $odb_file"
puts $fp_sum "DEF Export            : $def_file"
puts $fp_sum "Warnings Count        : [llength $warnings]"
puts $fp_sum "Scope                 : Detailed Placement ONLY (no CTS, routing, or post-route STA)"
puts $fp_sum "======================================================================"
close $fp_sum

# 11. Machine-readable metrics JSON
set fp_j [open [file join $rpt_dir "dp_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j [format "  \"clock_mhz\": %.4f," [expr {1000.0 / $clk_period}]]
puts $fp_j [format "  \"die_width_um\": %.4f," $die_w]
puts $fp_j [format "  \"die_height_um\": %.4f," $die_h]
puts $fp_j [format "  \"core_width_um\": %.4f," $core_w]
puts $fp_j [format "  \"core_height_um\": %.4f," $core_h]
puts $fp_j "  \"pre_total_instances\": $pre_total,"
puts $fp_j "  \"pre_placed_instances\": $pre_placed,"
puts $fp_j "  \"pre_unplaced_instances\": $pre_unplaced,"
puts $fp_j [format "  \"pre_utilization_pct\": %.4f," $pre_util]
puts $fp_j [format "  \"pre_hpwl_um\": %.4f," $pre_hpwl]
puts $fp_j "  \"post_total_instances\": $post_total,"
puts $fp_j "  \"post_placed_instances\": $post_placed,"
puts $fp_j "  \"post_unplaced_instances\": $post_unplaced,"
puts $fp_j [format "  \"post_std_cell_area_um2\": %.4f," $post_area]
puts $fp_j [format "  \"post_utilization_pct\": %.4f," $post_util]
puts $fp_j [format "  \"post_hpwl_um\": %.4f," $post_hpwl]
puts $fp_j [format "  \"hpwl_delta_um\": %.4f," $hpwl_delta]
puts $fp_j [format "  \"hpwl_delta_pct\": %.4f," $hpwl_pct]
puts $fp_j "  \"signal_nets_evaluated\": $post_nets,"
puts $fp_j "  \"total_io_pins\": $post_pins,"
puts $fp_j "  \"placed_io_pins\": $post_placed_pins,"
puts $fp_j "  \"expected_io_pins\": $expected_pins,"
puts $fp_j "  \"legality_status\": \"$legality_status\","
puts $fp_j "  \"cells_check_pass\": [expr {$cells_ok ? "true" : "false"}],"
puts $fp_j "  \"pins_check_pass\": [expr {$pins_ok ? "true" : "false"}],"
puts $fp_j "  \"warning_count\": [llength $warnings]"
puts $fp_j "}"
close $fp_j

puts "Detailed placement complete. Reports written to $rpt_dir"
exit 0
