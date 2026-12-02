// spr_tests.sv
//
//   spr_smoke_test        2 directed frames
//   spr_rand_test         constrained-random frames   (+SPR_NUM_FRAMES=<n>, default 50)
//   spr_corner_test       kind x depth sweep + directed edge cases
//   spr_file_test         frame from hex files         (+CUR=<f> +REF=<f> [+EXP_PMIN= +EXP_FWHM= +EXP_CTR= +EXP_VALID=])
//   spr_reset_test        reset mid-frame / idle / with start held
//   spr_start_busy_test   start-button protocol corners
//   spr_bram_test         Port-A byte lanes, read-back, unaligned, out-of-range
//
// Common plusargs: +SPR_NO_COV  +SPR_NO_LATENCY_CHECK  +UVM_VERBOSITY=UVM_MEDIUM

class spr_base_test extends uvm_test;
  `uvm_component_utils(spr_base_test)

  spr_env     env;
  spr_env_cfg cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_root r;
    super.build_phase(phase);
    cfg = spr_env_cfg::type_id::create("cfg");
    if (!uvm_config_db #(virtual spr_wr_if)::get(this, "", "wr_vif", cfg.wr_vif))
      `uvm_fatal("TEST/NOVIF", "wr_vif not set by tb_top")
    if (!uvm_config_db #(virtual spr_rd_if)::get(this, "", "rd_vif", cfg.rd_vif))
      `uvm_fatal("TEST/NOVIF", "rd_vif not set by tb_top")

    if ($test$plusargs("SPR_NO_COV"))           cfg.has_coverage  = 0;
    if ($test$plusargs("SPR_NO_LATENCY_CHECK")) cfg.check_latency = 0;
    configure(cfg);
    `uvm_info("TEST", {"config: ", cfg.convert2string()}, UVM_LOW)

    uvm_config_db #(spr_env_cfg)::set(this, "env*", "cfg", cfg);
    env = spr_env::type_id::create("env", this);

    r = uvm_root::get();
    r.set_timeout(200ms, 1);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    uvm_root r;
    super.end_of_elaboration_phase(phase);
    r = uvm_root::get();
    r.print_topology();
  endfunction

  // hooks for derived tests
  virtual function void configure(spr_env_cfg c);
    c.min_frames_checked = 2;
  endfunction

  virtual function spr_base_vseq make_vseq();
    return spr_smoke_vseq::type_id::create("vseq");
  endfunction

  task run_phase(uvm_phase phase);
    spr_base_vseq vs;
    int unsigned  n;
    phase.raise_objection(this, "test running");
    vs = make_vseq();
    vs.start(env.vsqr);

    // let any in-flight frame finish and the monitors flush
    n = 0;
    while (cfg.rd_vif.busy !== 1'b0 && n < 3*FRAME_LATENCY) begin
      @(posedge cfg.rd_vif.clk);
      n++;
    end
    repeat (50) @(posedge cfg.rd_vif.clk);
    phase.drop_objection(this, "test done");
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server svr;
    int unsigned      errs;
    super.report_phase(phase);
    svr  = uvm_report_server::get_server();
    errs = svr.get_severity_count(UVM_FATAL) + svr.get_severity_count(UVM_ERROR);
    if (errs == 0)
      `uvm_info("TEST", {"\n\n   ********************************\n",
                         "   *  ", get_type_name(), "  PASSED\n",
                         "   ********************************\n"}, UVM_NONE)
    else
      `uvm_info("TEST", $sformatf({"\n\n   ********************************\n",
                                   "   *  %s  FAILED (%0d errors)\n",
                                   "   ********************************\n"}, get_type_name(), errs), UVM_NONE)
  endfunction
endclass


class spr_smoke_test extends spr_base_test;
  `uvm_component_utils(spr_smoke_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction
endclass


class spr_rand_test extends spr_base_test;
  `uvm_component_utils(spr_rand_test)
  int unsigned num_frames = 50;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual function void configure(spr_env_cfg c);
    void'($value$plusargs("SPR_NUM_FRAMES=%d", num_frames));
    c.min_frames_checked = num_frames;
  endfunction

  virtual function spr_base_vseq make_vseq();
    spr_rand_vseq v = spr_rand_vseq::type_id::create("vseq");
    v.num_frames = num_frames;
    return v;
  endfunction
endclass


class spr_corner_test extends spr_base_test;
  `uvm_component_utils(spr_corner_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual function void configure(spr_env_cfg c);
    c.min_frames_checked = 40;
  endfunction

  virtual function spr_base_vseq make_vseq();
    return spr_corner_vseq::type_id::create("vseq");
  endfunction
endclass


class spr_file_test extends spr_base_test;
  `uvm_component_utils(spr_file_test)
  string cur_file = "cur.hex";
  string ref_file = "ref.hex";

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual function void configure(spr_env_cfg c);
    void'($value$plusargs("CUR=%s", cur_file));
    void'($value$plusargs("REF=%s", ref_file));
    void'($value$plusargs("EXP_PMIN=%d",  c.gold_pmin));
    void'($value$plusargs("EXP_FWHM=%d",  c.gold_fwhm));
    void'($value$plusargs("EXP_CTR=%d",   c.gold_ctr));
    void'($value$plusargs("EXP_VALID=%d", c.gold_valid));
    c.min_frames_checked = 1;
    if (c.gold_pmin < 0 && c.gold_fwhm < 0 && c.gold_ctr < 0 && c.gold_valid < 0)
      `uvm_warning("TEST", "no +EXP_* golden values given: checking DUT against the SV model only")
  endfunction

  virtual function spr_base_vseq make_vseq();
    spr_file_vseq v = spr_file_vseq::type_id::create("vseq");
    v.cur_file = cur_file;
    v.ref_file = ref_file;
    return v;
  endfunction
endclass


class spr_reset_test extends spr_base_test;
  `uvm_component_utils(spr_reset_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual function void configure(spr_env_cfg c);
    c.min_frames_checked = 8;
  endfunction

  virtual function spr_base_vseq make_vseq();
    return spr_reset_vseq::type_id::create("vseq");
  endfunction
endclass


class spr_start_busy_test extends spr_base_test;
  `uvm_component_utils(spr_start_busy_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual function void configure(spr_env_cfg c);
    c.min_frames_checked = 15;
  endfunction

  virtual function spr_base_vseq make_vseq();
    return spr_start_busy_vseq::type_id::create("vseq");
  endfunction
endclass


class spr_bram_test extends spr_base_test;
  `uvm_component_utils(spr_bram_test)
  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  virtual function void configure(spr_env_cfg c);
    c.min_frames_checked = 2;
  endfunction

  virtual function spr_base_vseq make_vseq();
    return spr_bram_vseq::type_id::create("vseq");
  endfunction
endclass
