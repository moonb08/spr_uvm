// spr_ref_model.sv -- REFERENCE MODEL component (the "Reference Model" box on
// the Maven TB slide).
//
//   inputs  (uvm_tlm_analysis_fifo = a mailbox behind an analysis export)
//     wr_fifo  <- Write Monitor : every Port-A access (writes build ref_mem)
//     rd_fifo  <- Read Monitor  : FRAME_START / FRAME_DONE / RESET events
//   outputs (analysis ports, into the scoreboard's FIFOs)
//     exp_ap   -> expected result, ONE per FRAME_DONE (scoreboard pairs 1:1)
//     rb_ap    -> expected read data for every in-range Port-A access
//
// ref_mem[] is the model's own copy of the image BRAM ("Ref_model Memory" on
// the slide). The arithmetic lives in spr_ref_calc.

// ---------------------------------------------------------------------
// expected result for one frame
class spr_exp_item extends uvm_sequence_item;
  `uvm_object_utils(spr_exp_item)

  spr_model_t  m;
  bit          skip;        // don't compare: memory unloaded / written mid-frame / no prediction
  bit          reloaded;    // memory written since the previous frame
  int unsigned frame_no;

  function new(string name = "spr_exp_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("frame #%0d skip=%0b reloaded=%0b %s", frame_no, skip, reloaded,
                     spr_ref_calc::to_string(m));
  endfunction
endclass

// ---------------------------------------------------------------------
// expected vs actual read data for one Port-A access
class spr_rb_item extends uvm_sequence_item;
  `uvm_object_utils(spr_rb_item)

  int unsigned word;
  bit [31:0]   exp_data;
  bit [31:0]   mask;        // only byte lanes that have been written are compared
  logic [31:0] act_data;
  string       access;      // original access, for messages

  function new(string name = "spr_rb_item");
    super.new(name);
  endfunction
endclass

