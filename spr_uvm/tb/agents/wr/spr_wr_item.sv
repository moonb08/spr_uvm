// spr_wr_item.sv -- one write-interface (Port-A) access (write when we != 0, else read).

class spr_wr_item extends uvm_sequence_item;

  rand bit [BRAM_AW-1:0] addr;          // byte address
  rand bit [3:0]         we;            // byte-lane write enables, 0 = read
  rand bit [31:0]        wdata;
  rand int unsigned      idle_cycles;   // en=0 cycles before this access

  // filled by the monitor
  logic [31:0]           rdata;         // port-A read data for this access (read-first)
  int unsigned           gap;           // idle cycles observed before this access

  // Address range/alignment are left to the sequences (a soft default here
  // would silently suppress out-of-range and unaligned dist weights).
  constraint c_idle { idle_cycles <= 16; }

  `uvm_object_utils_begin(spr_wr_item)
    `uvm_field_int(addr,        UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(we,          UVM_ALL_ON | UVM_BIN)
    `uvm_field_int(wdata,       UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(idle_cycles, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
    `uvm_field_int(rdata,       UVM_ALL_ON | UVM_HEX | UVM_NOCOMPARE)
    `uvm_field_int(gap,         UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
  `uvm_object_utils_end

  function new(string name = "spr_wr_item");
    super.new(name);
  endfunction

  function int unsigned word_idx();
    return addr[BRAM_AW-1:2];
  endfunction

  function bit is_write();
    return (we != 4'h0);
  endfunction

  function string convert2string();
    return $sformatf("%s word=%0d addr=0x%0h we=%b wdata=0x%08h rdata=0x%08h gap=%0d",
                     is_write() ? "WR" : "RD", word_idx(), addr, we, wdata, rdata, gap);
  endfunction

endclass

typedef uvm_sequencer #(spr_wr_item) spr_wr_sequencer;
