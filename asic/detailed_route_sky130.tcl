# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.24 OpenROAD Detailed Routing
#
# Input Baseline : Phase 6.23 Global Routing
#                  (asic/output/global_route/mnx8_global_route.odb,
#                   asic/output/global_route/mnx8_global_route.def,
#                   asic/output/global_route/mnx8_route.guide)
# Scope          : Pin access + TritonRoute detailed_route, routed/unrouted net
#                  audit, router DRC report, and post-DR ODB/DEF export.
#                  Does NOT claim final ASIC signoff or Magic/KLayout DRC/LVS.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

proc collect_dr_stats {block dbu} {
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

    set core_box [$block getCoreArea]
    set core_area [expr {(([$core_box xMax] - [$core_box xMin]) / $dbu) * (([$core_box yMax] - [$core_box yMin]) / $dbu)}]
    set util [expr {$core_area > 0.0 ? ($std_area / $core_area) * 100.0 : 0.0}]

    set bterms [$block getBTerms]
    set total_pins [llength $bterms]
    set placed_pins 0
    foreach bt $bterms {
        if {[llength [$bt getBPins]] > 0} {
            incr placed_pins
        }
    }

    set nets [$block getNets]
    set total_nets 0
    set routed_nets 0
    set unrouted_nets 0
    set unrouted_list {}
    foreach net $nets {
        if {[$net isSpecial]} {
            continue
        }
        # Skip single-pin/unconnected dangling nets if any, otherwise require dbWire
        set iterm_cnt [llength [$net getITerms]]
        set bterm_cnt [llength [$net getBTerms]]
        if {[expr {$iterm_cnt + $bterm_cnt}] < 2} {
            continue
        }
        incr total_nets
        if {[$net getWire] ne "NULL" && [$net getWire] ne ""} {
            incr routed_nets
        } else {
            incr unrouted_nets
            lappend unrouted_list [$net getName]
        }
    }

    return [list $total_insts $placed_insts $unplaced_insts $std_area $util $total_pins $placed_pins $total_nets $routed_nets $unrouted_nets $unrouted_list]
}

