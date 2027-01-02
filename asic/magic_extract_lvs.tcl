# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.30 Magic GDSII-to-SPICE Extraction for LVS
# Run with:
#   magic -dnull -noconsole -rcfile $PDK_ROOT/sky130A/libs.tech/magic/sky130A.magicrc asic/magic_extract_lvs.tcl
# ==============================================================================

set gds_in    [file normalize "asic/output/gdsii/mnx8_processor_top.gds"]
set out_dir   [file normalize "asic/output/physical_verification"]
set spice_out [file normalize "$out_dir/mnx8_magic_extracted.spice"]
set ext_dir   [file normalize "$out_dir/magic_ext"]

file mkdir $out_dir
file mkdir $ext_dir

if {![file exists $gds_in] || [file size $gds_in] == 0} {
    puts stderr "ERROR: Missing or empty GDSII file: $gds_in"
    quit -noprompt
}

puts "=== Magic LVS Extraction: $gds_in ==="
gds flatglob *__fill_*
gds flatglob *__decap_*
gds flatglob VIA_*
gds read $gds_in
load processor_top
select top cell
cd $ext_dir
extract do local
extract no capacitance
extract no coupling
extract no resistance
extract all
ext2spice lvs
ext2spice -o $spice_out

if {![file exists $spice_out] || [file size $spice_out] == 0} {
    puts stderr "ERROR: Magic failed to write extracted SPICE: $spice_out"
    quit -noprompt
}

puts "Magic LVS extraction complete: $spice_out ([file size $spice_out] bytes)"
quit -noprompt
