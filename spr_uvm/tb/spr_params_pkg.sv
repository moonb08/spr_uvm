// spr_params_pkg.sv -- DUT geometry shared by the TB, interfaces and tb_top.
//
// Defaults match the ZedBoard build (1280-pixel line, 11-bit address,
// 13-bit byte address on BRAM port A). Override for a faster sim with e.g.
//   +define+SPR_IMAGE_WIDTH=256 +define+SPR_ADDR_WIDTH=8 +define+SPR_BRAM_AW=10
// Rule (same 3-way sync as the Python --width flag):
//   ADDR_WIDTH = ceil(log2(IMAGE_WIDTH)),  BRAM_AW = ADDR_WIDTH + 2.
// Coverage bins assume IMAGE_WIDTH >= 256.

`ifndef SPR_IMAGE_WIDTH
  `define SPR_IMAGE_WIDTH 1280
`endif
`ifndef SPR_ADDR_WIDTH
  `define SPR_ADDR_WIDTH 11
`endif
`ifndef SPR_BRAM_AW
  `define SPR_BRAM_AW 13
`endif

package spr_params_pkg;

  localparam int PIXEL_WIDTH = 12;
  localparam int IMAGE_WIDTH = `SPR_IMAGE_WIDTH;
  localparam int ADDR_WIDTH  = `SPR_ADDR_WIDTH;
  localparam int ACC_WIDTH   = 33;
  localparam int DEN_WIDTH   = 23;
  localparam int BRAM_AW     = `SPR_BRAM_AW;

  localparam int PIX_MAX     = (1 << PIXEL_WIDTH) - 1;   // 4095
  localparam int BRAM_WORDS  = 1 << (BRAM_AW - 2);       // word indices reachable on port A

  // Clock cycles from the cycle busy rises to the cycle frame_done is high.
  // Measured on the RTL (Icarus, 61 frames) and checked on every frame:
  //   frame with a dip : fwhm_calc runs its SCAN pass  -> 2*IMAGE_WIDTH + 7
  //   no dip (max = 0) : fwhm_calc skips SCAN, the centroid's
  //                      div-by-zero path finishes last -> IMAGE_WIDTH + 7
  localparam int FRAME_LATENCY       = 2*IMAGE_WIDTH + 7;
  localparam int FRAME_LATENCY_NODIP = IMAGE_WIDTH + 7;

endpackage
