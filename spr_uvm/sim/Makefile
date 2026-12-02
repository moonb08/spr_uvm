# Makefile -- Questa flow (Linux / lab machines). On Windows use the .do
# files directly from PowerShell, e.g.  vsim -c -do "do run.do spr_rand_test"
#
#   make run TEST=spr_rand_test SEED=7 ARGS="+SPR_NUM_FRAMES=200"
#   make gui TEST=spr_reset_test
#   make file_test                      # demo vectors + Python golden values
#   make regress NRAND=5
#   make cov_html

TEST  ?= spr_smoke_test
SEED  ?= random
ARGS  ?=
NRAND ?= 3

DEMO_ARGS = +CUR=../vectors/demo_cur.hex +REF=../vectors/demo_ref.hex $(shell cat ../vectors/demo_expected.txt)

.PHONY: compile run gui file_test regress cov_html clean

compile:
	vsim -c -do "do compile.do; quit -f"

run:
	vsim -c -do "do run.do $(TEST) $(SEED) {$(ARGS)}"

gui:
	vsim -do "do run.do $(TEST) $(SEED) {$(ARGS)}"

file_test:
	vsim -c -do "do run.do spr_file_test 1 {$(DEMO_ARGS)}"

regress:
	vsim -c -do "do regress.do $(NRAND)"

cov_html:
	vcover report -html -htmldir cov/html -details cov/merged.ucdb

clean:
	rm -rf work transcript *.wlf wlf* logs cov vsim.dbg *.vstf modelsim.ini.bak
