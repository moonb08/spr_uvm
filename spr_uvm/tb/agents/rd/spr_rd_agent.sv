// spr_rd_agent.sv -- READ agent: Read BFM + sequencer + Read Monitor

class spr_rd_agent extends uvm_agent;
  `uvm_component_utils(spr_rd_agent)

  spr_env_cfg        cfg;
  spr_rd_driver    drv;
  spr_rd_sequencer sqr;
  spr_rd_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("RD_AGT/NOCFG", "spr_env_cfg not found in config_db")
    mon = spr_rd_monitor::type_id::create("mon", this);
    if (cfg.rd_is_active == UVM_ACTIVE) begin
      drv = spr_rd_driver::type_id::create("drv", this);
      sqr = spr_rd_sequencer::type_id::create("sqr", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (cfg.rd_is_active == UVM_ACTIVE)
      drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction

endclass
