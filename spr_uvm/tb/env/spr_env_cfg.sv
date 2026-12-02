// spr_env_cfg.sv -- one configuration object for the whole environment.

class spr_env_cfg extends uvm_object;
  `uvm_object_utils(spr_env_cfg)

  // virtual interfaces (from tb_top via uvm_config_db)
  virtual spr_wr_if wr_vif;
  virtual spr_rd_if rd_vif;

  // structure
  uvm_active_passive_enum wr_is_active = UVM_ACTIVE;
  uvm_active_passive_enum rd_is_active = UVM_ACTIVE;
  bit has_scoreboard = 1;
  bit has_coverage   = 1;

  // timing
  int unsigned reset_cycles  = 10;                      // initial reset length (clk cycles)
  int unsigned frame_timeout = 4*IMAGE_WIDTH + 1000;    // driver wait for frame_done

  // scoreboard knobs
  bit          check_latency      = 1;   // busy duration = FRAME_LATENCY (or _NODIP)
  bit          check_readback     = 1;   // port-A read data vs shadow memory
  bit          allow_wr_busy      = 0;   // BRAM write while busy -> error unless set
  int unsigned min_frames_checked = 1;   // anti-vacuous-pass guard (0 disables)

  // optional external golden values (Python golden_model) for the FIRST frame.
  // -1 = not supplied. Checked against BOTH the DUT and the SV reference model.
  int gold_pmin  = -1;
  int gold_fwhm  = -1;
  int gold_ctr   = -1;
  int gold_valid = -1;

  function new(string name = "spr_env_cfg");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf({"wr=%s rd=%s sb=%0d cov=%0d reset_cycles=%0d timeout=%0d ",
                      "chk_lat=%0d chk_rb=%0d min_frames=%0d gold(pmin=%0d fwhm=%0d ctr=%0d valid=%0d)"},
                     wr_is_active.name(), rd_is_active.name(), has_scoreboard, has_coverage,
                     reset_cycles, frame_timeout, check_latency, check_readback,
                     min_frames_checked, gold_pmin, gold_fwhm, gold_ctr, gold_valid);
  endfunction

endclass