set gr_odb        [env_or_default MNX8_GR_ODB        "asic/output/global_route/mnx8_global_route.odb"]
set gr_def        [env_or_default MNX8_GR_DEF        "asic/output/global_route/mnx8_global_route.def"]
set gr_guide      [env_or_default MNX8_GR_GUIDE      "asic/output/global_route/mnx8_route.guide"]
set tlef_path     [env_or_default MNX8_TLEF          "asic/pdk/sky130_fd_sc_hd.tlef"]
set lef_path      [env_or_default MNX8_LEF           "asic/pdk/sky130_fd_sc_hd_merged.lef"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set clk_port      [env_or_default MNX8_CLK_PORT      "clk"]
set expected_pins [env_or_default MNX8_EXPECTED_PINS "45"]
set out_dir       [env_or_default MNX8_DR_OUT_DIR    "asic/output/detailed_route"]
set rpt_dir       [env_or_default MNX8_DR_RPT_DIR    "asic/reports/detailed_route"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

set warnings {}

foreach {label fpath} [list \
    "Global-Route ODB"   $gr_odb \
    "Global-Route DEF"   $gr_def \
    "Global-Route Guide" $gr_guide \
    "Tech LEF"           $tlef_path \
    "StdCell LEF"        $lef_path \
    "Liberty"            $lib_path \
    "SDC"                $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Detailed Routing (Phase 6.24) ==="
puts "Input GR ODB      : $gr_odb"
puts "Input GR DEF      : $gr_def"
puts "Input GR Guide    : $gr_guide"
puts "Liberty           : $lib_path"
puts "SDC               : $sdc_path (unmodified)"
puts "Clock Port        : $clk_port ($clk_period ns)"
puts "Expected I/O Pins : $expected_pins"

# 1. Load Liberty, Phase 6.23 Global-Route ODB, and unmodified SDC
read_liberty $lib_path
read_db $gr_odb
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path
set_propagated_clock [all_clocks]

set db    [ord::get_db]
set block [[$db getChip] getBlock]
set dbu   [expr {double([$block getDbUnitsPerMicron])}]

set die_box  [$block getDieArea]
set core_box [$block getCoreArea]
set die_w    [expr {([$die_box xMax]  - [$die_box xMin])  / $dbu}]
set die_h    [expr {([$die_box yMax]  - [$die_box yMin])  / $dbu}]
set core_w   [expr {([$core_box xMax] - [$core_box xMin]) / $dbu}]
set core_h   [expr {([$core_box yMax] - [$core_box yMin]) / $dbu}]

# 2. Configure SKY130 HD routing layers & pin access
if {[catch {set_routing_layers -signal met1-met5 -clock met3-met5} err]} {
    lappend warnings "set_routing_layers: $err"
}

if {[catch {pin_access -bottom_routing_layer met1 -top_routing_layer met5} pa_err]} {
    lappend warnings "pin_access: $pa_err"
    puts "WARN: pin_access returned: $pa_err"
}

# 3. Execute OpenROAD Detailed Routing (TritonRoute)
set drc_rpt  [file join $rpt_dir "dr_drc.rpt"]
set maze_log [file join $out_dir "dr_maze.log"]

if {[catch {detailed_route \
        -output_drc $drc_rpt \
        -output_maze $maze_log \
        -bottom_routing_layer met1 \
        -top_routing_layer met5 \
        -verbose 1} dr_err]} {
    puts "ERROR: detailed_route failed: $dr_err"
    exit 1
}

# 4. Export post-detailed-route ODB and DEF
set odb_file [file join $out_dir "mnx8_detailed_route.odb"]
set def_file [file join $out_dir "mnx8_detailed_route.def"]
write_db  $odb_file
write_def $def_file

# 5. Collect routed/unrouted net statistics
lassign [collect_dr_stats $block $dbu] total_insts placed_insts unplaced_insts std_area util total_pins placed_pins total_nets routed_nets unrouted_nets unrouted_list
set cells_ok [expr {$total_insts > 0 && $unplaced_insts == 0}]
set pins_ok  [expr {$total_pins == $expected_pins && $placed_pins == $expected_pins}]
set nets_ok  [expr {$total_nets > 0 && $unrouted_nets == 0}]

if {!$cells_ok} { lappend warnings "Unplaced cells post-DR: $unplaced_insts / $total_insts" }
if {!$pins_ok}  { lappend warnings "I/O pin mismatch post-DR: placed=$placed_pins total=$total_pins expected=$expected_pins" }
if {!$nets_ok}  { lappend warnings "Unrouted nets post-DR: $unrouted_nets / $total_nets ($unrouted_list)" }

# 6. Summary report
set fp_sum [open [file join $rpt_dir "dr_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Detailed Routing Summary (Phase 6.24)"
puts $fp_sum "======================================================================"
puts $fp_sum "Input ODB              : $gr_odb"
puts $fp_sum [format "Die Dimensions         : %.2f um x %.2f um" $die_w $die_h]
puts $fp_sum [format "Core Dimensions        : %.2f um x %.2f um" $core_w $core_h]
puts $fp_sum [format "Total Cells            : %d (placed: %d, unplaced: %d)" $total_insts $placed_insts $unplaced_insts]
puts $fp_sum [format "Std-Cell Area          : %.4f um^2 (Util: %.2f %%)" $std_area $util]
puts $fp_sum [format "I/O Pins Placed        : %d / %d (expected: %d)" $placed_pins $total_pins $expected_pins]
puts $fp_sum [format "Signal/Clk Nets        : %d (routed: %d, unrouted: %d)" $total_nets $routed_nets $unrouted_nets]
puts $fp_sum "DRC Report             : $drc_rpt"
puts $fp_sum "OpenDB Export          : $odb_file"
puts $fp_sum "DEF Export             : $def_file"
puts $fp_sum "Warnings Count         : [llength $warnings]"
puts $fp_sum "Scope                  : Detailed Routing ONLY (no Magic/KLayout signoff)"
puts $fp_sum "======================================================================"
close $fp_sum

# 7. Metrics JSON
set fp_j [open [file join $rpt_dir "dr_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"input_odb\": \"$gr_odb\","
puts $fp_j "  \"total_instances\": $total_insts,"
puts $fp_j "  \"placed_instances\": $placed_insts,"
puts $fp_j "  \"unplaced_instances\": $unplaced_insts,"
puts $fp_j [format "  \"std_cell_area_um2\": %.4f," $std_area]
puts $fp_j [format "  \"utilization_pct\": %.4f," $util]
puts $fp_j "  \"total_io_pins\": $total_pins,"
puts $fp_j "  \"placed_io_pins\": $placed_pins,"
puts $fp_j "  \"expected_io_pins\": $expected_pins,"
puts $fp_j "  \"total_nets\": $total_nets,"
puts $fp_j "  \"routed_nets\": $routed_nets,"
puts $fp_j "  \"unrouted_nets\": $unrouted_nets,"
puts $fp_j "  \"cells_check_pass\": [expr {$cells_ok ? "true" : "false"}],"
puts $fp_j "  \"pins_check_pass\": [expr {$pins_ok ? "true" : "false"}],"
puts $fp_j "  \"nets_check_pass\": [expr {$nets_ok ? "true" : "false"}],"
puts $fp_j "  \"warning_count\": [llength $warnings]"
puts $fp_j "}"
close $fp_j

puts "Detailed routing complete. Reports written to $rpt_dir"

if {!$cells_ok || !$pins_ok || !$nets_ok} {
    puts "ERROR: Detailed routing physical/net validation failed."
    exit 2
}
exit 0
