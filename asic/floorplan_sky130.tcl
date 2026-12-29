# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.18 Initial Floorplanning (OpenROAD)
#
# Scope: Physical design initialization & floorplanning ONLY.
#   - Loads Tech LEF, Standard-Cell LEF, Liberty (tt_025C_1v80), Netlist, SDC
#   - Initializes Die & Core (60% target utilization, 1.0 square aspect ratio)
#   - Generates standard-cell rows (unithd) and routing tracks
#   - Performs initial I/O pin placement
#   - Exports OpenDB (.odb), DEF (.def), and floorplan validation reports
#
# Does NOT run placement, CTS, or routing.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

set netlist_path  [env_or_default MNX8_NETLIST       "asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set tech_lef_path [env_or_default MNX8_TECH_LEF      "asic/pdk/sky130_fd_sc_hd.tlef"]
set cell_lef_path [env_or_default MNX8_CELL_LEF      "asic/pdk/sky130_fd_sc_hd_merged.lef"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set util_pct      [env_or_default MNX8_UTILIZATION   "60"]
set aspect_ratio  [env_or_default MNX8_ASPECT_RATIO  "1.0"]
set core_margin   [env_or_default MNX8_CORE_MARGIN   "10.0"]
set site_name     [env_or_default MNX8_SITE          "unithd"]
set out_dir       [env_or_default MNX8_OUT_DIR       "asic/output/floorplan"]
set rpt_dir       [env_or_default MNX8_RPT_DIR       "asic/reports/floorplan"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

set warnings {}

# Verify all required input files exist before starting
foreach {label fpath} [list \
    "Tech LEF"      $tech_lef_path \
    "Cell LEF"      $cell_lef_path \
    "Liberty"       $lib_path \
    "Netlist"       $netlist_path \
    "SDC"           $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Initial Floorplanning ==="
puts "Top Module        : $top_module"
puts "Netlist           : $netlist_path"
puts "Liberty           : $lib_path"
puts "Tech LEF          : $tech_lef_path"
puts "Cell LEF          : $cell_lef_path"
puts "SDC               : $sdc_path"
puts "Clock Period (ns) : $clk_period"
puts "Target Util (%)   : $util_pct"
puts "Aspect Ratio      : $aspect_ratio"
puts "Core Margin (um)  : $core_margin"
puts "Site              : $site_name"

# 1. Read physical & timing libraries
read_lef $tech_lef_path
read_lef $cell_lef_path
read_liberty $lib_path

# 2. Read synthesized gate-level netlist and link top module
read_verilog $netlist_path
link_design $top_module

# 3. Read timing constraints (preserves 20 MHz / 50.0 ns clock constraint)
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path

# 4. Initialize floorplan (die, core, standard-cell rows)
initialize_floorplan \
    -utilization $util_pct \
    -aspect_ratio $aspect_ratio \
    -core_space $core_margin \
    -site $site_name

# 5. Generate routing tracks from technology LEF
make_tracks

# 6. Initial I/O pin placement (non-fatal fallback warning if layers differ)
set pin_status "ok"
if {[catch {place_pins -hor_layers met3 -ver_layers met2} pin_err]} {
    set pin_status "warning"
    lappend warnings "place_pins (met3/met2) reported: $pin_err"
    puts "WARN: Initial pin placement fallback triggered: $pin_err"
}

# 7. Export floorplan OpenDB and DEF
set odb_file [file join $out_dir "mnx8_floorplan.odb"]
set def_file [file join $out_dir "mnx8_floorplan.def"]
write_db  $odb_file
write_def $def_file

# 8. Collect exact physical metrics from OpenDB
set db    [ord::get_db]
set chip  [$db getChip]
set block [$chip getBlock]
set dbu   [expr {double([$block getDbUnitsPerMicron])}]

set die_box  [$block getDieArea]
set core_box [$block getCoreArea]

set die_w  [expr {([$die_box xMax]  - [$die_box xMin])  / $dbu}]
set die_h  [expr {([$die_box yMax]  - [$die_box yMin])  / $dbu}]
set core_w [expr {([$core_box xMax] - [$core_box xMin]) / $dbu}]
set core_h [expr {([$core_box yMax] - [$core_box yMin]) / $dbu}]
set die_area  [expr {$die_w * $die_h}]
set core_area [expr {$core_w * $core_h}]

set rows [$block getRows]
set num_rows [llength $rows]

set insts [$block getInsts]
set num_insts [llength $insts]
set std_cell_area 0.0
foreach inst $insts {
    set master [$inst getMaster]
    set mw [expr {[$master getWidth]  / $dbu}]
    set mh [expr {[$master getHeight] / $dbu}]
    set std_cell_area [expr {$std_cell_area + ($mw * $mh)}]
}

set bterms [$block getBTerms]
set num_pins [llength $bterms]
set placed_pins 0
foreach bt $bterms {
    if {[llength [$bt getBPins]] > 0} {
        incr placed_pins
    }
}

set actual_util [expr {$core_area > 0.0 ? ($std_cell_area / $core_area) * 100.0 : 0.0}]

# Site dimensions (unithd)
set site_w 0.0
set site_h 0.0
foreach lib [$db getLibs] {
    set s [$lib findSite $site_name]
    if {$s ne "NULL"} {
        set site_w [expr {[$s getWidth]  / $dbu}]
        set site_h [expr {[$s getHeight] / $dbu}]
        break
    }
}

# Track layer count
set ggrids [$block getTrackGrids]
set num_track_grids [llength $ggrids]

# 9. Write detailed reports
set area_rpt [file join $rpt_dir "floorplan_area.rpt"]
report_design_area > $area_rpt

set check_rpt [file join $rpt_dir "floorplan_check.rpt"]
set fp_chk [open $check_rpt w]
puts $fp_chk "=== MNX-8 Floorplan Validation ==="
puts $fp_chk "Top Module       : $top_module"
puts $fp_chk "DBU per Micron   : [format %.0f $dbu]"
puts $fp_chk "Site             : $site_name ([format %.3f $site_w] um x [format %.3f $site_h] um)"
puts $fp_chk "Rows Generated   : $num_rows"
puts $fp_chk "Track Grids      : $num_track_grids"
puts $fp_chk "Total I/O Pins   : $num_pins (placed: $placed_pins)"
puts $fp_chk "Pin Placement    : $pin_status"
puts $fp_chk ""
puts $fp_chk "Validation Checks:"
puts $fp_chk "  Core inside Die     : [expr {[$core_box xMin] >= [$die_box xMin] && [$core_box yMin] >= [$die_box yMin] && [$core_box xMax] <= [$die_box xMax] && [$core_box yMax] <= [$die_box yMax] ? "PASS" : "FAIL"}]"
puts $fp_chk "  Rows generated > 0  : [expr {$num_rows > 0 ? "PASS" : "FAIL"}]"
puts $fp_chk "  Tracks generated >0 : [expr {$num_track_grids > 0 ? "PASS" : "FAIL"}]"
puts $fp_chk "  Instances loaded >0 : [expr {$num_insts > 0 ? "PASS" : "FAIL"}]"
puts $fp_chk "  Util in (0, 100)%   : [expr {$actual_util > 0.0 && $actual_util < 100.0 ? "PASS" : "FAIL"}]"
if {[llength $warnings] > 0} {
    puts $fp_chk ""
    puts $fp_chk "Warnings:"
    foreach w $warnings {
        puts $fp_chk "  - $w"
    }
} else {
    puts $fp_chk ""
    puts $fp_chk "Warnings: None"
}
close $fp_chk

report_clock_properties > [file join $rpt_dir "floorplan_clocks.rpt"]

set sum_rpt [file join $rpt_dir "floorplan_summary.rpt"]
set fp_sum [open $sum_rpt w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Initial Floorplan Summary (Phase 6.18)"
puts $fp_sum "======================================================================"
puts $fp_sum [format "Die Dimensions        : %.2f um x %.2f um (Area: %.2f um^2)" $die_w $die_h $die_area]
puts $fp_sum [format "Core Dimensions       : %.2f um x %.2f um (Area: %.2f um^2)" $core_w $core_h $core_area]
puts $fp_sum [format "Core Margin           : %.2f um" $core_margin]
puts $fp_sum [format "Standard-Cell Area    : %.4f um^2" $std_cell_area]
puts $fp_sum [format "Target Utilization    : %.2f %%" $util_pct]
puts $fp_sum [format "Actual Utilization    : %.2f %%" $actual_util]
puts $fp_sum [format "Aspect Ratio (target) : %.2f" $aspect_ratio]
puts $fp_sum [format "Instance Count        : %d" $num_insts]
puts $fp_sum [format "Standard-Cell Rows    : %d (%s, %.3f x %.3f um)" $num_rows $site_name $site_w $site_h]
puts $fp_sum [format "Routing Track Grids   : %d" $num_track_grids]
puts $fp_sum [format "I/O Pins (placed)     : %d / %d" $placed_pins $num_pins]
puts $fp_sum [format "Clock Constraint      : %.2f ns (%.2f MHz)" $clk_period [expr {1000.0 / $clk_period}]]
puts $fp_sum "OpenDB Export         : $odb_file"
puts $fp_sum "DEF Export            : $def_file"
puts $fp_sum "Warnings Count        : [llength $warnings]"
puts $fp_sum "Scope                 : Floorplan ONLY (no placement, CTS, or routing)"
puts $fp_sum "======================================================================"
close $fp_sum

set json_file [file join $rpt_dir "floorplan_metrics.json"]
set fp_j [open $json_file w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j [format "  \"clock_mhz\": %.4f," [expr {1000.0 / $clk_period}]]
puts $fp_j "  \"site\": \"$site_name\","
puts $fp_j [format "  \"site_width_um\": %.4f," $site_w]
puts $fp_j [format "  \"site_height_um\": %.4f," $site_h]
puts $fp_j [format "  \"die_width_um\": %.4f," $die_w]
puts $fp_j [format "  \"die_height_um\": %.4f," $die_h]
puts $fp_j [format "  \"die_area_um2\": %.4f," $die_area]
puts $fp_j [format "  \"core_width_um\": %.4f," $core_w]
puts $fp_j [format "  \"core_height_um\": %.4f," $core_h]
puts $fp_j [format "  \"core_area_um2\": %.4f," $core_area]
puts $fp_j [format "  \"core_margin_um\": %.4f," $core_margin]
puts $fp_j [format "  \"std_cell_area_um2\": %.4f," $std_cell_area]
puts $fp_j [format "  \"target_utilization_pct\": %.2f," $util_pct]
puts $fp_j [format "  \"actual_utilization_pct\": %.4f," $actual_util]
puts $fp_j [format "  \"aspect_ratio\": %.4f," $aspect_ratio]
puts $fp_j "  \"instance_count\": $num_insts,"
puts $fp_j "  \"row_count\": $num_rows,"
puts $fp_j "  \"track_grid_count\": $num_track_grids,"
puts $fp_j "  \"io_pin_count\": $num_pins,"
puts $fp_j "  \"placed_pin_count\": $placed_pins,"
puts $fp_j "  \"pin_placement_status\": \"$pin_status\","
puts $fp_j "  \"warning_count\": [llength $warnings]"
puts $fp_j "}"
close $fp_j

puts "Floorplan complete. Reports written to $rpt_dir"
exit 0
