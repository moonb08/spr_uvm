# SPRi accelerator: RTL + UVM environment (Questa)

DUT: `spr_top` (image BRAM + streamer + background subtraction + centroid + FWHM).
The UVM bench drives BRAM Port A exactly as the AXI BRAM Controller does on the
ZedBoard, so everything below the Vivado block design is verified.

```
rtl/            spr_top, image_stream, spr_pipeline, bg_subtraction, roi_centroid, fwhm_calc (unchanged)
                spr_accel_top.v  (FPGA top, needs Vivado BD wrapper: NOT compiled for sim)
tb/             tb_top, spr_wr_if / spr_rd_if (with DRV_MP / MON_MP modports), packages
  agents/wr     WRITE agent: Write BFM (driver) + sequencer + Write Monitor   (BRAM Port A)
  agents/rd     READ agent:  Read BFM (driver)  + sequencer + Read Monitor    (reset, start, results)
  env/          cfg, spr_ref_calc (bit-exact math), spr_ref_model (component + ref memory),
                spr_scoreboard (compare only), coverage, env + virtual sequencer, frame generator
  seqs/         agent sequences + virtual sequences (the "Generator")
  tests/        7 tests
  sva/          white-box assertions, bound into the RTL (no RTL edits)
sim/            compile.do, run.do, regress.do, Makefile, rtl.f, tb.f
scripts/        spr_model.py  (Python twin of the SV reference model; writes demo vectors)
vectors/        demo_cur.hex / demo_ref.hex + expected plusargs
```

## How it maps to the Maven "Typical TB Environment" slide

| Slide | This bench |
|---|---|
| Tests | `tests/spr_tests.sv` |
| Generator | virtual sequences (`seqs/spr_vseqs.sv`) on `vsqr`, feeding both agents' sequencers |
| Write BFM / Write Monitor | `spr_wr_driver` / `spr_wr_monitor` on `virtual spr_wr_if.DRV_MP` / `.MON_MP` |
| Read BFM / Read Monitor | `spr_rd_driver` / `spr_rd_monitor` on `virtual spr_rd_if.DRV_MP` / `.MON_MP` |
| Reference Model + Ref_model Memory | `spr_ref_model` with `ref_mem[1280]`, math in `spr_ref_calc` |
| ScoreBoard | `spr_scoreboard` (compares only) |
| Mailboxes (pink arrows) | `uvm_tlm_analysis_fifo` (a mailbox behind an analysis export); generator-to-BFM is the sequencer/`seq_item_port` handshake |
| Interfaces / virtual interfaces (blue arrows) | `spr_wr_if`, `spr_rd_if`, passed from `tb_top` through `uvm_config_db` into the env config |

Data flow: Write Monitor -> `ref_mdl.wr_fifo`; Read Monitor -> `ref_mdl.rd_fifo` and `sb.act_fifo`;
reference model -> `sb.exp_fifo` (one expected result per `frame_done`) and `sb.rb_fifo` (read-back).
The scoreboard does `act_fifo.get()` then `exp_fifo.get()`, so actual and expected pair in order.

## Run

From `sim/` (PowerShell or bash):

```
vsim -c -do "do run.do spr_smoke_test"                       # batch
vsim    -do "do run.do spr_rand_test"                        # GUI with waves
vsim -c -do "do run.do spr_rand_test 7 {+SPR_NUM_FRAMES=300}"
vsim -c -do "do run.do spr_file_test 1 {+CUR=../vectors/demo_cur.hex +REF=../vectors/demo_ref.hex +EXP_PMIN=552 +EXP_FWHM=86 +EXP_CTR=550 +EXP_VALID=1}"
vsim -c -do "do regress.do"                                  # all tests + merged coverage
```
Linux: `make run TEST=spr_reset_test`, `make regress`, `make file_test`, `make cov_html`.

Your own frames: point `+CUR/+REF` at `frame_to_hex.py` output and pass its golden
values as `+EXP_*`. The scoreboard checks them against the DUT **and** against the
SV model, so a drift between the Python and SV models is reported separately.

## Tests

