// spr_vseqs.sv -- virtual sequences (run on env.vsqr).

class spr_base_vseq extends uvm_sequence #(uvm_sequence_item);
  `uvm_object_utils(spr_base_vseq)
  `uvm_declare_p_sequencer(spr_vsequencer)

  int unsigned frames_run;

  function new(string name = "spr_base_vseq");
    super.new(name);
  endfunction

  // ------------------------------------------------------------ helpers
  function spr_frame rand_frame(string name = "frame");
    spr_frame f;
    f = spr_frame::type_id::create(name);
    if (!f.randomize()) `uvm_fatal("VSEQ", "spr_frame randomize failed")
    return f;
  endfunction

  // Directed rectangular dip on a flat reference.
  function spr_frame square(int lo, int hi, int dep, int base = PIX_MAX, string name = "square");
    spr_frame  f;
    spr_line_t c, r;
    for (int p = 0; p < IMAGE_WIDTH; p++) begin
      r[p] = spr_frame::clamp(base);
      c[p] = spr_frame::clamp((p >= lo && p <= hi) ? base - dep : base);
    end
    f = spr_frame::type_id::create(name);
    f.set_lines(c, r, $sformatf("%s[%0d:%0d]d=%0d", name, lo, hi, dep));
    return f;
  endfunction

  task load(spr_frame f, bit shuffle = 0, bit gaps = 0, bit junk = 0);
    spr_wr_load_seq s;
    s          = spr_wr_load_seq::type_id::create("load");
    s.frame    = f;
    s.shuffle  = shuffle;
    s.gaps     = gaps;
    s.junk_pad = junk;
    s.start(p_sequencer.wr_sqr, this);
  endtask

  task readback(int unsigned first = 0, int unsigned last = IMAGE_WIDTH - 1, bit gaps = 0);
    spr_wr_readback_seq s;
    s       = spr_wr_readback_seq::type_id::create("readback");
    s.first = first;
    s.last  = (last >= IMAGE_WIDTH) ? IMAGE_WIDTH - 1 : last;
    s.gaps  = gaps;
    s.start(p_sequencer.wr_sqr, this);
  endtask

  // press start for `hold` cycles; wait_done=1 blocks until the next frame_done
  task run_frame(int unsigned hold = 2, bit wait_done = 1);
    spr_rd_start_seq s;
    s           = spr_rd_start_seq::type_id::create("start");
    s.hold      = hold;
    s.wait_done = wait_done;
    s.start(p_sequencer.rd_sqr, this);
    if (wait_done) frames_run++;
  endtask

  task reset_dut(int unsigned cycles = 3, bit hold_start = 0);
    spr_rd_reset_seq s;
    s            = spr_rd_reset_seq::type_id::create("reset");
    s.cycles     = cycles;
    s.hold_start = hold_start;
    s.start(p_sequencer.rd_sqr, this);
  endtask

  task idle(int unsigned cycles);
    spr_rd_idle_seq s;
    s        = spr_rd_idle_seq::type_id::create("idle");
    s.cycles = cycles;
    s.start(p_sequencer.rd_sqr, this);
  endtask

  // Block until the DUT is idle (busy low), e.g. after a press whose
  // acceptance depends on exact timing.
  task wait_idle(int unsigned max_cycles = 3*FRAME_LATENCY);
    virtual spr_rd_if vif;
    int unsigned        n;
    vif = p_sequencer.cfg.rd_vif;
    n   = 0;
    repeat (4) @(posedge vif.clk);
    while (vif.busy !== 1'b0 && n < max_cycles) begin
      @(posedge vif.clk);
      n++;
    end
    if (vif.busy !== 1'b0) `uvm_error("VSEQ", "DUT still busy after wait_idle timeout")
    repeat (2) @(posedge vif.clk);
  endtask

  task load_and_run(spr_frame f, int unsigned hold = 2);
    `uvm_info("VSEQ", {"frame: ", f.convert2string()}, UVM_LOW)
    load(f);
    run_frame(hold, 1);
  endtask

  task body();
  endtask
endclass


// ---------------------------------------------------------------------
// Smoke: one interior gaussian, one interior square.
// ---------------------------------------------------------------------
class spr_smoke_vseq extends spr_base_vseq;
  `uvm_object_utils(spr_smoke_vseq)

  function new(string name = "spr_smoke_vseq");
    super.new(name);
  endfunction

  task body();
    spr_frame f;
    f = spr_frame::type_id::create("smoke_gauss");
    if (!f.randomize() with { kind == PROF_GAUSS; center == IMAGE_WIDTH/2; width == 20;
                              depth == 1500; baseline == 3500; envelope == 200; noise == 0; })
      `uvm_fatal("VSEQ", "randomize failed")
    load_and_run(f);

    f = spr_frame::type_id::create("smoke_square");
    if (!f.randomize() with { kind == PROF_SQUARE; center == IMAGE_WIDTH/3; width == 101;
                              depth == 800; baseline == 3000; envelope == 0; })
      `uvm_fatal("VSEQ", "randomize failed")
    load_and_run(f);
  endtask
