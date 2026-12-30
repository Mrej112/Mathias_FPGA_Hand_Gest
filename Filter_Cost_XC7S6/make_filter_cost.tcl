# =====================================================================
# make_filter_cost.tcl  -  FIR and IIR filter cost on the home-made XC7S6
#
# Builds the FIR filter and the IIR filter the same way, each in its own
# Vivado project, so their numbers can be compared directly:
#   - same ports, same input/output handling (imu_fir_lite / imu_iir_lite)
#   - part xc7s6ftgb196-2, 12 MHz clock, out-of-context (filter only,
#     no IMU controller, SNN or pins), synthesis + implementation
#   - before building, each filter is simulated against the bit-exact
#     Python model (tv_*.mem) and must print PASS
#
# Vivado Tcl Console (Vivado 2026.1):
#     close_project          ;# only if a project is open
#     source {<this folder>/make_filter_cost.tcl}
#
# Result (about 5 minutes):
#   build/fir_lite/fir_lite.xpr
#   build/iir_lite/iir_lite.xpr
#   build/reports/   (the results of our run are in reports/)
#       filter_cost_summary.txt          <- the comparison table
#       fir_lite_utilization.txt, _timing.txt, _power.txt
#       iir_lite_utilization.txt, _timing.txt, _power.txt
# Open either .xpr afterwards to look at the reports in the GUI
# (Open Implemented Design -> Reports).
# =====================================================================
set here [file normalize [file dirname [info script]]]
set DEST [file join $here build]   ;# Vivado projects + reports are created here
set PART xc7s6ftgb196-2
set REP  $DEST/reports
file mkdir $REP

proc num_after {txt label} {
    # first number in the table row that starts with $label
    if {[regexp -line "^\\|\\s*${label}\\*?\\s*\\|\\s*(\[0-9.\]+)" $txt -> v]} { return $v }
    return "?"
}

proc build_filter {name top} {
    global here DEST PART REP
    set pdir $DEST/$name
    if {[file exists $pdir]} {
        error "$pdir already exists - delete it (or the whole filter_cost folder) and run again"
    }
    puts "\n================ $name ================"
    create_project $name $pdir -part $PART
    set_property target_language VHDL [current_project]

    # copy the sources into the project, so it stands on its own
    import_files -norecurse [list $here/${top}.vhd]
    import_files -fileset constrs_1 -norecurse [list $here/filter_cost.xdc]
    import_files -fileset sim_1 -norecurse [list $here/tb_${top}.v $here/model/tv_in.mem $here/model/tv_[string range $top 4 6].mem]
    set_property top $top [get_filesets sources_1]
    set_property top tb_$top [get_filesets sim_1]
    set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
    update_compile_order -fileset sources_1
    update_compile_order -fileset sim_1

    # ---- 1. simulation against the Python model
    launch_simulation -simset sim_1 -mode behavioral
    close_sim -force
    set log [glob -nocomplain $pdir/${name}.sim/sim_1/behav/xsim/simulate.log]
    set ok 0
    if {$log ne ""} {
        set f [open $log r]; set txt [read $f]; close $f
        set ok [regexp {TB_[A-Z]+_LITE PASS} $txt]
    }
    if {!$ok} { error "$name: simulation did not PASS - see $pdir/${name}.sim/sim_1/behav/xsim/simulate.log" }
    puts "$name: simulation PASS"

    # ---- 2. out-of-context synthesis + implementation
    set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-mode out_of_context} -objects [get_runs synth_1]
    catch { set_property AUTO_INCREMENTAL_CHECKPOINT 0 [get_runs synth_1] }
    catch { set_property AUTO_INCREMENTAL_CHECKPOINT 0 [get_runs impl_1] }
    launch_runs impl_1 -jobs 4
    wait_on_run impl_1
    if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "$name: implementation failed - see the impl_1 log" }

    open_run impl_1
    report_utilization    -file $REP/${name}_utilization.txt
    report_timing_summary -file $REP/${name}_timing.txt
    report_power          -file $REP/${name}_power.txt
    set u [report_utilization -return_string]
    set p [report_power -return_string]
    set r [dict create \
        lut   [num_after $u "Slice LUTs"] \
        lutm  [num_after $u "LUT as Memory"] \
        ff    [num_after $u "Slice Registers"] \
        bram  [num_after $u "Block RAM Tile"] \
        dsp   [num_after $u "DSPs"] \
        wns   [format %.3f [get_property SLACK [get_timing_paths -max_paths 1 -setup]]] \
        ptot  [num_after $p "Total On-Chip Power \\(W\\)"] \
        pdyn  [num_after $p "Dynamic \\(W\\)"] ]
    close_design
    close_project
    return $r
}

set fir [build_filter fir_lite imu_fir_lite]
set iir [build_filter iir_lite imu_iir_lite]

set lines {}
lappend lines "Filter cost on the home-made XC7S6 (xc7s6ftgb196-2), 12 MHz, out-of-context, post-route"
lappend lines "Both filters: same ports and I/O handling, one shared multiplier for all 6 axes."
lappend lines ""
lappend lines [format "%-26s %10s %10s" "" "FIR" "IIR"]
foreach {key label} {lut "Slice LUTs" lutm "  of which LUT as memory" ff "Slice registers (FF)" bram "Block RAM tiles" dsp "DSPs" wns "WNS (ns)" ptot "Total on-chip power (W)" pdyn "Dynamic power (W)"} {
    lappend lines [format "%-26s %10s %10s" $label [dict get $fir $key] [dict get $iir $key]]
}
lappend lines [format "%-26s %10s %10s" "Clocks per value" 35 15]
lappend lines [format "%-26s %10s %10s" "Multiplications per value" 32 10]
lappend lines [format "%-26s %10s %10s" "Stored values per axis" "32 x 16 bit" "8 x 32 bit"]
set f [open $REP/filter_cost_summary.txt w]; puts $f [join $lines "\n"]; close $f
puts "\n[join $lines "\n"]\n\nWritten to $REP/filter_cost_summary.txt"
