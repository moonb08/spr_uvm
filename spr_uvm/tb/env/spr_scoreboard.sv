// spr_scoreboard.sv -- SCOREBOARD (comparator only; prediction lives in
// spr_ref_model).
//
//   exp_fifo <- reference model : expected result, one per frame_done
//   act_fifo <- Read Monitor    : actual results (FRAME_DONE events)
//   rb_fifo  <- reference model : expected vs actual Port-A read data
//
// Each FIFO is a uvm_tlm_analysis_fifo: a mailbox behind an analysis export.
// The frame thread blocks on act_fifo.get(), then on exp_fifo.get(), so actual
// and expected are paired in order, exactly like two mailboxes on the slide.
//
// check_phase fails the test if fewer than cfg.min_frames_checked frames were
// compared, so an empty regression can't report PASS.

class spr_frame_txn extends uvm_object;
  `uvm_object_utils(spr_frame_txn)

  spr_model_t            exp;
  spr_fv_reason_e        reason;
  logic [ADDR_WIDTH-1:0] dut_p_min, dut_fwhm, dut_fwhm_center;
  logic                  dut_fwhm_valid;
  int unsigned           latency;
  bit                    reloaded;     // BRAM written since the previous frame start
  bit                    pass;

  function new(string name = "spr_frame_txn");
    super.new(name);
  endfunction
endclass


class spr_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(spr_scoreboard)

  uvm_tlm_analysis_fifo #(spr_exp_item) exp_fifo;
  uvm_tlm_analysis_fifo #(spr_rd_evt)   act_fifo;
  uvm_tlm_analysis_fifo #(spr_rb_item)  rb_fifo;
  uvm_analysis_port     #(spr_frame_txn) frame_ap;   // to coverage

  spr_env_cfg cfg;

  int unsigned n_checked, n_pass, n_fail, n_skipped, n_gold_checked;
  int unsigned n_rd_checked, n_rd_fail;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    exp_fifo = new("exp_fifo", this);
    act_fifo = new("act_fifo", this);
    rb_fifo  = new("rb_fifo",  this);
    frame_ap = new("frame_ap", this);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("SB/NOCFG", "spr_env_cfg not found in config_db")
  endfunction

  task run_phase(uvm_phase phase);
    spr_rd_evt   act;
    spr_exp_item exp;
    spr_rb_item  rb;
    fork
      // frame results: actual (read monitor) paired with expected (ref model)
      forever begin
        act_fifo.get(act);
        if (act.kind == SPR_EVT_FRAME_DONE) begin
          exp_fifo.get(exp);
          compare_frame(act, exp);
        end
      end
      // Port-A read-back
      forever begin
        rb_fifo.get(rb);
        if (cfg.check_readback) compare_readback(rb);
      end
    join
  endtask

  // -------------------------------------------------------------------
  function void compare_readback(spr_rb_item rb);
    n_rd_checked++;
    if ($isunknown(rb.act_data & rb.mask) || ((rb.act_data & rb.mask) != (rb.exp_data & rb.mask))) begin
      n_rd_fail++;
      `uvm_error("SB/RDATA", $sformatf("word %0d read 0x%08h, expected 0x%08h (mask 0x%08h) -- %s",
                                       rb.word, rb.act_data, rb.exp_data, rb.mask, rb.access))
    end
  endfunction

  function void compare_frame(spr_rd_evt ev, spr_exp_item e);
    spr_model_t   m;
    bit           ok;
    string        why;
    int unsigned  exp_lat;
    spr_frame_txn t;

    m = e.m;
    if (e.skip) begin
      n_skipped++;
      `uvm_warning("SB/SKIP", {"result not compared (memory unloaded or written mid-frame): ", ev.convert2string()})
      return;
    end

    ok  = 1;
    why = "";
    if ($isunknown({ev.p_min, ev.fwhm, ev.fwhm_center, ev.fwhm_valid})) begin
      ok = 0; why = {why, " X-on-results"};
    end
    if (ev.p_min       !== m.p_min)       begin ok = 0; why = {why, " p_min"};       end
    if (ev.fwhm        !== m.fwhm)        begin ok = 0; why = {why, " fwhm"};        end
    if (ev.fwhm_center !== m.fwhm_center) begin ok = 0; why = {why, " fwhm_center"}; end
    if (ev.fwhm_valid  !== m.fwhm_valid)  begin ok = 0; why = {why, " fwhm_valid"};  end
    exp_lat = (m.max_depth == 0) ? FRAME_LATENCY_NODIP : FRAME_LATENCY;
    if (cfg.check_latency && ev.latency != exp_lat) begin
      ok = 0; why = {why, $sformatf(" latency(%0d!=%0d)", ev.latency, exp_lat)};
    end

    n_checked++;
    if (ok) begin
      n_pass++;
      `uvm_info("SB/PASS", $sformatf("frame #%0d  %s", e.frame_no, ev.convert2string()), UVM_LOW)
    end
    else begin
      n_fail++;
      `uvm_error("SB/MISMATCH", $sformatf("frame #%0d mismatch on%s\n  DUT : %s\n  EXP : %s",
                                          e.frame_no, why, ev.convert2string(),
                                          spr_ref_calc::to_string(m)))
    end

    check_golden(ev, m);

    t = spr_frame_txn::type_id::create("frame_txn");
    t.exp             = m;
    t.reason          = spr_ref_calc::reason(m);
    t.dut_p_min       = ev.p_min;
    t.dut_fwhm        = ev.fwhm;
    t.dut_fwhm_center = ev.fwhm_center;
    t.dut_fwhm_valid  = ev.fwhm_valid;
    t.latency         = ev.latency;
    t.reloaded        = e.reloaded;
    t.pass            = ok;
    frame_ap.write(t);
  endfunction

  // External golden values (Python golden_model) apply to the first compared
  // frame only. Checked against the DUT AND the SV model, so a drift between
  // the two models is reported separately from an RTL bug.
  function void check_golden(spr_rd_evt ev, spr_model_t m);
    if (cfg.gold_pmin < 0 && cfg.gold_fwhm < 0 && cfg.gold_ctr < 0 && cfg.gold_valid < 0) return;
    n_gold_checked++;
    gold_one("p_min",       cfg.gold_pmin,  ev.p_min,       m.p_min);
    gold_one("fwhm",        cfg.gold_fwhm,  ev.fwhm,        m.fwhm);
    gold_one("fwhm_center", cfg.gold_ctr,   ev.fwhm_center, m.fwhm_center);
    gold_one("fwhm_valid",  cfg.gold_valid, ev.fwhm_valid,  m.fwhm_valid);
    cfg.gold_pmin = -1; cfg.gold_fwhm = -1; cfg.gold_ctr = -1; cfg.gold_valid = -1;
  endfunction

  function void gold_one(string f, int gold, logic [ADDR_WIDTH-1:0] dut, bit [ADDR_WIDTH-1:0] mdl);
    if (gold < 0) return;
    if (mdl != gold)
      `uvm_error("SB/GOLD_MODEL", $sformatf("%s: SV model=%0d but Python golden=%0d (models disagree)", f, mdl, gold))
    if (dut !== gold)
      `uvm_error("SB/GOLD_DUT", $sformatf("%s: DUT=%0d but Python golden=%0d", f, dut, gold))
    else
      `uvm_info("SB/GOLD", $sformatf("%s matches Python golden (%0d)", f, gold), UVM_LOW)
  endfunction

  // -------------------------------------------------------------------
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (!exp_fifo.is_empty())
      `uvm_error("SB/LEFTOVER", $sformatf("%0d expected result(s) never matched by a frame_done", exp_fifo.used()))
    if (n_checked < cfg.min_frames_checked)
      `uvm_error("SB/VACUOUS", $sformatf("only %0d frame(s) compared, minimum is %0d -- refusing to pass",
                                         n_checked, cfg.min_frames_checked))
    if (cfg.gold_pmin >= 0 || cfg.gold_fwhm >= 0 || cfg.gold_ctr >= 0 || cfg.gold_valid >= 0)
      `uvm_error("SB/GOLD_UNUSED", "golden values were supplied but no frame was compared against them")
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("SB/SUMMARY", $sformatf({"\n",
      "  frames compared  : %0d  (pass %0d, fail %0d)\n",
      "  frames skipped   : %0d\n",
      "  golden checks    : %0d\n",
      "  read-back checks : %0d  (fail %0d)"},
      n_checked, n_pass, n_fail, n_skipped, n_gold_checked, n_rd_checked, n_rd_fail), UVM_NONE)
  endfunction

endclass
