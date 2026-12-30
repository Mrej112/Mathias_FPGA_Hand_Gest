# =====================================================================
#  make_rw_snn.tcl
#
#  Puts the team's XC7S6 SNN design (sbigd, SPI IMU) on my home-made XC7S6
#  board, whose IMU is wired for I2C:
#    * IMU over I2C (i2c_ctrl) instead of SPI (spi_ctrl)
#    * this board's pins (rw_snn.xdc) instead of constr_mads.xdc
#    * LEDs not inverted (this board's LEDs are active-high)
#    * buttons: BUTTON_1 = start window, BUTTON_3 = reset (both active-low,
#      as the design expects - no change needed)
#  Everything else (window, IIR filter, BRAM, SNN, UART) is unchanged.
#  The source project is only copied, never changed.
#
#  How to use - Vivado 2026.1, Tcl Console:
#     source {<repo>/HomeMade_XC7S6_SNN_I2C/make_rw_snn.tcl}
#     make_rw_snn            ;# copy + edit + build bitstream  -> <repo>/build/rw_snn
#     make_rw_snn 0          ;# copy + edit only (no build)
#  Everything it needs is in this repository: the team's SPI project
#  (Vivado_XC7S6_SNN_SPI/sbigd) and the SNN IP (SNN/hls_ip/xc7s6).
#  To run again: close the project and delete build/rw_snn first.
# =====================================================================

set RW_DIR  [file dirname [file normalize [info script]]]
set RW_REPO [file normalize $RW_DIR/..]
set RW_SRC  $RW_REPO/Vivado_XC7S6_SNN_SPI/sbigd   ;# team's XC7S6 SNN project with SPI IMU (sbigd.xpr)
set RW_IP   $RW_REPO/SNN/hls_ip/xc7s6             ;# the SNN IP for the XC7S6
set RW_DST  $RW_REPO/build/rw_snn                 ;# new project for the home-made board

# IMU register values (see i2c_ctrl.vhd). i2c_ctrl reads WHO_AM_I and sets
# +-4 g itself (0x40 on an LSM6DSO32, 0x48 on an LSM6DS3/-TR-C); RW_CFG_XL is
# only used if the chip answers with an unknown ID. Gyro: 0x40 = 104 Hz,
# +-250 dps on both chips.
set RW_CFG_XL 64
set RW_CFG_G  64

proc rw_copy {src dst} {
    set skip {.cache .runs .sim .ip_user_files .hw .Xil .jobs}
    file mkdir $dst
    set names [lsort -unique [concat [glob -nocomplain -tails -directory $src *] \
                                     [glob -nocomplain -tails -directory $src .*]]]
    foreach f $names {
        if {$f eq "." || $f eq ".."} continue
        if {[file isdirectory $src/$f] && [lsearch -exact $skip [file extension $f]] >= 0} continue
        if {[string match *_2026.xsa $f]} continue
        if {[string match *.mcs $f] || [string match *.prm $f]} continue   ;# flash files belong to the other board
        file copy -force $src/$f $dst/$f
    }
}

# connect pin a to pin/port b; fine if they already share a net
proc rw_link {a b} {
    if {[catch {connect_bd_net $a $b} msg]} { puts "   (link note: $msg)" }
}

# delete ports/pins together with their nets
proc rw_drop {objs} {
    foreach o $objs {
        if {$o eq ""} continue
        set n [get_bd_nets -quiet -of_objects $o]
        if {[llength $n]} { catch {delete_bd_objs $n} }
        catch {delete_bd_objs $o}
    }
}

