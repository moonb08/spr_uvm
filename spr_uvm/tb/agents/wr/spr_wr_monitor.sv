// spr_wr_monitor.sv -- WRITE MONITOR. Reconstructs Port-A accesses for the
// reference model (and coverage). The BRAM output is
// registered (read-first), so the read data for an access sampled at edge N
// is picked up at edge N+1 and attached to that access before publishing.

class spr_wr_monitor extends uvm_monitor;
  `uvm_component_utils(spr_wr_monitor)

  virtual spr_wr_if.MON_MP vif;
  spr_env_cfg         cfg;

  uvm_analysis_port #(spr_wr_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("WR_MON/NOCFG", "spr_env_cfg not found in config_db")
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.wr_vif;
    if (vif == null) `uvm_fatal("WR_MON/NOVIF", "cfg.wr_vif is null")
  endfunction

  task run_phase(uvm_phase phase);
    spr_wr_item pend;
    int unsigned  gap;
    gap = 0;
    forever begin
      @(vif.mon_cb);

      // 1) finish the access seen last edge: its read data is now on rddata
      if (pend != null) begin
        pend.rdata = vif.mon_cb.rddata;
        `uvm_info("WR_MON", pend.convert2string(), UVM_HIGH)
        ap.write(pend);
        pend = null;
      end

      // 2) capture a new access
      if (vif.mon_cb.en === 1'b1) begin
        pend        = spr_wr_item::type_id::create("bram_mon_tr");
        pend.addr   = vif.mon_cb.addr;
        pend.we     = vif.mon_cb.we;
        pend.wdata  = vif.mon_cb.wrdata;
        pend.gap    = gap;
        gap         = 0;
      end
      else if (gap < 32'hFFFF) begin
        gap++;
      end
    end
  endtask

endclass
