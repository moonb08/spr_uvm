# regress.do -- compile once, run every test, merge coverage (run from sim/).
#   vsim -c -do "do regress.do"
#   vsim -c -do "do regress.do 5"     ;# 5 seeds of spr_rand_test (default 3)

quietly set NRAND 3
if {$argc >= 1} { quietly set NRAND $1 }

do compile.do
file mkdir logs
file mkdir cov
foreach f [glob -nocomplain cov/*.ucdb] { file delete $f }

quietly set DEMO "+CUR=../vectors/demo_cur.hex +REF=../vectors/demo_ref.hex +EXP_PMIN=552 +EXP_FWHM=86 +EXP_CTR=550 +EXP_VALID=1"

# test  seed  plusargs
quietly set RUNS [list \
    [list spr_smoke_test      1 ""] \
    [list spr_corner_test     1 ""] \
    [list spr_reset_test      1 ""] \
    [list spr_start_busy_test 1 ""] \
    [list spr_bram_test       1 ""] \
    [list spr_file_test       1 $DEMO] ]
for {set i 1} {$i <= $NRAND} {incr i} {
    lappend RUNS [list spr_rand_test [expr {1000 + $i}] "+SPR_NUM_FRAMES=100"]
}

quietly set SUMMARY {}
foreach r $RUNS {
    quietly set t [lindex $r 0]
    quietly set s [lindex $r 1]
    quietly set a [lindex $r 2]
    quietly set tag "${t}_${s}"
    echo "=== $tag $a"
    eval vsim -voptargs=+acc -coverage -onfinish stop -sv_seed $s -l logs/${tag}.log \
        work.tb_top +UVM_TESTNAME=$t $a
    coverage save -onexit cov/${tag}.ucdb
    run -all
    quit -sim

    # verdict from the log
    quietly set fh [open logs/${tag}.log r]
    quietly set txt [read $fh]
    close $fh
    if {[string match "*PASSED*" $txt] && ![string match "*FAILED*" $txt]} {
        lappend SUMMARY "PASS  $tag"
    } else {
        lappend SUMMARY "FAIL  $tag   (see logs/${tag}.log)"
    }
}

echo ""
echo "================ regression summary ================"
foreach l $SUMMARY { echo $l }
echo "===================================================="

# merge + report (older Questa: positional output file; works on newer too)
eval vcover merge cov/merged.ucdb [glob cov/*_*.ucdb]
vcover report -details -cvg -assert -directive -output cov/coverage_report.txt cov/merged.ucdb
echo "coverage report: sim/cov/coverage_report.txt"
echo "HTML (optional):  vcover report -html -htmldir cov/html -details cov/merged.ucdb"

quit -f