proc make_rw_snn {{build 1}} {
    global RW_DIR RW_SRC RW_DST RW_IP RW_CFG_XL RW_CFG_G
    if {![file exists $RW_SRC/sbigd.xpr]} { error "Not found: $RW_SRC/sbigd.xpr" }
    if {![file exists $RW_IP/component.xml]} { error "SNN IP not found in $RW_IP" }
    if {[file exists $RW_DST]} { error "$RW_DST already exists - close the project and delete that folder first." }
    foreach f {i2c_ctrl.vhd rw_snn.xdc} {
        if {![file exists $RW_DIR/$f]} { error "Missing $RW_DIR/$f (keep it next to this script)." }
    }

    puts "\n== 1/6 Copying $RW_SRC -> $RW_DST"
    catch {close_project}
    rw_copy $RW_SRC $RW_DST
    file mkdir $RW_DST/rw_src
    file copy -force $RW_DIR/i2c_ctrl.vhd $RW_DST/rw_src/i2c_ctrl.vhd
    file copy -force $RW_DIR/rw_snn.xdc   $RW_DST/rw_src/rw_snn.xdc
    open_project $RW_DST/sbigd.xpr

    # the SNN IP from this repository (the team project pointed to a folder on another PC)
    set_property ip_repo_paths [list [file normalize $RW_IP]] [current_project]
    update_ip_catalog -rebuild
    foreach ip [get_ips -quiet -filter {IS_LOCKED == 1}] {
        catch {upgrade_ip $ip -log $RW_DST/ip_upgrade.log}
    }
    foreach r [get_runs -quiet -filter {IS_SYNTHESIS}] {
        catch {set_property AUTO_INCREMENTAL_CHECKPOINT 0 $r}
        catch {set_property INCREMENTAL_CHECKPOINT {} $r}
    }

    puts "== 2/6 Sources and pins"
    add_files -norecurse $RW_DST/rw_src/i2c_ctrl.vhd
    foreach f [get_files -quiet -of_objects [get_filesets constrs_1]] {
        puts "   removing old constraints: [file tail $f]"
        remove_files -fileset constrs_1 $f
    }
    add_files -fileset constrs_1 -norecurse $RW_DST/rw_src/rw_snn.xdc
    set_property target_constrs_file $RW_DST/rw_src/rw_snn.xdc [current_fileset -constrset]
    update_compile_order -fileset sources_1

    puts "== 3/6 Block design: SPI -> I2C"
    open_bd_design [get_files design_1.bd]
    set H /IMU_controller
    delete_bd_objs [get_bd_cells $H/spi_ctrl_0]
    rw_drop [get_bd_ports -quiet {MISO MOSI CS SPICLK}]
    rw_drop [get_bd_pins  -quiet [list $H/MISO_0 $H/MOSI_0 $H/CS_0 $H/SPICLK_0]]

    create_bd_cell -type module -reference i2c_ctrl $H/i2c_ctrl_0
    set_property -dict [list CONFIG.CFG_XL $RW_CFG_XL CONFIG.CFG_G $RW_CFG_G] [get_bd_cells $H/i2c_ctrl_0]
    set I $H/i2c_ctrl_0
    rw_link [get_bd_pins $I/clk]        [get_bd_pins $H/clock_div_0/clk]
    rw_link [get_bd_pins $I/rst]        [get_bd_pins $H/clock_div_0/rst]
    rw_link [get_bd_pins $I/sleep_in]   [get_bd_pins $H/Address_handler/sleep_out]
    rw_link [get_bd_pins $I/addr_in]    [get_bd_pins $H/Address_handler/dout]
    rw_link [get_bd_pins $I/data_out]   [get_bd_pins $H/concat_nibbles_0/data_in]
    rw_link [get_bd_pins $I/data_ready] [get_bd_pins $H/concat_nibbles_0/ready_in]
    rw_link [get_bd_pins $I/data_ready] [get_bd_pins $H/Address_handler/strobe]
    # (clk_slow is not used by i2c_ctrl; err is left open)

    create_bd_pin  -dir IO $H/SDA
    create_bd_pin  -dir IO $H/SCL
    create_bd_port -dir IO imu_sda
    create_bd_port -dir IO imu_scl
    rw_link [get_bd_pins $I/SDA] [get_bd_pins $H/SDA]
    rw_link [get_bd_pins $I/SCL] [get_bd_pins $H/SCL]
    rw_link [get_bd_ports imu_sda] [get_bd_pins $H/SDA]
    rw_link [get_bd_ports imu_scl] [get_bd_pins $H/SCL]

    # The team design copies the UART line and "prediction ready" to two
    # extra pins (sout_gpio, shift_load_gpio) for a scope. This board has
    # no pins for them: remove only the ports, the UART net itself stays.
    foreach p {sout_gpio shift_load_gpio} {
        set o [get_bd_ports -quiet $p]
        if {$o ne ""} { delete_bd_objs $o; puts "   removed debug port $p" }
    }

    puts "== 4/6 Block design: LEDs active-high"
    rw_drop [get_bd_pins -quiet /ilvector_logic_1/Res]
    catch {delete_bd_objs [get_bd_cells /ilvector_logic_1]}
    rw_link [get_bd_pins /ilconcat_0/dout] [get_bd_ports leds]

    # check that every i2c_ctrl input is connected
    foreach p {clk rst sleep_in addr_in data_out data_ready SDA SCL} {
        if {[llength [get_bd_nets -quiet -of_objects [get_bd_pins $I/$p]]] == 0} {
            puts "   WARNING: i2c_ctrl_0/$p is not connected"
        }
    }
    validate_bd_design
    save_bd_design

    puts "== 5/6 Generating (global synthesis, so the I2C tristate pins work)"
    # Out-of-context synthesis would turn SDA/SCL into plain logic (the "all zeros" bug)
    set_property synth_checkpoint_mode None [get_files design_1.bd]
    generate_target all [get_files design_1.bd]
    # The repository copy has no generated folder, so Vivado dropped the
    # wrapper when the project opened and picked another top by itself.
    # Make the wrapper, add it if it is missing, and set it as top.
    set w [make_wrapper -files [get_files design_1.bd] -top -force]
    if {[llength [get_files -quiet $w]] == 0} { add_files -norecurse $w }
    set_property top design_1_wrapper [current_fileset]
    update_compile_order -fileset sources_1
    puts "   Top: [get_property top [current_fileset]]"
    foreach r [get_runs -quiet -filter {IS_SYNTHESIS}] {
        catch {set_property AUTO_INCREMENTAL_CHECKPOINT 0 $r}
        catch {set_property INCREMENTAL_CHECKPOINT {} $r}
    }
    reset_run synth_1
    puts "== 6/6 Project ready: $RW_DST/sbigd.xpr"

    if {!$build} { puts "   Next: Generate Bitstream (or run make_rw_snn again with 1)."; return }
    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1
    open_run impl_1
    report_utilization       -file $RW_DST/rw_snn_utilization.txt
    report_timing_summary    -file $RW_DST/rw_snn_timing.txt
    report_power             -file $RW_DST/rw_snn_power.txt
    puts "== Done. Bitstream: $RW_DST/sbigd.runs/impl_1/design_1_wrapper.bit"
    puts "   Reports: rw_snn_utilization.txt, rw_snn_timing.txt, rw_snn_power.txt in $RW_DST"
}

puts "Loaded. Command: make_rw_snn   (make_rw_snn 0 = project only, no build)"
