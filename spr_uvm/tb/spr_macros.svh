// spr_macros.svh -- assertion failure reporting.
// In the UVM bench, assertion failures go through the UVM report server so
// they count as UVM_ERRORs (a failing SVA fails the test). Define
// SPR_SVA_NO_UVM to use plain $error (e.g. for a non-UVM bench).

`ifndef SPR_MACROS_SVH
`define SPR_MACROS_SVH

`ifdef SPR_SVA_NO_UVM
  `define SPR_ASSERT_ERR(ID, MSG) $error("[%s] %s", ID, MSG)
`else
  `define SPR_ASSERT_ERR(ID, MSG) uvm_pkg::uvm_report_error(ID, MSG, uvm_pkg::UVM_NONE)
`endif

`endif
