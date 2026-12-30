# =====================================================================
#  upgrade_vivado_project.tcl
#
#  Rebuilds the Vivado projects in this repository with Vivado 2026.1.
#  The PYNQ and DFX projects were made in Vivado 2025.1; the XC7S6 project
#  is already 2026.1. Each command copies one project into  <repo>/build/
#  (the project in the repository is never changed), points it at the HLS
#  IPs in this repository, upgrades the IPs and, with 1, builds the
#  bitstream and exports a new .xsa for Vitis.
#
#  How to use - Vivado 2026.1, Tcl Console:
#     source {<repo>/Tools/Vivado_2026_upgrade/upgrade_vivado_project.tcl}
#     build_pynq_cnn 1     ;# PYNQ-Z2, CNN design (design_1)  -> build/pynq_cnn
#     build_pynq_snn 1     ;# PYNQ-Z2, SNN design (design_3)  -> build/pynq_snn
#     build_dfx 1          ;# PYNQ-Z2, CNN <-> SNN with DFX   -> build/dfx
#     build_xc7s6_spi 1    ;# XC7S6 board with SPI IMU, SNN   -> build/xc7s6_spi
#  Leave out the 1 to only copy and upgrade (then build in the GUI).
#  To run a command again: close the project and delete its build/ folder.
#
#  Notes
#   * The CNN's VHDL (from HLS 2025.1) has one line that Vivado 2026.1
#     rejects ("only supported in VHDL 1076-2019"); the script fixes it in
#     the build copy. If you regenerate the CNN later, run:
#        fix_cnn_vhdl <repo>/build/<project>
#   * DFX needs a licence that includes Dynamic Function eXchange.
#   * The home-made XC7S6 board with the I2C IMU has its own script:
#     HomeMade_XC7S6_SNN_I2C/make_rw_snn.tcl
# =====================================================================

set REPO      [file normalize [file join [file dirname [info script]] .. ..]]
set DEST      $REPO/build
set CNN_REPO  $REPO/CNN/hls_ip            ;# gesture_detect (CNN), from HLS
set SNN_PYNQ  $REPO/SNN/hls_ip/pynq       ;# snn_mlp for the PYNQ-Z2
set SNN_XC7S6 $REPO/SNN/hls_ip/xc7s6      ;# snn_mlp, smaller version for the XC7S6

# ---------------------------------------------------------------------
# Copy the project folder, leaving out caches and old run results
# (Vivado makes them again). Keeps .xpr, .srcs and .gen.
proc copy_project_folder {src dst} {
    set skip {.cache .runs .sim .ip_user_files .hw .Xil .jobs}
    file mkdir $dst
    set names [lsort -unique [concat [glob -nocomplain -tails -directory $src *] \
                                     [glob -nocomplain -tails -directory $src .*]]]
    foreach f $names {
        if {$f eq "." || $f eq ".."} continue
        if {[file isdirectory $src/$f] && [lsearch -exact $skip [file extension $f]] >= 0} continue
        file copy -force $src/$f $dst/$f
    }
}

# ---------------------------------------------------------------------
# Vivado 2026.1 rejects one VHDL-2019 line that HLS 2025.1 writes in its
# AXI master file. Replace it with plain VHDL that does the same thing.
proc find_m_axi_vhd {dir} {
    set out {}
    foreach f [glob -nocomplain -directory $dir -types f *_m_axi.vhd] { lappend out $f }
    foreach d [glob -nocomplain -directory $dir -types d *] { set out [concat $out [find_m_axi_vhd $d]] }
    return $out
}
proc fix_cnn_vhdl {proj_dir} {
    set old {    constant PREFERRED_IMPL   : STRING  := "shiftreg" when (RBUFF_DEPTH <= 32) else BUFFER_IMPL;}
    set new {    function hls_pick_impl(d : INTEGER; dflt : STRING) return STRING is
    begin
        if d <= 32 then return "shiftreg"; else return dflt; end if;
    end function;
    constant PREFERRED_IMPL   : STRING  := hls_pick_impl(RBUFF_DEPTH, BUFFER_IMPL);}
    set n 0
    foreach f [find_m_axi_vhd $proj_dir] {
        set fh [open $f r]; set t [read $fh]; close $fh
        if {[string first $old $t] < 0} continue
        set fh [open $f w]; puts -nonewline $fh [string map [list $old $new] $t]; close $fh
        incr n
        puts "   fixed VHDL-2019 line in [file tail $f]"
    }
    puts "   VHDL fix: $n file(s) changed"
}

