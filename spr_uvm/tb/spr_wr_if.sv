// spr_wr_if.sv -- WRITE interface: Port A of the image BRAM (what the AXI
// BRAM Controller drives on the board). Byte address, 4 byte-lane write
// enables, read-first read data.
//
//   DRV_MP : used by the Write BFM (spr_wr_driver)   via  virtual spr_wr_if.DRV_MP
//   MON_MP : used by the Write Monitor (spr_wr_monitor) via virtual spr_wr_if.MON_MP

`include "spr_macros.svh"

interface spr_wr_if (input logic bram_clk);
  import spr_params_pkg::*;

  logic               en;
  logic [3:0]         we;
  logic [BRAM_AW-1:0] addr;      // byte address
  logic [31:0]        wrdata;
  logic [31:0]        rddata;

  clocking drv_cb @(posedge bram_clk);
    default input #1step output #1;
    output en, we, addr, wrdata;
    input  rddata;
  endclocking

  clocking mon_cb @(posedge bram_clk);
    default input #1step;
    input en, we, addr, wrdata, rddata;
  endclocking

  // Write BFM: clocking block for all cycle-based drives, plain outputs only
  // for the time-0 initialisation.
  modport DRV_MP (clocking drv_cb, output en, we, addr, wrdata);

  // Write Monitor: sample only.
  modport MON_MP (clocking mon_cb);

  // Protocol sanity on the TB side: no X on the controls the TB drives.
  a_no_x_en: assert property (@(posedge bram_clk) !$isunknown(en))
    else `SPR_ASSERT_ERR("WR_IF", "en is X/Z");
  a_no_x_cmd: assert property (@(posedge bram_clk) en |-> !$isunknown({we, addr}))
    else `SPR_ASSERT_ERR("WR_IF", "we/addr X/Z while en=1");
  a_no_x_wdata: assert property (@(posedge bram_clk) (en && we != 4'h0) |-> !$isunknown(wrdata))
    else `SPR_ASSERT_ERR("WR_IF", "wrdata X/Z on a write");

endinterface
