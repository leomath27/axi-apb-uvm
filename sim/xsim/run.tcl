# -----------------------------------------------------------------------------
# Vivado xsim flow, no Python or make needed.
#
# From a Vivado Tcl Shell (Windows or Linux), at the repo root:
#
#   source sim/xsim/run.tcl                         ;# smoke_test, seed 1
#   set TEST reset_test; set SEED 7; source sim/xsim/run.tcl
#   set MUTANT M5; set TEST smoke_test; source sim/xsim/run.tcl
#   set GUI 1; source sim/xsim/run.tcl              ;# open the waveform viewer
#
# Coverage HTML report after one or more runs:
#   cd build/xsim/golden; exec xcrg -report_format html -dir ./func_cov \
#        -cc_dir ./code_cov -cc_db code_cov -report_dir ./cov_html
# -----------------------------------------------------------------------------
if {![info exists TEST]}   { set TEST smoke_test }
if {![info exists SEED]}   { set SEED 1 }
if {![info exists MUTANT]} { set MUTANT "" }
if {![info exists GUI]}    { set GUI 0 }

set root [file normalize [file join [file dirname [info script]] ../..]]
set tag  [expr {$MUTANT eq "" ? "golden" : $MUTANT}]
set bdir [file join $root build xsim $tag]
file mkdir $bdir
cd $bdir

set srcs [list \
  tb/if/axi_apb_params_pkg.sv rtl/axi_lite_apb_bridge.sv \
  tb/if/axi_lite_if.sv tb/if/apb_if.sv tb/if/rst_if.sv \
  tb/sva/axi_apb_sva.sv tb/sva/sva_bind.sv \
  tb/axi_apb_tb_pkg.sv tb/top/tb_top.sv]
set files {}
foreach f $srcs { lappend files [file join $root $f] }

set defs {}
if {$MUTANT ne ""} { set defs [list -d MUTANT_$MUTANT] }

puts "== xvlog ($tag)"
exec xvlog -sv -L uvm -i [file join $root tb] {*}$defs {*}$files >@ stdout 2>@ stderr

puts "== xelab"
exec xelab tb_top sva_bind -L uvm -timescale 1ns/1ps -s tb_snap --debug typical \
     -cc_type sbct -cc_db code_cov -cc_dir ./code_cov >@ stdout 2>@ stderr

puts "== xsim $TEST seed $SEED"
set run_args [list tb_snap -sv_seed $SEED \
  -testplusarg UVM_TESTNAME=$TEST -testplusarg UVM_NO_RELNOTES \
  -cov_db_dir ./func_cov -cov_db_name ${TEST}_s$SEED]
if {$GUI} {
  exec xsim {*}$run_args -gui &
} else {
  exec xsim {*}$run_args -R -log ${TEST}_s$SEED.log >@ stdout 2>@ stderr
}
cd $root
