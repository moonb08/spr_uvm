# run.do -- compile and run one test (run from sim/).
#
#   GUI   : vsim -do "do run.do spr_rand_test"
#   batch : vsim -c -do "do run.do spr_rand_test 1234"
#   extra plusargs as a braced 3rd argument:
#           vsim -c -do "do run.do spr_rand_test random {+SPR_NUM_FRAMES=200}"
#           vsim -c -do "do run.do spr_file_test 1 {+CUR=../vectors/demo_cur.hex +REF=../vectors/demo_ref.hex +EXP_PMIN=552 +EXP_FWHM=86 +EXP_CTR=550 +EXP_VALID=1}"
#
# $1 test (default spr_smoke_test)   $2 seed (default random)   $3 plusargs
# 4th arg "nocomp" skips the compile step.

quietly set TEST  spr_smoke_test
quietly set SEED  random
quietly set EXTRA ""
quietly set COMP  1
if {$argc >= 1} { quietly set TEST  $1 }
if {$argc >= 2} { quietly set SEED  $2 }
if {$argc >= 3} { quietly set EXTRA $3 }
if {$argc >= 4} { if {"$4" == "nocomp"} { quietly set COMP 0 } }

if {$COMP} { do compile.do }

file mkdir logs
file mkdir cov
quietly set TAG "${TEST}_${SEED}"
if {$SEED == "random"} { quietly set TAG "${TEST}_[clock seconds]" }

eval vsim -voptargs=+acc -coverage -assertdebug -onfinish stop \
    -sv_seed $SEED -l logs/${TAG}.log \
    work.tb_top +UVM_TESTNAME=$TEST $EXTRA

coverage save -onexit cov/${TAG}.ucdb

if {![batch_mode]} {
    log -r /*
    add wave -divider "read interface"
    add wave /tb_top/clk /tb_top/rd_if/rst_n /tb_top/rd_if/start_btn \
             /tb_top/rd_if/busy /tb_top/rd_if/frame_done /tb_top/rd_if/result_ready
    add wave -radix unsigned /tb_top/rd_if/p_min /tb_top/rd_if/fwhm \
             /tb_top/rd_if/fwhm_center /tb_top/rd_if/fwhm_valid
    add wave -divider "write interface (port A)"
    add wave /tb_top/wr_if/en /tb_top/wr_if/we -radix hex /tb_top/wr_if/addr \
             /tb_top/wr_if/wrdata /tb_top/wr_if/rddata
    add wave -divider "FSMs"
    add wave -radix unsigned /tb_top/dut/u_stream/state /tb_top/dut/u_stream/u_pipe/u_centroid/state \
             /tb_top/dut/u_stream/u_pipe/u_fwhm/state
}

run -all

if {[batch_mode]} { quit -f }