| test | what it does |
|---|---|
| `spr_smoke_test` | 2 directed frames |
| `spr_rand_test` | constrained-random frames (11 profile kinds), reload/no-reload, shuffled/gapped loads, junk in pad bits, read-backs |
| `spr_corner_test` | every kind x 4 depth classes, edge-touching dips, single pixels at 0/1/W-2/W-1, full-scale numerator, depth 1-6 rounding, two dips, ramp |
| `spr_file_test` | frame from hex files + optional Python golden values |
| `spr_reset_test` | reset at 6 points (streaming, divider, FWHM scan), re-run same memory; reset idle; start held through reset |
| `spr_start_busy_test` | press while busy, press longer than a frame, back-to-back, second press swept across the end of a frame |
| `spr_bram_test` | full read-back, byte-lane writes, unaligned and out-of-range accesses (aliasing check), frame on the patched memory |

## What is checked

- **Reference model**: reference memory built from observed Port-A writes (byte accurate);
  prediction taken when `busy` rises; reset drops the in-flight prediction; one expected result
  per `frame_done`, plus expected read data for every Port-A access (read-first).
- **Scoreboard**: compares `p_min`, `fwhm`, `fwhm_center`, `fwhm_valid` and frame latency, and
  the read-back data. **Fails the test if fewer than N frames were compared** (no vacuous passes).
- **SVA** (bound): FSM transitions of all three FSMs, read burst = 1280 consecutive addresses,
  1280 `valid_in` pulses, divider length and div-by-zero path, SCAN = W+1 cycles,
  `dip_depth`/`diff_pixel` arithmetic, FWHM formula and edge ordering, sticky `result_ready`,
  LED decode, X checks, completion bound. Failures are reported as `UVM_ERROR`.
- **Coverage**: `cg_frame` (p_min zones, fwhm classes, validity reason x depth class, rounding,
  segments, accumulator above 2^31, reused memory), `cg_wr` (byte lanes, first/last/out-of-range,
  gaps, alignment), `cg_rd` (press width, press while busy, reset point, start held at reset).
  Plus RTL code coverage (`+cover=bcesf`).

## How this was checked before delivery (no Questa licence here)

- Whole bench elaborated with slang against the Accellera UVM library: 0 errors.
- RTL simulated on 61 frames (Icarus): results and latency match the SV reference model
  and its Python twin on all 61.
- All SVA run under Verilator through every scenario above: 0 failures on the real RTL;
  4 injected RTL bugs each caught by the intended assertion.
- All 43 `randomize()` calls proven satisfiable (z3).
- **Not run end-to-end under Questa/UVM.** Expect possible small tool-version tweaks
  (most likely `vcover merge` syntax in `regress.do`).

## Design observations from this work

1. **Latency is data-dependent**: 2W+7 = 2567 cycles with a dip, W+7 = 1287 with no dip
   (FWHM skips its scan). Fine for `result_ready` polling; anything using a fixed wait must use 2567.
2. **`p_min = 0` is ambiguous**: a frame with no dip (den = 0) returns the same `p_min` as a real
   dip at column 0, and `fwhm_valid = 0` also covers edge-clipped dips. A `dip_found`
   (max_depth != 0) bit in GPIO1 ch2 would remove this.
3. **Start held high through reset auto-starts a frame** (btn_sync resets to 000, so a held level
   looks like a rising edge). Low risk on the board because the GPIO resets too, but the Tcl must
   write 0 after 1.
4. Start presses during `busy` are dropped, not queued.
5. FWHM spans first-to-last half-max crossing, so two separated dips report one wide FWHM.
6. Port-A words 1280-2047 are inside the 8 KB AXI window but not backed by memory:
   writes are dropped, reads return X in sim. No aliasing into the image.

## Geometry

Defaults match the board (W = 1280). For faster sims:
`SPR_DEFINES="+define+SPR_IMAGE_WIDTH=256 +define+SPR_ADDR_WIDTH=8 +define+SPR_BRAM_AW=10"`
(keep ADDR_WIDTH = ceil(log2 W) and BRAM_AW = ADDR_WIDTH + 2, same rule as `--width`).
