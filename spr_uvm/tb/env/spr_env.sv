// spr_env.sv -- virtual sequencer + environment, laid out like the Maven TB
// slide:
//
//                      vsqr (generator: virtual sequences)
//                     /                                    \
//          wr_agt: Write BFM, Write Monitor        rd_agt: Read BFM, Read Monitor
//                     |                                 |            |
//                     v                                 v            |
//                ref_mdl.wr_fifo                 ref_mdl.rd_fifo     |
//                          \                         /               |
//                           ref_mdl (Reference Model)                |
//                             |exp_ap        |rb_ap                  v
//                       sb.exp_fifo      sb.rb_fifo          sb.act_fifo
//                              \_________ sb (ScoreBoard) ____/
//
// Every arrow into a component is a uvm_tlm_analysis_fifo (a mailbox behind
// an analysis export). Coverage subscribes to both monitors and to sb.frame_ap.

class spr_vsequencer extends uvm_sequencer #(uvm_sequence_item);
  `uvm_component_utils(spr_vsequencer)

  spr_wr_sequencer wr_sqr;
  spr_rd_sequencer rd_sqr;
  spr_env_cfg      cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass


class spr_env extends uvm_env;
  `uvm_component_utils(spr_env)

  spr_env_cfg     cfg;
  spr_wr_agent    wr_agt;
  spr_rd_agent    rd_agt;
  spr_ref_model   ref_mdl;
  spr_scoreboard  sb;
  spr_coverage    cov;
  spr_vsequencer  vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("ENV/NOCFG", "spr_env_cfg not found in config_db")
    wr_agt = spr_wr_agent::type_id::create("wr_agt", this);
    rd_agt = spr_rd_agent::type_id::create("rd_agt", this);
    vsqr   = spr_vsequencer::type_id::create("vsqr", this);
    if (cfg.has_scoreboard) begin
      ref_mdl = spr_ref_model::type_id::create("ref_mdl", this);
      sb      = spr_scoreboard::type_id::create("sb", this);
    end
    if (cfg.has_coverage) cov = spr_coverage::type_id::create("cov", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vsqr.cfg = cfg;
    if (cfg.wr_is_active == UVM_ACTIVE) vsqr.wr_sqr = wr_agt.sqr;
    if (cfg.rd_is_active == UVM_ACTIVE) vsqr.rd_sqr = rd_agt.sqr;

    if (cfg.has_scoreboard) begin
      // monitors -> reference model
      wr_agt.mon.ap.connect(ref_mdl.wr_fifo.analysis_export);
      rd_agt.mon.ap.connect(ref_mdl.rd_fifo.analysis_export);
      // read monitor -> scoreboard (actual)
      rd_agt.mon.ap.connect(sb.act_fifo.analysis_export);
      // reference model -> scoreboard (expected)
      ref_mdl.exp_ap.connect(sb.exp_fifo.analysis_export);
      ref_mdl.rb_ap.connect(sb.rb_fifo.analysis_export);
    end
    if (cfg.has_coverage) begin
      wr_agt.mon.ap.connect(cov.wr_imp);
      rd_agt.mon.ap.connect(cov.rd_imp);
      if (cfg.has_scoreboard) sb.frame_ap.connect(cov.frame_imp);
    end
  endfunction

endclass
