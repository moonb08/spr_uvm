// spr_rd_if.sv -- READ interface: reset, start button and the result/status
// outputs of spr_top (core clk domain).
//
//   DRV_MP : used by the Read BFM (spr_rd_driver)    via  virtual spr_rd_if.DRV_MP
//   MON_MP : used by the Read Monitor (spr_rd_monitor) via virtual spr_rd_if.MON_MP

`include "spr_macros.svh"

interface spr_rd_if (input logic clk);
  import spr_params_pkg::*;

  logic                  rst_n;
  logic                  start_btn;
  logic [ADDR_WIDTH-1:0] p_min;
  logic [ADDR_WIDTH-1:0] fwhm;
  logic [ADDR_WIDTH-1:0] fwhm_center;
  logic                  fwhm_valid;
  logic                  frame_done;
  logic                  busy;
  logic                  result_ready;
  logic [7:0]            led;

  // TB bookkeeping: number of frame_done pulses seen (lets the Read BFM wait
  // for "the next" completion without racing the monitor).
  int unsigned done_count = 0;
  always @(posedge clk) if (frame_done === 1'b1) done_count <= done_count + 1;

  clocking drv_cb @(posedge clk);
    default input #1step output #1;
    output rst_n, start_btn;
    input  busy, frame_done, result_ready;
  endclocking

  clocking mon_cb @(posedge clk);
    default input #1step;
    input rst_n, start_btn, p_min, fwhm, fwhm_center, fwhm_valid,
          frame_done, busy, result_ready, led;
  endclocking

  // Read BFM: drives reset/start, reads done_count to wait for completion.
  modport DRV_MP (clocking drv_cb, output rst_n, start_btn, input done_count);

  // Read Monitor: sample only.
  modport MON_MP (clocking mon_cb);

  // Port-level check (internal FSM checks live in tb/sva/spr_sva.sv).
  a_reset_clears: assert property (@(posedge clk)
      (rst_n === 1'b0) |=> (busy === 1'b0 && frame_done === 1'b0 && result_ready === 1'b0 &&
                            p_min == '0 && fwhm == '0 && fwhm_center == '0 && fwhm_valid === 1'b0))
    else `SPR_ASSERT_ERR("RD_IF", "outputs not cleared one cycle after synchronous reset");

endinterface
