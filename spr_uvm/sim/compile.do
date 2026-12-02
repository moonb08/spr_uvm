# compile.do -- build the work library (run from sim/).
#   vsim -c -do "do compile.do; quit -f"
#
# Questa finds uvm_pkg / uvm_macros.svh on its own. To force a specific UVM
# source tree instead, set the UVM_HOME environment variable.
# Extra vlog defines: set SPR_DEFINES, e.g.
#   (bash)        export SPR_DEFINES="+define+SPR_NO_SVA"
#   (PowerShell)  $env:SPR_DEFINES="+define+SPR_IMAGE_WIDTH=256 +define+SPR_ADDR_WIDTH=8 +define+SPR_BRAM_AW=10"

if {[batch_mode]} { onerror {quit -f -code 1} }

quietly set UVM_ARGS ""
if {[info exists ::env(UVM_HOME)]} {
    quietly set UVM_ARGS "+define+UVM_NO_DPI +incdir+$::env(UVM_HOME)/src $::env(UVM_HOME)/src/uvm_pkg.sv"
    echo "compile.do: using UVM from $::env(UVM_HOME)"
}
quietly set DEFS ""
if {[info exists ::env(SPR_DEFINES)]} { quietly set DEFS $::env(SPR_DEFINES) }

if {[file exists work]} { vdel -lib work -all }
vlib work
vmap work work

# RTL with code coverage (statement, branch, condition, expression, FSM)
eval vlog -work work -sv -timescale 1ns/1ps +cover=bcesf $DEFS -f rtl.f

# Testbench (no code coverage on TB code)
eval vlog -work work -sv -timescale 1ns/1ps $DEFS $UVM_ARGS -f tb.f
