// spr_coverage.sv -- functional coverage with named bins.
//   cg_frame : what the checked frames exercised (from the reference model)
//   cg_wr  : Port-A access patterns
//   cg_rd  : start/reset timing scenarios

class spr_coverage extends uvm_component;
  `uvm_component_utils(spr_coverage)

  uvm_analysis_imp_wr  #(spr_wr_item, spr_coverage) wr_imp;
  uvm_analysis_imp_rd  #(spr_rd_evt,  spr_coverage) rd_imp;
  uvm_analysis_imp_frame #(spr_frame_txn, spr_coverage) frame_imp;

  localparam int W = IMAGE_WIDTH;

  // sampled values
  spr_model_t     m;
  spr_fv_reason_e reason;
  bit             reloaded;
  bit             center_odd;

  bit             b_write;
  bit [3:0]       b_we;
  int unsigned    b_word;
  int unsigned    b_gap;
  bit             b_unaligned;

  spr_rd_evt    e;

  // -------------------------------------------------------------------
  covergroup cg_frame;
    option.per_instance = 1;
    option.name         = "cg_frame";

    cp_pmin : coverpoint m.p_min {
      bins zero       = {0};
      bins left_zone  = {[1 : W/16]};
      bins low        = {[W/16+1 : W/3]};
      bins mid        = {[W/3+1 : 2*W/3]};
      bins high       = {[2*W/3+1 : W-1-W/16]};
      bins right_zone = {[W-W/16 : W-1]};
    }
    cp_fwhm : coverpoint m.fwhm {
      bins none   = {0};
      bins single = {1};
      bins narrow = {[2:15]};
      bins moderate = {[16 : W/8]};
      bins wide   = {[W/8+1 : W-1]};
      bins full   = {W};
    }
    cp_valid  : coverpoint m.fwhm_valid { bins invalid = {0}; bins valid = {1}; }
    cp_reason : coverpoint reason;
    cp_depth  : coverpoint m.max_depth {
      bins zero       = {0};
      bins shallow    = {[1:63]};
      bins mid_depth  = {[64:2047]};
      bins deep       = {[2048:PIX_MAX-1]};
      bins full_scale = {PIX_MAX};
    }
    cp_half_round : coverpoint m.max_depth[0] iff (m.max_depth != 0) {
      bins even_max = {0};
      bins odd_max  = {1};          // (max+1)>>1 rounds up
    }
    cp_segments : coverpoint m.segments {
      bins none = {0};
      bins one  = {1};
      bins two  = {2};
      bins many = {[3:$]};
    }
    cp_center_round : coverpoint center_odd iff (m.found_left) {
      bins exact     = {0};
      bins truncated = {1};
    }
    cp_den_zero : coverpoint (m.den == 0) { bins den_zero = {1}; bins den_nonzero = {0}; }
    cp_num_big  : coverpoint (m.num >= 64'h8000_0000) {
      bins num_lt_2p31 = {0};
      bins num_ge_2p31 = {1};       // upper accumulator bits exercised
    }
    cp_reload : coverpoint reloaded { bins reused_memory = {0}; bins reloaded = {1}; }

    // every validity outcome at every depth class
    x_reason_depth : cross cp_reason, cp_depth {
      ignore_bins nodip_needs_zero  = binsof(cp_reason) intersect {FV_NO_DIP} && !binsof(cp_depth.zero);
      ignore_bins dip_needs_nonzero = !binsof(cp_reason) intersect {FV_NO_DIP} && binsof(cp_depth.zero);
    }
  endgroup

  // -------------------------------------------------------------------
  covergroup cg_wr;
    option.per_instance = 1;
    option.name         = "cg_wr";

    cp_dir : coverpoint b_write { bins read = {0}; bins write = {1}; }
    cp_we  : coverpoint b_we iff (b_write) {
      bins full_word   = {4'hF};
      bins lane0       = {4'h1};
      bins lane1       = {4'h2};
      bins lane2       = {4'h4};
      bins lane3       = {4'h8};
      bins low_half    = {4'h3};
      bins high_half   = {4'hC};
      bins other_mixes = {4'h5, 4'h6, 4'h7, 4'h9, 4'hA, 4'hB, 4'hD, 4'hE};
    }
    cp_word : coverpoint b_word {
      bins first        = {0};
      bins body         = {[1 : W-2]};
      bins last         = {W-1};
      bins out_of_range = {[W : BRAM_WORDS-1]};
    }
    cp_gap : coverpoint b_gap {
      bins back_to_back = {0};
      bins short_gap    = {[1:3]};
      bins long_gap     = {[4:$]};
    }
    cp_align : coverpoint b_unaligned { bins aligned = {0}; bins unaligned = {1}; }

    x_dir_word : cross cp_dir, cp_word;
  endgroup

  // -------------------------------------------------------------------
  covergroup cg_rd;
    option.per_instance = 1;
    option.name         = "cg_rd";

    cp_press_width : coverpoint e.width iff (e.kind == SPR_EVT_START_RELEASE) {
      bins one_cycle    = {1};
      bins short_press  = {[2:3]};
      bins mid_press    = {[4:15]};
      bins long_press   = {[16 : FRAME_LATENCY]};
      bins outlasts_frame = {[FRAME_LATENCY+1 : $]};
    }
    cp_press_state : coverpoint e.busy iff (e.kind == SPR_EVT_START_PRESS) {
      bins press_when_idle = {0};
      bins press_when_busy = {1};
    }
    cp_reset_state : coverpoint e.busy iff (e.kind == SPR_EVT_RESET_ASSERT) {
      bins reset_when_idle = {0};
      bins reset_when_busy = {1};
    }
    cp_reset_point : coverpoint e.since_start iff (e.kind == SPR_EVT_RESET_ASSERT && e.busy) {
      bins while_streaming_early = {[0 : W/4]};
      bins while_streaming_late  = {[W/4+1 : W+3]};
      bins while_fwhm_scan       = {[W+4 : $]};
    }
    cp_reset_release : coverpoint e.start_held iff (e.kind == SPR_EVT_RESET_RELEASE) {
      bins start_low  = {0};
      bins start_held = {1};
    }
  endgroup

  // -------------------------------------------------------------------
  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_frame = new();
    cg_wr  = new();
    cg_rd  = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    wr_imp  = new("wr_imp",  this);
    rd_imp  = new("rd_imp",  this);
    frame_imp = new("frame_imp", this);
  endfunction

  function void write_frame(spr_frame_txn t);
    m          = t.exp;
    reason     = t.reason;
    reloaded   = t.reloaded;
    center_odd = (m.left_edge + m.right_edge) % 2;
    cg_frame.sample();
  endfunction

  function void write_wr(spr_wr_item tr);
    b_write     = tr.is_write();
    b_we        = tr.we;
    b_word      = tr.word_idx();
    b_gap       = tr.gap;
    b_unaligned = (tr.addr[1:0] != 2'b00);
    cg_wr.sample();
  endfunction

  function void write_rd(spr_rd_evt ev);
    e = ev;
    cg_rd.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("COV/SUMMARY", $sformatf("\n  cg_frame %6.2f%%\n  cg_wr  %6.2f%%\n  cg_rd  %6.2f%%",
                                       cg_frame.get_inst_coverage(), cg_wr.get_inst_coverage(),
                                       cg_rd.get_inst_coverage()), UVM_NONE)
  endfunction

endclass
