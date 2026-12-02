// spr_rd_monitor.sv -- READ MONITOR. Turns reset/start/busy/frame_done activity into
// spr_rd_evt objects. A frame is "started" when busy rises (i.e. when the
// DUT actually accepted a start), not when the button is pressed: presses
// while busy are ignored by the RTL and must not create a prediction.

class spr_rd_monitor extends uvm_monitor;
  `uvm_component_utils(spr_rd_monitor)

  virtual spr_rd_if.MON_MP vif;
  spr_env_cfg         cfg;

  uvm_analysis_port #(spr_rd_evt) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("RD_MON/NOCFG", "spr_env_cfg not found in config_db")
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.rd_vif;
    if (vif == null) `uvm_fatal("RD_MON/NOVIF", "cfg.rd_vif is null")
  endfunction

  function spr_rd_evt mk(spr_evt_e k, int unsigned cyc);
    spr_rd_evt e = spr_rd_evt::type_id::create("ctrl_evt");
    e.kind  = k;
    e.cycle = cyc;
    return e;
  endfunction

  function void pub(spr_rd_evt e);
    `uvm_info("RD_MON", e.convert2string(), UVM_HIGH)
    ap.write(e);
  endfunction

  task run_phase(uvm_phase phase);
    bit          p_rst, p_start, p_busy, in_frame;
    bit          rst, st, bz;
    int unsigned cyc, start_cyc, press_cyc;
    spr_rd_evt e;

    p_rst = 0; p_start = 0; p_busy = 0; in_frame = 0;
    cyc = 0; start_cyc = 0; press_cyc = 0;

    forever begin
      @(vif.mon_cb);
      cyc++;
      rst = (vif.mon_cb.rst_n     === 1'b1);
      st  = (vif.mon_cb.start_btn === 1'b1);
      bz  = (vif.mon_cb.busy      === 1'b1);

      // ---- reset edges ----
      if (p_rst && !rst) begin
        e = mk(SPR_EVT_RESET_ASSERT, cyc);
        e.busy        = in_frame;
        e.since_start = in_frame ? (cyc - start_cyc) : 0;
        pub(e);
        in_frame = 0;
      end
      if (!p_rst && rst) begin
        e = mk(SPR_EVT_RESET_RELEASE, cyc);
        e.start_held = st;
        pub(e);
      end

      // ---- start button edges ----
      if (!p_start && st) begin
        press_cyc = cyc;
        e = mk(SPR_EVT_START_PRESS, cyc);
        e.busy = bz;
        pub(e);
      end
      if (p_start && !st) begin
        e = mk(SPR_EVT_START_RELEASE, cyc);
        e.width = cyc - press_cyc;
        pub(e);
      end

      // ---- frame start / done (only meaningful out of reset) ----
      if (rst) begin
        if (!p_busy && bz) begin
          start_cyc = cyc;
          in_frame  = 1;
          e = mk(SPR_EVT_FRAME_START, cyc);
          e.busy = 1;
          pub(e);
        end
        if (vif.mon_cb.frame_done === 1'b1) begin
          e = mk(SPR_EVT_FRAME_DONE, cyc);
          e.p_min       = vif.mon_cb.p_min;
          e.fwhm        = vif.mon_cb.fwhm;
          e.fwhm_center = vif.mon_cb.fwhm_center;
          e.fwhm_valid  = vif.mon_cb.fwhm_valid;
          e.led         = vif.mon_cb.led;
          e.latency     = in_frame ? (cyc - start_cyc) : 0;
          pub(e);
          in_frame = 0;
        end
      end

      p_rst   = rst;
      p_start = st;
      p_busy  = bz;
    end
  endtask

endclass