endclass


// ---------------------------------------------------------------------
// Constrained-random frames. ~10% of frames re-run the previous BRAM
// contents without reloading; loads randomly shuffle order, insert gaps and
// scribble the unused pad bits; occasional partial read-backs.
// ---------------------------------------------------------------------
class spr_rand_vseq extends spr_base_vseq;
  `uvm_object_utils(spr_rand_vseq)

  int unsigned num_frames = 50;

  function new(string name = "spr_rand_vseq");
    super.new(name);
  endfunction

  task body();
    spr_frame    f;
    bit          reload;
    int unsigned first;
    for (int i = 0; i < num_frames; i++) begin
      reload = (i == 0) || ($urandom_range(0, 9) != 0);
      if (reload) begin
        f = rand_frame($sformatf("rand_%0d", i));
        `uvm_info("VSEQ", $sformatf("[%0d/%0d] %s", i + 1, num_frames, f.convert2string()), UVM_LOW)
        load(f, $urandom_range(0, 1), ($urandom_range(0, 3) == 0), $urandom_range(0, 1));
      end
      else begin
        `uvm_info("VSEQ", $sformatf("[%0d/%0d] re-run previous memory", i + 1, num_frames), UVM_LOW)
      end
      if ($urandom_range(0, 9) == 0) begin
        first = $urandom_range(0, IMAGE_WIDTH - 1);
        readback(first, first + 15, 1);
      end
      run_frame($urandom_range(1, 20), 1);
      if ($urandom_range(0, 4) == 0) idle($urandom_range(1, 50));
    end
  endtask
endclass


// ---------------------------------------------------------------------
// Corners: every profile kind x every depth class, plus directed edges.
// ---------------------------------------------------------------------
class spr_corner_vseq extends spr_base_vseq;
  `uvm_object_utils(spr_corner_vseq)

  localparam int W = IMAGE_WIDTH;

  function new(string name = "spr_corner_vseq");
    super.new(name);
  endfunction

  task body();
    spr_frame     f;
    spr_line_t    c, r;
    int unsigned  depths[4];
    spr_profile_e kinds[6];
    spr_profile_e extra[5];

    depths = '{40, 1000, 3000, PIX_MAX};
    kinds  = '{PROF_SQUARE, PROF_GAUSS, PROF_LEFT_CLIP, PROF_RIGHT_CLIP,
               PROF_FULL_WIDTH, PROF_SINGLE_PIXEL};
    extra  = '{PROF_FLAT, PROF_BRIGHT, PROF_DOUBLE_DIP, PROF_MAX_DEPTH, PROF_RANDOM};

    // ---- kind x depth sweep ----
    foreach (kinds[k]) begin
      foreach (depths[d]) begin
        f = spr_frame::type_id::create($sformatf("corner_%s_%0d", kinds[k].name(), depths[d]));
        if (!f.randomize() with { kind == kinds[k]; depth == depths[d]; baseline == PIX_MAX;
                                  (depth == PIX_MAX) -> (envelope == 0 && noise == 0); })
          `uvm_fatal("VSEQ", $sformatf("randomize failed for %s/%0d", kinds[k].name(), depths[d]))
        load_and_run(f);
      end
    end

    // ---- remaining kinds ----
    foreach (extra[k]) begin
      f = spr_frame::type_id::create($sformatf("corner_%s", extra[k].name()));
      if (!f.randomize() with { kind == extra[k]; }) `uvm_fatal("VSEQ", "randomize failed")
      load_and_run(f);
    end

    // ---- directed edges ----
    load_and_run(square(1,     W-2,  2000, PIX_MAX, "edge_to_edge_interior")); // valid, fwhm = W-2
    load_and_run(square(0,     10,   2000, PIX_MAX, "touch_left"));            // left clip
    load_and_run(square(W-11,  W-1,  2000, PIX_MAX, "touch_right"));           // right clip
    load_and_run(square(0,     0,    1500, PIX_MAX, "single_px0"));            // p_min=0, fwhm=1
    load_and_run(square(1,     1,    1500, PIX_MAX, "single_px1"));            // valid, fwhm=1
    load_and_run(square(W-1,   W-1,  1500, PIX_MAX, "single_last"));           // right clip
    load_and_run(square(W-2,   W-2,  1500, PIX_MAX, "single_last_m1"));        // valid
    load_and_run(square(0,     W-1,  PIX_MAX, PIX_MAX, "full_scale_full_width")); // largest numerator
    load_and_run(square(0,     W-1,  1,    PIX_MAX, "full_width_depth1"));
    load_and_run(square(W/2,   W/2+1, 1,   PIX_MAX, "depth1_half1"));          // max=1 -> half=1

    // two equal dips: fwhm spans both (first-to-last crossing, by design)
    for (int p = 0; p < W; p++) begin
      r[p] = PIX_MAX;
      c[p] = ((p >= W/4 && p < W/4 + 20) || (p >= 3*W/4 && p < 3*W/4 + 20)) ? PIX_MAX - 900 : PIX_MAX;
    end
    f = spr_frame::type_id::create("two_equal_dips");
    f.set_lines(c, r, "two_equal_dips");
    load_and_run(f);

    // odd/even max depths around the (max+1)>>1 rounding
    for (int dep = 1; dep <= 6; dep++) begin
      f = spr_frame::type_id::create($sformatf("tiny_gauss_%0d", dep));
      if (!f.randomize() with { kind == PROF_GAUSS; depth == dep; noise == 0; width inside {[3:12]}; })
        `uvm_fatal("VSEQ", "randomize failed")
      load_and_run(f);
    end

    // linear ramp up to the right edge (deep right clip)
    for (int p = 0; p < W; p++) begin
      r[p] = PIX_MAX;
      c[p] = (p >= W/2) ? spr_frame::clamp(PIX_MAX - (p - W/2) * (PIX_MAX / (W/2))) : PIX_MAX;
    end
    f = spr_frame::type_id::create("ramp_right");
    f.set_lines(c, r, "ramp_right");
    load_and_run(f);
  endtask
endclass


// ---------------------------------------------------------------------
// File-driven frame (frame_to_hex.py output). Golden values come from the
// test via plusargs.
// ---------------------------------------------------------------------
class spr_file_vseq extends spr_base_vseq;
  `uvm_object_utils(spr_file_vseq)

  string cur_file = "cur.hex";
  string ref_file = "ref.hex";

  function new(string name = "spr_file_vseq");
    super.new(name);
  endfunction

  task body();
    spr_frame  f;
    spr_line_t c, r;
    int        nc, nr;
    nc = spr_frame::read_hex(cur_file, c);
    nr = spr_frame::read_hex(ref_file, r);
    if (nc < 0) `uvm_fatal("FILE_VSEQ", {"cannot open ", cur_file})
    if (nr < 0) `uvm_fatal("FILE_VSEQ", {"cannot open ", ref_file})
    if (nc != IMAGE_WIDTH || nr != IMAGE_WIDTH)
      `uvm_error("FILE_VSEQ", $sformatf("%s has %0d values, %s has %0d; expected %0d each (check --width)",
                                        cur_file, nc, ref_file, nr, IMAGE_WIDTH))
    f = spr_frame::type_id::create("file_frame");
    f.set_lines(c, r, {cur_file, " + ", ref_file});
    load_and_run(f);
  endtask
endclass


// ---------------------------------------------------------------------
// Reset: abort a frame at several points (streaming / divider / fwhm scan),
// then re-run the SAME memory (BRAM has no reset and must keep its data).
// Also: reset while idle, and start held high through reset release.
// ---------------------------------------------------------------------
class spr_reset_vseq extends spr_base_vseq;
  `uvm_object_utils(spr_reset_vseq)

  function new(string name = "spr_reset_vseq");
    super.new(name);
  endfunction

  task body();
    spr_frame    f;
    int unsigned points[6];
    points = '{3, IMAGE_WIDTH/8, IMAGE_WIDTH/2, IMAGE_WIDTH + 2, IMAGE_WIDTH + 40, 2*IMAGE_WIDTH - 30};

    // needs a dip so the frame runs the full 2W+7 cycles (fwhm SCAN pass)
    f = spr_frame::type_id::create("reset_frame");
    if (!f.randomize() with { kind == PROF_GAUSS; }) `uvm_fatal("VSEQ", "randomize failed")
    load(f);

    foreach (points[i]) begin
      `uvm_info("VSEQ", $sformatf("reset %0d cycles into the frame", points[i]), UVM_LOW)
      run_frame(2, 0);                         // start, don't wait
      idle(points[i]);
      reset_dut($urandom_range(1, 6));
      run_frame(2, 1);                         // same memory, must match prediction
    end

    // reset while idle
    reset_dut(4);
    run_frame(1, 1);

    // start_btn held high through reset release -> the DUT starts a frame
    // on its own after reset (GPIO left at 1). Scoreboard predicts it.
    reset_dut(3, 1);
    idle(FRAME_LATENCY + 40);

    // new memory after resets
    f = rand_frame("post_reset_frame");
    load_and_run(f);
  endtask
