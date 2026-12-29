# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.19 Timing-Driven Global Placement (OpenROAD)
#
# Input Baseline : Phase 6.18 Floorplan (asic/output/floorplan/mnx8_floorplan.odb)
# Scope          : Timing-driven global placement ONLY.
#                  Does NOT run detailed placement, CTS, routing, or post-route STA.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

set fp_odb        [env_or_default MNX8_FP_ODB        "asic/output/floorplan/mnx8_floorplan.odb"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set target_util   [env_or_default MNX8_UTILIZATION   "60"]
set place_density [env_or_default MNX8_GP_DENSITY    "0.60"]
set expected_pins [env_or_default MNX8_EXPECTED_PINS "45"]
set out_dir       [env_or_default MNX8_GP_OUT_DIR    "asic/output/global_placement"]
set rpt_dir       [env_or_default MNX8_GP_RPT_DIR    "asic/reports/global_placement"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

set warnings {}
set errors {}

foreach {label fpath} [list \
    "Floorplan ODB" $fp_odb \
    "Liberty"       $lib_path \
    "SDC"           $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Timing-Driven Global Placement (Phase 6.19) ==="
puts "Floorplan ODB     : $fp_odb"
puts "Liberty           : $lib_path"
puts "SDC               : $sdc_path"
puts "Clock Period (ns) : $clk_period"
puts "Target Util (%)   : $target_util"
puts "GP Density        : $place_density"
puts "Expected I/O Pins : $expected_pins"

# 1. Load Liberty and Phase 6.18 floorplan database
read_liberty $lib_path
read_db $fp_odb

# 2. Re-apply SDC timing constraints (50.0 ns / 20 MHz)
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path

# 3. Set wire RC layer estimates for timing-driven placement (sky130hd convention)
if {[catch {set_wire_rc -signal -layer met2} err]} {
    lappend warnings "set_wire_rc (signal met2): $err"
}
if {[catch {set_wire_rc -clock -layer met3} err]} {
    lappend warnings "set_wire_rc (clock met3): $err"
}

# 4. Run timing-driven global placement (NO detailed placement / CTS / routing)
set gp_status "ok"
if {[catch {global_placement -density $place_density -timing_driven} gp_err]} {
    set gp_status "error"
    lappend errors "global_placement failed: $gp_err"
    puts "ERROR: global_placement failed: $gp_err"
    exit 1
}

# 5. Estimate parasitics from placement positions for pre-CTS timing reporting
set est_status "ok"
if {[catch {estimate_parasitics -placement} est_err]} {
    set est_status "warning"
    lappend warnings "estimate_parasitics -placement: $est_err"
}

# 6. Export globally placed OpenDB and DEF
set odb_file [file join $out_dir "mnx8_global_placed.odb"]
set def_file [file join $out_dir "mnx8_global_placed.def"]
write_db  $odb_file
write_def $def_file

# 7. Collect physical, placement, pin, and HPWL metrics from OpenDB
set db    [ord::get_db]
set chip  [$db getChip]
set block [$chip getBlock]
set dbu   [expr {double([$block getDbUnitsPerMicron])}]

set die_box  [$block getDieArea]
set core_box [$block getCoreArea]
set die_w    [expr {([$die_box xMax]  - [$die_box xMin])  / $dbu}]
set die_h    [expr {([$die_box yMax]  - [$die_box yMin])  / $dbu}]
set core_w   [expr {([$core_box xMax] - [$core_box xMin]) / $dbu}]
set core_h   [expr {([$core_box yMax] - [$core_box yMin]) / $dbu}]
set die_area  [expr {$die_w * $die_h}]
set core_area [expr {$core_w * $core_h}]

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
set unplaced_pin_names {}
foreach bt $bterms {
    if {[llength [$bt getBPins]] > 0} {
        incr placed_pins
    } else {
        lappend unplaced_pin_names [$bt getName]
    }
}

set actual_util [expr {$core_area > 0.0 ? ($std_cell_area / $core_area) * 100.0 : 0.0}]

# Compute Half-Perimeter Wirelength (HPWL) across all non-power/ground signal nets
set total_hpwl_um 0.0
set routed_net_count 0
foreach net [$block getNets] {
    set ntype [$net getSigType]
    if {$ntype eq "POWER" || $ntype eq "GROUND"} {
        continue
    }
    set has_pt 0
    set min_x 0
    set max_x 0
    set min_y 0
    set max_y 0

    foreach iterm [$net getITerms] {
        set inst [$iterm getInst]
        set pstat [$inst getPlacementStatus]
        if {$pstat eq "NONE" || $pstat eq "UNPLACED"} {
            continue
        }
        set b [$iterm getBBox]
        set px [expr {([$b xMin] + [$b xMax]) / 2.0}]
        set py [expr {([$b yMin] + [$b yMax]) / 2.0}]
        if {!$has_pt} {
            set min_x $px; set max_x $px
            set min_y $py; set max_y $py
            set has_pt 1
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
                    set min_x $px; set max_x $px
                    set min_y $py; set max_y $py
                    set has_pt 1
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
        set hpwl_dbu [expr {($max_x - $min_x) + ($max_y - $min_y)}]
        set total_hpwl_um [expr {$total_hpwl_um + ($hpwl_dbu / $dbu)}]
        incr routed_net_count
    }
}

# 8. Timing, area, clock, HPWL, and congestion reports
report_design_area > [file join $rpt_dir "gp_area.rpt"]
report_clock_properties > [file join $rpt_dir "gp_clocks.rpt"]

report_wns > [file join $rpt_dir "gp_timing_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "gp_timing_wns_tns.rpt"]

report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "gp_setup_critical.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "gp_hold_summary.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "gp_drv_violators.rpt"]

set fp_hpwl [open [file join $rpt_dir "gp_hpwl.rpt"] w]
puts $fp_hpwl "=== MNX-8 Global Placement HPWL Report ==="
puts $fp_hpwl [format "Signal Nets Evaluated : %d" $routed_net_count]
puts $fp_hpwl [format "Total HPWL            : %.2f um (%.4f mm)" $total_hpwl_um [expr {$total_hpwl_um / 1000.0}]]
puts $fp_hpwl [format "Avg HPWL / Net        : %.2f um" [expr {$routed_net_count > 0 ? $total_hpwl_um / $routed_net_count : 0.0}]]
close $fp_hpwl

set fp_cong [open [file join $rpt_dir "gp_congestion.rpt"] w]
puts $fp_cong "=== MNX-8 Global Placement Congestion Status ==="
puts $fp_cong "Status: Full routing congestion map requires Global Route (FastRoute/global_route)."
puts $fp_cong "Per Phase 6.19 scope restrictions, global routing is NOT executed in this phase."
puts $fp_cong [format "Pre-route placement density target : %.2f" $place_density]
puts $fp_cong [format "Actual standard-cell utilization   : %.2f %%" $actual_util]
puts $fp_cong [format "Estimated total HPWL               : %.2f um" $total_hpwl_um]
close $fp_cong

# 9. Honest validation report
set cells_ok [expr {$total_insts > 0 && $unplaced_insts == 0}]
set pins_ok  [expr {$total_pins == $expected_pins && $placed_pins == $expected_pins}]
if {!$cells_ok} {
    lappend warnings "Unplaced standard cells detected: $unplaced_insts / $total_insts"
}
if {!$pins_ok} {
    lappend warnings "I/O pin placement check mismatch: placed=$placed_pins total=$total_pins expected=$expected_pins"
}

set fp_chk [open [file join $rpt_dir "gp_check.rpt"] w]
puts $fp_chk "=== MNX-8 Global Placement Validation (Phase 6.19) ==="
puts $fp_chk "All standard cells placed ($placed_insts / $total_insts) : [expr {$cells_ok ? "PASS" : "FAIL"}]"
puts $fp_chk "All $expected_pins I/O pins placed ($placed_pins / $total_pins) : [expr {$pins_ok ? "PASS" : "FAIL"}]"
puts $fp_chk "Estimate parasitics (-placement) : $est_status"
if {[llength $unplaced_pin_names] > 0} {
    puts $fp_chk "Unplaced pins: $unplaced_pin_names"
}
if {[llength $warnings] > 0} {
    puts $fp_chk ""
    puts $fp_chk "Warnings:"
    foreach w $warnings { puts $fp_chk "  - $w" }
} else {
    puts $fp_chk ""
    puts $fp_chk "Warnings: None"
}
if {[llength $errors] > 0} {
    puts $fp_chk ""
    puts $fp_chk "Errors:"
    foreach e $errors { puts $fp_chk "  - $e" }
}
close $fp_chk

# 10. Summary report
set fp_sum [open [file join $rpt_dir "gp_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Timing-Driven Global Placement Summary (Phase 6.19)"
puts $fp_sum "======================================================================"
puts $fp_sum [format "Die Dimensions         : %.2f um x %.2f um (Area: %.2f um^2)" $die_w $die_h $die_area]
puts $fp_sum [format "Core Dimensions        : %.2f um x %.2f um (Area: %.2f um^2)" $core_w $core_h $core_area]
puts $fp_sum [format "Standard-Cell Area     : %.4f um^2" $std_cell_area]
puts $fp_sum [format "Target Utilization     : %.2f %%" $target_util]
puts $fp_sum [format "Actual Utilization     : %.2f %%" $actual_util]
puts $fp_sum [format "GP Target Density      : %.2f" $place_density]
puts $fp_sum [format "Standard Cells Placed  : %d / %d (unplaced: %d)" $placed_insts $total_insts $unplaced_insts]
puts $fp_sum [format "I/O Pins Placed        : %d / %d (expected: %d)" $placed_pins $total_pins $expected_pins]
puts $fp_sum [format "Total HPWL             : %.2f um (%.4f mm, %d nets)" $total_hpwl_um [expr {$total_hpwl_um / 1000.0}] $routed_net_count]
puts $fp_sum [format "Clock Constraint       : %.2f ns (%.2f MHz)" $clk_period [expr {1000.0 / $clk_period}]]
puts $fp_sum "OpenDB Export          : $odb_file"
puts $fp_sum "DEF Export             : $def_file"
puts $fp_sum "Warnings Count         : [llength $warnings]"
puts $fp_sum "Scope                  : Global Placement ONLY (no detailed placement/CTS/routing)"
puts $fp_sum "======================================================================"
close $fp_sum

# 11. Machine-readable metrics JSON
set fp_j [open [file join $rpt_dir "gp_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j [format "  \"clock_mhz\": %.4f," [expr {1000.0 / $clk_period}]]
puts $fp_j [format "  \"die_width_um\": %.4f," $die_w]
puts $fp_j [format "  \"die_height_um\": %.4f," $die_h]
puts $fp_j [format "  \"core_width_um\": %.4f," $core_w]
puts $fp_j [format "  \"core_height_um\": %.4f," $core_h]
puts $fp_j [format "  \"std_cell_area_um2\": %.4f," $std_cell_area]
puts $fp_j [format "  \"target_utilization_pct\": %.2f," $target_util]
puts $fp_j [format "  \"actual_utilization_pct\": %.4f," $actual_util]
puts $fp_j [format "  \"gp_density\": %.2f," $place_density]
puts $fp_j "  \"total_instances\": $total_insts,"
puts $fp_j "  \"placed_instances\": $placed_insts,"
puts $fp_j "  \"unplaced_instances\": $unplaced_insts,"
puts $fp_j "  \"total_io_pins\": $total_pins,"
puts $fp_j "  \"placed_io_pins\": $placed_pins,"
puts $fp_j "  \"expected_io_pins\": $expected_pins,"
puts $fp_j [format "  \"total_hpwl_um\": %.4f," $total_hpwl_um]
puts $fp_j "  \"signal_nets_evaluated\": $routed_net_count,"
puts $fp_j "  \"cells_check_pass\": [expr {$cells_ok ? "true" : "false"}],"
puts $fp_j "  \"pins_check_pass\": [expr {$pins_ok ? "true" : "false"}],"
puts $fp_j "  \"warning_count\": [llength $warnings]"
puts $fp_j "}"
close $fp_j

puts "Global placement complete. Reports written to $rpt_dir"
exit 0