// ---------------------------------------------------------------------
class spr_ref_model extends uvm_component;
  `uvm_component_utils(spr_ref_model)

  uvm_tlm_analysis_fifo #(spr_wr_item) wr_fifo;
  uvm_tlm_analysis_fifo #(spr_rd_evt)  rd_fifo;
  uvm_analysis_port     #(spr_exp_item) exp_ap;
  uvm_analysis_port     #(spr_rb_item)  rb_ap;

  spr_env_cfg cfg;

  // reference memory
  bit [31:0]   ref_mem [IMAGE_WIDTH];
  bit [3:0]    wmask   [IMAGE_WIDTH];     // byte lanes ever written

  spr_exp_item pending;                   // prediction for the frame in flight
  bit          frame_active;
  bit          wrote_since_start;

  int unsigned n_started, n_aborted, n_writes, n_reads, n_oob, n_wr_busy;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    wr_fifo = new("wr_fifo", this);
    rd_fifo = new("rd_fifo", this);
    exp_ap  = new("exp_ap",  this);
    rb_ap   = new("rb_ap",   this);
    if (!uvm_config_db #(spr_env_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("REF/NOCFG", "spr_env_cfg not found in config_db")
    foreach (ref_mem[i]) begin
      ref_mem[i] = 32'h0;
      wmask[i]   = 4'h0;
    end
  endfunction

  // Two consumer threads, one per input FIFO (mailbox-style blocking get).
  task run_phase(uvm_phase phase);
    spr_wr_item w;
    spr_rd_evt  e;
    fork
      forever begin
        wr_fifo.get(w);
        apply_access(w);
      end
      forever begin
        rd_fifo.get(e);
        handle_event(e);
      end
    join
  endtask

  // -------------------------------------------------------------------
  // Write-interface access: emit the read-back expectation, then update
  // ref_mem with the byte-enabled write (BRAM is read-first).
  function void apply_access(spr_wr_item tr);
    int unsigned w;
    spr_rb_item  rb;
    w = tr.word_idx();
    if (tr.is_write()) n_writes++; else n_reads++;

    if (w >= IMAGE_WIDTH) begin                // not backed by memory in the RTL
      n_oob++;
      return;
    end

    if (wmask[w] != 4'h0) begin
      rb          = spr_rb_item::type_id::create("rb");
      rb.word     = w;
      rb.exp_data = ref_mem[w];
      rb.mask     = {{8{wmask[w][3]}}, {8{wmask[w][2]}}, {8{wmask[w][1]}}, {8{wmask[w][0]}}};
      rb.act_data = tr.rdata;
      rb.access   = tr.convert2string();
      rb_ap.write(rb);
    end

    if (tr.is_write()) begin
      if (frame_active) begin
        n_wr_busy++;
        if (pending != null) pending.skip = 1;
        if (!cfg.allow_wr_busy)
          `uvm_error("REF/WR_BUSY", {"Port-A write while a frame is streaming: ", tr.convert2string()})
      end
      for (int b = 0; b < 4; b++)
        if (tr.we[b]) begin
          ref_mem[w][8*b +: 8] = tr.wdata[8*b +: 8];
          wmask[w][b]          = 1'b1;
        end
      wrote_since_start = 1;
    end
  endfunction

  // -------------------------------------------------------------------
  function void handle_event(spr_rd_evt ev);
    spr_wr_item w;
    case (ev.kind)

      SPR_EVT_FRAME_START: begin
        // Drain writes still sitting in wr_fifo so the prediction sees every
        // write that reached the DUT before the frame began.
        while (wr_fifo.try_get(w)) apply_access(w);
        predict(ev);
      end

      SPR_EVT_FRAME_DONE: begin
        if (pending == null) begin
          `uvm_error("REF/NO_PRED", {"frame_done without a frame start: ", ev.convert2string()})
          pending      = spr_exp_item::type_id::create("exp");
          pending.skip = 1;
        end
        exp_ap.write(pending);                 // exactly one expectation per FRAME_DONE
        pending      = null;
        frame_active = 0;
      end

      SPR_EVT_RESET_ASSERT: begin
        if (pending != null) begin
          n_aborted++;
          `uvm_info("REF/ABORT", $sformatf("reset @%0d aborted frame #%0d (%0d cycles in)",
                                           ev.cycle, pending.frame_no, ev.since_start), UVM_MEDIUM)
        end
        pending      = null;
        frame_active = 0;
      end

      default: ;
    endcase
  endfunction

  function void predict(spr_rd_evt ev);
    spr_line_t   cur, refp;
    int unsigned unloaded;
    unloaded = 0;
    for (int p = 0; p < IMAGE_WIDTH; p++) begin
      if (wmask[p] != 4'hF) unloaded++;
      cur[p]  = ref_mem[p][PIXEL_WIDTH-1:0];
      refp[p] = ref_mem[p][16 +: PIXEL_WIDTH];
    end
    n_started++;
    pending          = spr_exp_item::type_id::create("exp");
    pending.m        = spr_ref_calc::compute(cur, refp);
    pending.skip     = (unloaded != 0);
    pending.reloaded = wrote_since_start;
    pending.frame_no = n_started;
    wrote_since_start = 0;
    frame_active      = 1;
    if (unloaded != 0)
      `uvm_error("REF/UNLOADED", $sformatf("frame started with %0d BRAM words not fully written; DUT result is X", unloaded))
    `uvm_info("REF/PREDICT", $sformatf("@%0d %s", ev.cycle, pending.convert2string()), UVM_MEDIUM)
  endfunction

  // -------------------------------------------------------------------
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (pending != null)
      `uvm_error("REF/PENDING", $sformatf("frame #%0d started but never completed", pending.frame_no))
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("REF/SUMMARY", $sformatf({"\n",
      "  frames started   : %0d\n",
      "  frames aborted   : %0d  (reset mid-frame)\n",
      "  port-A writes    : %0d   reads: %0d   out-of-range: %0d   writes-while-busy: %0d"},
      n_started, n_aborted, n_writes, n_reads, n_oob, n_wr_busy), UVM_NONE)
  endfunction

endclass
