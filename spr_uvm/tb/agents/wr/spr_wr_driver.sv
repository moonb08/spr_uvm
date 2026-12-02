// spr_wr_driver.sv -- WRITE BFM. Drives Port A like the AXI BRAM Controller does:
// one access per bram_clk, en/we/addr/wrdata valid for exactly one cycle.
//
// Every loop iteration starts right after a clocking event, so each drive
// lands at edge+skew and back-to-back items go out on consecutive cycles.

class spr_wr_driver extends uvm_driver #(spr_wr_item);
  `uvm_component_utils(spr_wr_driver)

  virtual spr_wr_if.DRV_MP vif;
  spr_env_cfg         cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("WR_DRV/NOCFG", "spr_env_cfg not found in config_db")
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.wr_vif;
    if (vif == null) `uvm_fatal("WR_DRV/NOVIF", "cfg.wr_vif is null")
  endfunction

  task run_phase(uvm_phase phase);
    // quiet bus from time 0
    vif.en     = 1'b0;
    vif.we     = 4'h0;
    vif.addr   = '0;
    vif.wrdata = '0;
    @(vif.drv_cb);

    forever begin
      seq_item_port.try_next_item(req);
      if (req == null) begin
        drive_idle();
        @(vif.drv_cb);
        continue;
      end

      repeat (req.idle_cycles) begin
        drive_idle();
        @(vif.drv_cb);
      end

      vif.drv_cb.en     <= 1'b1;
      vif.drv_cb.we     <= req.we;
      vif.drv_cb.addr   <= req.addr;
      vif.drv_cb.wrdata <= req.wdata;
      @(vif.drv_cb);
      `uvm_info("WR_DRV", req.convert2string(), UVM_DEBUG)
      seq_item_port.item_done();
    end
  endtask

  // en/we low; addr/wrdata keep their last value (as a real controller would)
  task drive_idle();
    vif.drv_cb.en <= 1'b0;
    vif.drv_cb.we <= 4'h0;
  endtask

endclass
