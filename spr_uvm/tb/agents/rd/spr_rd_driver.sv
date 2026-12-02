// spr_rd_driver.sv -- READ BFM. Owns rst_n and start_btn.
//
// Applies the initial reset itself (cfg.reset_cycles), then serves items.
// Each item is aligned to a clocking event before anything is driven, so a
// 1-cycle START really is one cycle wide at the DUT.

class spr_rd_driver extends uvm_driver #(spr_rd_item);
  `uvm_component_utils(spr_rd_driver)

  virtual spr_rd_if.DRV_MP vif;
  spr_env_cfg         cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("RD_DRV/NOCFG", "spr_env_cfg not found in config_db")
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.rd_vif;
    if (vif == null) `uvm_fatal("RD_DRV/NOVIF", "cfg.rd_vif is null")
  endfunction

  task run_phase(uvm_phase phase);
    vif.rst_n     = 1'b0;
    vif.start_btn = 1'b0;
    repeat (cfg.reset_cycles) @(vif.drv_cb);
    vif.drv_cb.rst_n <= 1'b1;
    `uvm_info("RD_DRV", $sformatf("initial reset released after %0d cycles", cfg.reset_cycles), UVM_MEDIUM)

    forever begin
      seq_item_port.get_next_item(req);
      @(vif.drv_cb);                       // align to the clock
      `uvm_info("RD_DRV", req.convert2string(), UVM_HIGH)
      case (req.op)
        SPR_RD_START: do_start(req);
        SPR_RD_RESET: do_reset(req);
        SPR_RD_IDLE : repeat (req.cycles) @(vif.drv_cb);
        default       : `uvm_error("RD_DRV", $sformatf("unknown op %s", req.op.name()))
      endcase
      seq_item_port.item_done();
    end
  endtask

  // Press start for tr.cycles clocks, release, optionally wait for the next
  // frame_done (counted from the press, so a frame that completes while the
  // button is still held is not missed).
  task do_start(spr_rd_item tr);
    int unsigned done0, n;
    done0 = vif.done_count;
    vif.drv_cb.start_btn <= 1'b1;
    repeat (tr.cycles) @(vif.drv_cb);
    vif.drv_cb.start_btn <= 1'b0;
    @(vif.drv_cb);
    if (tr.wait_done) begin
      n = 0;
      while (vif.done_count == done0 && n < cfg.frame_timeout) begin
        @(vif.drv_cb);
        n++;
      end
      if (vif.done_count == done0)
        `uvm_error("RD_DRV/TIMEOUT",
                   $sformatf("no frame_done within %0d cycles of start", cfg.frame_timeout))
    end
  endtask

  // Synchronous reset pulse. With hold_start=1, start_btn is held high across
  // the release and for 4 cycles after (models a GPIO left at 1).
  task do_reset(spr_rd_item tr);
    if (tr.hold_start) vif.drv_cb.start_btn <= 1'b1;
    vif.drv_cb.rst_n <= 1'b0;
    repeat (tr.cycles) @(vif.drv_cb);
    vif.drv_cb.rst_n <= 1'b1;
    if (tr.hold_start) begin
      repeat (4) @(vif.drv_cb);
      vif.drv_cb.start_btn <= 1'b0;
    end
    @(vif.drv_cb);
  endtask

endclass