endclass


// ---------------------------------------------------------------------
// Start-button protocol: press while busy (ignored), press that outlasts the
// frame (no retrigger), back-to-back frames, and a press swept across the
// cycle where the FSM returns to IDLE.
// ---------------------------------------------------------------------
class spr_start_busy_vseq extends spr_base_vseq;
  `uvm_object_utils(spr_start_busy_vseq)

  function new(string name = "spr_start_busy_vseq");
    super.new(name);
  endfunction

  task body();
    spr_frame f;
    // needs a dip: the end-of-frame sweep below assumes FRAME_LATENCY
    f = spr_frame::type_id::create("busy_frame");
    if (!f.randomize() with { kind == PROF_GAUSS; }) `uvm_fatal("VSEQ", "randomize failed")
    load(f);

    // press while busy: ignored, waits for the running frame
    run_frame(2, 0);
    idle(100);
    run_frame(3, 1);

    // one press longer than the whole frame -> exactly one frame
    run_frame(FRAME_LATENCY + 200, 0);
    idle(20);

    // back-to-back
    run_frame(1, 1);
    run_frame(1, 1);

    // second press swept across the end of the first frame
    for (int off = -6; off <= 6; off++) begin
      `uvm_info("VSEQ", $sformatf("second press offset %0d around frame end", off), UVM_LOW)
      run_frame(2, 0);
      idle(FRAME_LATENCY - 4 + off);
      run_frame(1, 1);
      wait_idle();                             // second press may have started a new frame
    end
  endtask
endclass


// ---------------------------------------------------------------------
// Port A: full read-back, byte-lane writes, unaligned and out-of-range
// accesses (must not alias into the image), then a frame on the result.
// ---------------------------------------------------------------------
class spr_bram_vseq extends spr_base_vseq;
  `uvm_object_utils(spr_bram_vseq)

  function new(string name = "spr_bram_vseq");
    super.new(name);
  endfunction

  task body();
    spr_frame           f;
    spr_wr_random_seq rs;

    f = rand_frame("bram_frame");
    load(f);
    readback(0, IMAGE_WIDTH - 1, 0);          // back-to-back reads
    readback(0, IMAGE_WIDTH - 1, 1);          // reads with gaps

    rs = spr_wr_random_seq::type_id::create("partial");
    if (!rs.randomize() with { n == 300; allow_oob == 0; allow_unaligned == 0; })
      `uvm_fatal("VSEQ", "randomize failed")
    rs.start(p_sequencer.wr_sqr, this);

    rs = spr_wr_random_seq::type_id::create("oob_unaligned");
    if (!rs.randomize() with { n == 300; allow_oob == 1; allow_unaligned == 1; })
      `uvm_fatal("VSEQ", "randomize failed")
    rs.start(p_sequencer.wr_sqr, this);

    readback(0, IMAGE_WIDTH - 1, 0);          // any aliasing shows up here
    run_frame(2, 1);                          // prediction uses the patched shadow

    f = rand_frame("bram_frame2");
    load(f, 1, 1, 1);                         // shuffled, gapped, junk pad bits
    run_frame(2, 1);
  endtask
endclass
