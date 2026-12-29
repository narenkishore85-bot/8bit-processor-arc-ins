# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.25 OpenRCX Parasitic Extraction
#
# Input Baseline : Phase 6.24 Detailed-Routed ODB
#                  (asic/output/detailed_route/mnx8_detailed_route.odb)
# Rules          : ORFS sky130hd/rcx_patterns.rules (-> sky130hs/rcx_patterns.rules)
# Scope          : OpenRCX parasitic extraction and SPEF export.
#                  Does NOT reroute, modify SDC/RTL, or claim final timing signoff.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

set dr_odb      [env_or_default MNX8_DR_ODB     "asic/output/detailed_route/mnx8_detailed_route.odb"]
set rcx_rules   [env_or_default MNX8_RCX_RULES  "asic/pdk/rcx_patterns.rules"]
set lib_path    [env_or_default MNX8_LIB        "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path    [env_or_default MNX8_SDC        "asic/constraints/mnx8_sky130.sdc"]
set clk_period  [env_or_default MNX8_CLK_PERIOD "50.0"]
set out_dir     [env_or_default MNX8_RCX_OUT    "asic/output/parasitic_extraction"]
set rpt_dir     [env_or_default MNX8_RCX_RPT    "asic/reports/parasitic_extraction"]
set top_module  [env_or_default MNX8_TOP        "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

foreach {label fpath} [list \
    "Detailed-Route ODB" $dr_odb \
    "OpenRCX Rules"      $rcx_rules \
    "Liberty"            $lib_path \
    "SDC"                $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 OpenRCX Parasitic Extraction (Phase 6.25) ==="
puts "Input DR ODB  : $dr_odb"
puts "OpenRCX Rules : $rcx_rules"
puts "Liberty       : $lib_path"
puts "SDC           : $sdc_path (unmodified)"

# 1. Load Liberty, Phase 6.24 Detailed-Routed ODB, and unmodified SDC
read_liberty $lib_path
read_db $dr_odb
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path
set_propagated_clock [all_clocks]

set db    [ord::get_db]
set block [[$db getChip] getBlock]

set total_nets 0
set routed_nets 0
foreach net [$block getNets] {
    if {[$net isSpecial]} { continue }
    set iterm_cnt [llength [$net getITerms]]
    set bterm_cnt [llength [$net getBTerms]]
    if {[expr {$iterm_cnt + $bterm_cnt}] < 2} { continue }
    incr total_nets
    if {[$net getWire] ne "NULL" && [$net getWire] ne ""} {
        incr routed_nets
    }
}

# 2. Define OpenRCX process corner & extract routed parasitics
if {[catch {define_process_corner -ext_model_index 0 X} dpc_err]} {
    puts "ERROR: define_process_corner failed: $dpc_err"
    exit 1
}

if {[catch {extract_parasitics -ext_model_file $rcx_rules} ext_err]} {
    puts "ERROR: extract_parasitics failed: $ext_err"
    exit 1
}

# 3. Export SPEF and extracted ODB
set spef_file [file join $out_dir "mnx8_post_route.spef"]
set odb_file  [file join $out_dir "mnx8_extracted.odb"]

if {[catch {write_spef $spef_file} sp_err]} {
    puts "ERROR: write_spef failed: $sp_err"
    exit 1
}
write_db $odb_file

if {![file exists $spef_file] || [file size $spef_file] == 0} {
    puts "ERROR: Generated SPEF is missing or empty: $spef_file"
    exit 1
}

set spef_bytes [file size $spef_file]

# 4. Write summary & metrics JSON
set fp_sum [open [file join $rpt_dir "rcx_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — OpenRCX Parasitic Extraction Summary (Phase 6.25)"
puts $fp_sum "======================================================================"
puts $fp_sum "Input ODB              : $dr_odb"
puts $fp_sum "OpenRCX Rules          : $rcx_rules"
puts $fp_sum "Extraction Corner      : X (ext_model_index 0)"
puts $fp_sum [format "Signal/Clk Nets        : %d (routed: %d)" $total_nets $routed_nets]
puts $fp_sum "SPEF Output            : $spef_file ($spef_bytes bytes)"
puts $fp_sum "Extracted ODB          : $odb_file"
puts $fp_sum "Scope                  : Parasitic Extraction ONLY (no signoff STA)"
puts $fp_sum "======================================================================"
close $fp_sum

set fp_j [open [file join $rpt_dir "rcx_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"input_odb\": \"$dr_odb\","
puts $fp_j "  \"rcx_rules\": \"$rcx_rules\","
puts $fp_j "  \"corner\": \"X\","
puts $fp_j "  \"total_nets\": $total_nets,"
puts $fp_j "  \"routed_nets\": $routed_nets,"
puts $fp_j "  \"spef_file\": \"$spef_file\","
puts $fp_j "  \"spef_bytes\": $spef_bytes"
puts $fp_j "}"
close $fp_j

puts "OpenRCX extraction complete: $spef_file ($spef_bytes bytes)"
exit 0
