// tb_top.sv -- UVM top for spr_top.
//
// Clocks (plusargs, ns): +CLK_NS=10 (core, default 100 MHz like the board)
//                        +BRAM_CLK_NS=10 (Port A; use e.g. 7 to make it async)

`timescale 1ns / 1ps

module tb_top;

  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import spr_params_pkg::*;
  import spr_tb_pkg::*;

  // ---------------------------------------------------------------- clocks
  real  clk_ns  = 10.0;
  real  bram_ns = 10.0;
  logic clk      = 1'b0;
  logic bram_clk = 1'b0;

  initial begin
    void'($value$plusargs("CLK_NS=%f",      clk_ns));
    void'($value$plusargs("BRAM_CLK_NS=%f", bram_ns));
    fork
      forever #(clk_ns  / 2.0) clk      = ~clk;
      forever #(bram_ns / 2.0) bram_clk = ~bram_clk;
    join
  end

  // ------------------------------------------------------------ interfaces
  spr_wr_if wr_if (bram_clk);
  spr_rd_if rd_if (clk);

  // ------------------------------------------------------------------ DUT
  spr_top #(
    .PIXEL_WIDTH (PIXEL_WIDTH),
    .IMAGE_WIDTH (IMAGE_WIDTH),
    .ADDR_WIDTH  (ADDR_WIDTH),
    .ACC_WIDTH   (ACC_WIDTH),
    .DEN_WIDTH   (DEN_WIDTH),
    .BRAM_AW     (BRAM_AW)
  ) dut (
    .clk          (clk),
    .rst_n        (rd_if.rst_n),
    .start_btn    (rd_if.start_btn),

    .bram_clk     (bram_clk),
    .bram_en      (wr_if.en),
    .bram_we      (wr_if.we),
    .bram_addr    (wr_if.addr),
    .bram_wrdata  (wr_if.wrdata),
    .bram_rddata  (wr_if.rddata),

    .p_min        (rd_if.p_min),
    .fwhm         (rd_if.fwhm),
    .fwhm_center  (rd_if.fwhm_center),
    .fwhm_valid   (rd_if.fwhm_valid),
    .frame_done   (rd_if.frame_done),
    .busy         (rd_if.busy),
    .result_ready (rd_if.result_ready),
    .led          (rd_if.led)
  );

  // --------------------------------------------------------- assertions
`ifndef SPR_NO_SVA
  spr_sva_bind u_sva_bind ();
`endif

  // ------------------------------------------------- geometry sanity check
  initial begin
    if (BRAM_AW - 2 != ADDR_WIDTH)
      $fatal(1, "BRAM_AW-2 (%0d) must equal ADDR_WIDTH (%0d)", BRAM_AW - 2, ADDR_WIDTH);
    if ((1 << ADDR_WIDTH) < IMAGE_WIDTH)
      $fatal(1, "ADDR_WIDTH %0d too small for IMAGE_WIDTH %0d", ADDR_WIDTH, IMAGE_WIDTH);
  end

`ifdef SPR_VCD
  initial begin
    $dumpfile("spr_uvm.vcd");
    $dumpvars(0, tb_top);
  end
`endif

  // -------------------------------------------------------------- UVM
  initial begin
    uvm_config_db #(virtual spr_wr_if)::set(null, "uvm_test_top", "wr_vif", wr_if);
    uvm_config_db #(virtual spr_rd_if)::set(null, "uvm_test_top", "rd_vif", rd_if);
    run_test();
  end

endmodule
