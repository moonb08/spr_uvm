// spr_tb_pkg.sv -- everything class-based. Compile with +incdir+<tb dir>.

package spr_tb_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import spr_params_pkg::*;

  `include "spr_types.svh"

  `include "env/spr_env_cfg.sv"
  `include "env/spr_ref_calc.sv"
  `include "env/spr_frame.sv"

  `include "agents/wr/spr_wr_item.sv"
  `include "agents/wr/spr_wr_driver.sv"
  `include "agents/wr/spr_wr_monitor.sv"
  `include "agents/wr/spr_wr_agent.sv"

  `include "agents/rd/spr_rd_item.sv"
  `include "agents/rd/spr_rd_driver.sv"
  `include "agents/rd/spr_rd_monitor.sv"
  `include "agents/rd/spr_rd_agent.sv"

  `include "env/spr_ref_model.sv"
  `include "env/spr_scoreboard.sv"
  `include "env/spr_coverage.sv"
  `include "env/spr_env.sv"

  `include "seqs/spr_seqs.sv"
  `include "seqs/spr_vseqs.sv"

  `include "tests/spr_tests.sv"

endpackage
