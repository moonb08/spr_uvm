// spr_rd_item.sv -- read-interface stimulus (reset / start button).

class spr_rd_item extends uvm_sequence_item;

  rand spr_rd_op_e op;
  rand int unsigned  cycles;      // START: button hold | RESET: rst_n low | IDLE: wait
  rand bit           wait_done;   // START: block until the next frame_done
  rand bit           hold_start;  // RESET: keep start_btn high through reset release

  constraint c_defaults {
    soft op         == SPR_RD_START;
    soft cycles     inside {[1:8]};
    soft wait_done  == 1;
    soft hold_start == 0;
    cycles >= 1;
  }

  `uvm_object_utils_begin(spr_rd_item)
    `uvm_field_enum(spr_rd_op_e, op, UVM_ALL_ON)
    `uvm_field_int(cycles,     UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(wait_done,  UVM_ALL_ON)
    `uvm_field_int(hold_start, UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "spr_rd_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s cycles=%0d wait_done=%0d hold_start=%0d",
                     op.name(), cycles, wait_done, hold_start);
  endfunction

endclass

typedef uvm_sequencer #(spr_rd_item) spr_rd_sequencer;


// spr_rd_evt -- what the Read Monitor saw (one event per object).
class spr_rd_evt extends uvm_sequence_item;

  spr_evt_e              kind;
  logic [ADDR_WIDTH-1:0] p_min;
  logic [ADDR_WIDTH-1:0] fwhm;
  logic [ADDR_WIDTH-1:0] fwhm_center;
  logic                  fwhm_valid;
  logic [7:0]            led;
  bit                    busy;          // DUT busy when the event happened
  int unsigned           latency;       // FRAME_DONE : busy duration (clk cycles)
  int unsigned           width;         // START_RELEASE : cycles start_btn was high
  int unsigned           since_start;   // RESET_ASSERT : cycles since the frame started
  bit                    start_held;    // RESET_RELEASE : start_btn high at release
  int unsigned           cycle;         // clk cycle stamp

  `uvm_object_utils(spr_rd_evt)

  function new(string name = "spr_rd_evt");
    super.new(name);
  endfunction

  function string convert2string();
    case (kind)
      SPR_EVT_FRAME_DONE:
        return $sformatf("@%0d FRAME_DONE p_min=%0d fwhm=%0d fwhm_center=%0d fwhm_valid=%0b latency=%0d led=%b",
                         cycle, p_min, fwhm, fwhm_center, fwhm_valid, latency, led);
      SPR_EVT_START_RELEASE:
        return $sformatf("@%0d START_RELEASE width=%0d", cycle, width);
      SPR_EVT_RESET_ASSERT:
        return $sformatf("@%0d RESET_ASSERT busy=%0b since_start=%0d", cycle, busy, since_start);
      SPR_EVT_RESET_RELEASE:
        return $sformatf("@%0d RESET_RELEASE start_held=%0b", cycle, start_held);
      default:
        return $sformatf("@%0d %s busy=%0b", cycle, kind.name(), busy);
    endcase
  endfunction

endclass
