// spr_seqs.sv -- agent-level sequences.

// =====================================================================
// Port-A (BRAM) sequences
// =====================================================================
class spr_wr_base_seq extends uvm_sequence #(spr_wr_item);
  `uvm_object_utils(spr_wr_base_seq)

  function new(string name = "spr_wr_base_seq");
    super.new(name);
  endfunction

  // one access with explicit fields (no solver call: frame loads are 1280 items)
  task access(bit [BRAM_AW-1:0] a_addr, bit [3:0] a_we, bit [31:0] a_data, int unsigned a_idle = 0);
    spr_wr_item it;
    it = spr_wr_item::type_id::create("it");
    start_item(it);
    it.addr        = a_addr;
    it.we          = a_we;
    it.wdata       = a_data;
    it.idle_cycles = a_idle;
    finish_item(it);
  endtask

  task write_word(int unsigned word, bit [31:0] data, int unsigned idle = 0);
    access(BRAM_AW'(word * 4), 4'hF, data, idle);
  endtask

  task read_word(int unsigned word, int unsigned idle = 0);
    access(BRAM_AW'(word * 4), 4'h0, 32'h0, idle);
  endtask
endclass


// Write a whole frame, one packed word per column (what load_and_run.tcl does).
class spr_wr_load_seq extends spr_wr_base_seq;
  `uvm_object_utils(spr_wr_load_seq)

  spr_frame frame;
  bit       shuffle  = 0;   // random word order
  bit       gaps     = 0;   // random 0..3 idle cycles between writes
  bit       junk_pad = 0;   // random data in the unused bits

  function new(string name = "spr_wr_load_seq");
    super.new(name);
  endfunction

  task body();
    int unsigned order[$];
    if (frame == null) `uvm_fatal("LOAD_SEQ", "frame handle is null")
    for (int unsigned i = 0; i < IMAGE_WIDTH; i++) order.push_back(i);
    if (shuffle) order.shuffle();
    foreach (order[k])
      write_word(order[k], frame.packed_word(order[k], junk_pad), gaps ? $urandom_range(0, 3) : 0);
    `uvm_info("LOAD_SEQ", $sformatf("loaded %0d words (shuffle=%0d gaps=%0d junk=%0d): %s",
                                    IMAGE_WIDTH, shuffle, gaps, junk_pad, frame.convert2string()), UVM_MEDIUM)
  endtask
endclass


// Read back a word range (scoreboard checks rdata against its shadow).
class spr_wr_readback_seq extends spr_wr_base_seq;
  `uvm_object_utils(spr_wr_readback_seq)

  int unsigned first = 0;
  int unsigned last  = IMAGE_WIDTH - 1;
  bit          gaps  = 0;

  function new(string name = "spr_wr_readback_seq");
    super.new(name);
  endfunction

  task body();
    for (int unsigned w = first; w <= last; w++)
      read_word(w, gaps ? $urandom_range(0, 3) : 0);
  endtask
endclass


// Random mix of partial (byte-lane) writes and reads, optionally out of range
// and/or unaligned. Uses the solver.
class spr_wr_random_seq extends spr_wr_base_seq;
  `uvm_object_utils(spr_wr_random_seq)

  rand int unsigned n;
  rand bit          allow_oob;
  rand bit          allow_unaligned;

  constraint c_n { n inside {[1:400]}; soft allow_oob == 0; soft allow_unaligned == 0; }

  function new(string name = "spr_wr_random_seq");
    super.new(name);
  endfunction

  task body();
    spr_wr_item it;
    repeat (n) begin
      it = spr_wr_item::type_id::create("it");
      start_item(it);
      if (!it.randomize() with {
            we dist {4'h0 := 30, 4'hF := 20, [4'h1:4'hE] :/ 50};
            if (allow_oob) { addr[BRAM_AW-1:2] dist {[0:IMAGE_WIDTH-1] :/ 70, [IMAGE_WIDTH:BRAM_WORDS-1] :/ 30}; }
            else           { addr[BRAM_AW-1:2] < IMAGE_WIDTH; }
            if (allow_unaligned) { addr[1:0] dist {2'b00 := 50, [2'b01:2'b11] :/ 50}; }
            else                 { addr[1:0] == 2'b00; }
            idle_cycles dist {0 := 60, [1:3] :/ 30, [4:8] :/ 10};
          })
        `uvm_fatal("RAND_SEQ", "randomize failed")
      finish_item(it);
    end
  endtask
endclass


// =====================================================================
// Control sequences
// =====================================================================
class spr_rd_start_seq extends uvm_sequence #(spr_rd_item);
  `uvm_object_utils(spr_rd_start_seq)

  int unsigned hold      = 2;
  bit          wait_done = 1;

  function new(string name = "spr_rd_start_seq");
    super.new(name);
  endfunction

  task body();
    req = spr_rd_item::type_id::create("req");
    start_item(req);
    req.op        = SPR_RD_START;
    req.cycles    = (hold == 0) ? 1 : hold;
    req.wait_done = wait_done;
    finish_item(req);
  endtask
endclass


class spr_rd_reset_seq extends uvm_sequence #(spr_rd_item);
  `uvm_object_utils(spr_rd_reset_seq)

  int unsigned cycles     = 3;
  bit          hold_start = 0;

  function new(string name = "spr_rd_reset_seq");
    super.new(name);
  endfunction

  task body();
    req = spr_rd_item::type_id::create("req");
    start_item(req);
    req.op         = SPR_RD_RESET;
    req.cycles     = (cycles == 0) ? 1 : cycles;
    req.hold_start = hold_start;
    finish_item(req);
  endtask
endclass


class spr_rd_idle_seq extends uvm_sequence #(spr_rd_item);
  `uvm_object_utils(spr_rd_idle_seq)

  int unsigned cycles = 1;

  function new(string name = "spr_rd_idle_seq");
    super.new(name);
  endfunction

  task body();
    req = spr_rd_item::type_id::create("req");
    start_item(req);
    req.op     = SPR_RD_IDLE;
    req.cycles = (cycles == 0) ? 1 : cycles;
    finish_item(req);
  endtask
endclass