# ---------------------------------------------------------------------
proc upgrade_project {src_xpr dst_dir repos {build 0} {new_top ""}} {
    set src_xpr [file normalize $src_xpr]
    if {![file exists $src_xpr]} { error "Project not found: $src_xpr" }
    set name    [file rootname [file tail $src_xpr]]
    set dst_dir [file normalize $dst_dir]
    if {[file exists $dst_dir/$name.xpr]} {
        error "$dst_dir already contains $name.xpr - close the project and delete that folder first."
    }

    puts "\n== 1/5 Copying [file dirname $src_xpr]\n        -> $dst_dir"
    copy_project_folder [file dirname $src_xpr] $dst_dir

    catch {close_project}
    open_project $dst_dir/$name.xpr
    puts "== 2/5 Opened the copy in Vivado [version -short]"

    # --- IP repositories: the HLS IPs in this repository ---
    set found {}
    foreach r $repos {
        if {[file isdirectory $r]} { lappend found [file normalize $r] } \
        else { puts "WARNING: IP repository not found: $r" }
    }
    set_property ip_repo_paths $found [current_project]
    update_ip_catalog -rebuild

    # --- no incremental synthesis (it needs a licence feature some installs lack) ---
    foreach r [get_runs -quiet -filter {IS_SYNTHESIS}] {
        catch {set_property AUTO_INCREMENTAL_CHECKPOINT 0 $r}
        catch {set_property INCREMENTAL_CHECKPOINT {} $r}
    }

    # --- upgrade the IP in every block design ---
    puts "== 3/5 Upgrading IP in the block designs"
    set top [expr {$new_top ne "" ? $new_top : [get_property top [current_fileset]]}]
    set is_dfx [expr {[llength [get_pr_configurations -quiet]] > 0}]
    set blocked {}
    foreach bd [get_files -quiet *.bd] {
        if {[string match *.gen/* $bd]} continue   ;# DFX instance copies are regenerated
        set bdn [file rootname [file tail $bd]]
        puts "   - $bdn"
        open_bd_design $bd
        foreach ip [get_ips -quiet ${bdn}_*] {
            if {[catch {upgrade_ip $ip -log $dst_dir/ip_upgrade.log} msg]} {
                puts "     (not upgraded: $ip)"
            }
        }
        set locked [get_ips -quiet -filter {IS_LOCKED == 1} ${bdn}_*]
        if {[llength $locked]} {
            puts "     WARNING: still locked (IP repository missing?): $locked"
            lappend blocked $bdn
            catch {close_bd_design [get_bd_designs $bdn]}
            continue
        }
        catch {validate_bd_design}
        save_bd_design
        catch {close_bd_design [get_bd_designs $bdn]}
    }

    set top_bd [string map {_wrapper ""} $top]
    if {[lsearch -exact $blocked $top_bd] >= 0 || ($is_dfx && [llength $blocked])} {
        puts "\nSTOPPED: $blocked still has locked IP, and the design you build ($top) needs it."
        puts "         Check the IP folders: $repos"
        return
    }
    if {[llength $blocked]} {
        puts "NOTE: skipped $blocked (not used by the top design $top)."
    }

    # --- regenerate the block designs that are fine ---
    puts "== 4/5 Generating output products"
    foreach bd [get_files -quiet *.bd] {
        if {[string match *.gen/* $bd]} continue
        set bdn [file rootname [file tail $bd]]
        if {[lsearch -exact $blocked $bdn] >= 0} continue
        if {[catch {generate_target all [get_files $bd]} msg]} { puts "   WARNING ($bdn): $msg" }
        catch {export_ip_user_files -of_objects [get_files $bd] -no_script -sync -force -quiet}
    }
    # The repository keeps no generated files, so the wrapper of the top
    # block design may be missing: make it, add it, and set it as top.
    if {$new_top ne ""} {
        set tbd [string map {_wrapper ""} $new_top]
        set w [make_wrapper -files [get_files $tbd.bd] -top -force]
        if {[llength [get_files -quiet $w]] == 0} { add_files -norecurse $w }
        set_property top $new_top [current_fileset]
        update_compile_order -fileset sources_1
    }
    puts "   Top: [get_property top [current_fileset]]"
    fix_cnn_vhdl $dst_dir
    catch {reset_run synth_1}
    puts "== 5/5 Ready: $dst_dir/$name.xpr  (top: $top)"

    if {!$build} {
        puts "   Next: Generate Bitstream in the GUI, or run the command again with 1 at the end."
        return
    }
    set impl [get_runs -filter {IS_IMPLEMENTATION && (PARENT == synth_1 || PARENT == impl_1)}]
    puts "== Building: $impl (this takes a while)"
    launch_runs $impl -to_step write_bitstream -jobs 4
    foreach r $impl { wait_on_run $r }
    if {[catch {
        open_run impl_1
        report_utilization    -file $dst_dir/utilization.txt
        report_timing_summary -file $dst_dir/timing.txt
        report_power          -file $dst_dir/power.txt
    } msg]} { puts "   WARNING: reports not written: $msg" }
    if {[catch {write_hw_platform -fixed -include_bit -force -file $dst_dir/${name}_2026.xsa} msg]} {
        puts "   WARNING: .xsa export failed: $msg"
    } else {
        puts "== Hardware export for Vitis: $dst_dir/${name}_2026.xsa"
    }
    puts "   Reports: utilization.txt, timing.txt, power.txt in $dst_dir"
}

# ---------------------------------------------------------------------
# One command per design
proc build_pynq_cnn {{build 0}} {
    global REPO DEST CNN_REPO SNN_PYNQ
    upgrade_project $REPO/Vivado_PYNQ_CNN_SNN/final_proj_emb_imu_intf/final_proj_emb_imu_intf.xpr \
        $DEST/pynq_cnn [list $CNN_REPO $SNN_PYNQ] $build design_1_wrapper
}
proc build_pynq_snn {{build 0}} {
    global REPO DEST CNN_REPO SNN_PYNQ
    upgrade_project $REPO/Vivado_PYNQ_CNN_SNN/final_proj_emb_imu_intf/final_proj_emb_imu_intf.xpr \
        $DEST/pynq_snn [list $CNN_REPO $SNN_PYNQ] $build design_3_wrapper
}
proc build_dfx {{build 0}} {
    global REPO DEST CNN_REPO SNN_PYNQ
    upgrade_project $REPO/Vivado_PYNQ_DFX/DFX_gest/DFX_gest.xpr \
        $DEST/dfx [list $CNN_REPO $SNN_PYNQ] $build design_1_wrapper
}
proc build_xc7s6_spi {{build 0}} {
    global REPO DEST SNN_XC7S6
    upgrade_project $REPO/Vivado_XC7S6_SNN_SPI/sbigd/sbigd.xpr \
        $DEST/xc7s6_spi [list $SNN_XC7S6] $build design_1_wrapper
}

puts "Loaded (repository: $REPO)"
puts "Commands: build_pynq_cnn | build_pynq_snn | build_dfx | build_xc7s6_spi   (add 1 to also build)"
