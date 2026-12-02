// spr_wr_agent.sv -- WRITE agent: Write BFM + sequencer + Write Monitor

class spr_wr_agent extends uvm_agent;
  `uvm_component_utils(spr_wr_agent)

  spr_env_cfg        cfg;
  spr_wr_driver    drv;
  spr_wr_sequencer sqr;
  spr_wr_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("WR_AGT/NOCFG", "spr_env_cfg not found in config_db")
    mon = spr_wr_monitor::type_id::create("mon", this);
    if (cfg.wr_is_active == UVM_ACTIVE) begin
      drv = spr_wr_driver::type_id::create("drv", this);
      sqr = spr_wr_sequencer::type_id::create("sqr", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (cfg.wr_is_active == UVM_ACTIVE)
      drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction

endclass
