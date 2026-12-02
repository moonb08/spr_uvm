// spr_sva.sv -- white-box assertions bound into the RTL (no RTL edits).
//
//   image_stream_sva    control FSM, read burst, frame_done/busy protocol, liveness
//   roi_centroid_sva    FSM, divider length, div-by-zero path, p_min range
//   fwhm_calc_sva       FSM, exact SCAN length, edge ordering, fwhm formula
//   bg_subtraction_sva  dip/diff arithmetic against the inputs
//   spr_top_sva         start pulse, sticky result_ready, LED decode, X checks
//
// spr_sva_bind holds the bind statements; tb_top instantiates it.
// Compile with +define+SPR_NO_SVA to leave all of this out.

`include "spr_macros.svh"

`ifndef SPR_NO_SVA

// =====================================================================
module image_stream_sva #(
  parameter int IMAGE_WIDTH = 1280,
  parameter int ADDR_WIDTH  = 11
)(
  input logic                  clk,
  input logic                  rst_n,
  input logic                  start,
  input logic [1:0]            state,
  input logic                  mem_en,
  input logic [ADDR_WIDTH-1:0] mem_addr,
  input logic                  pipe_start,
  input logic                  pipe_valid,
  input logic                  busy,
  input logic                  frame_done
);
  localparam logic [1:0] IDLE = 2'd0, PRIME = 2'd1, RUN = 2'd2, WAITDONE = 2'd3;
  localparam int MAX_LAT = 2*IMAGE_WIDTH + 64;

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // burst counters (cleared when the pipeline is kicked)
  int unsigned en_cnt, vld_cnt;
  always_ff @(posedge clk) begin
    if (!rst_n || pipe_start) begin
      en_cnt  <= 0;
      vld_cnt <= 0;
    end
    else begin
      if (mem_en)     en_cnt  <= en_cnt  + 1;
      if (pipe_valid) vld_cnt <= vld_cnt + 1;
    end
  end

  // ---- FSM ----
  a_state_known : assert property (!$isunknown(state))
    else `SPR_ASSERT_ERR("SVA/STREAM", "state is X");
  a_idle_stay   : assert property (state == IDLE && !start |=> state == IDLE)
    else `SPR_ASSERT_ERR("SVA/STREAM", "left IDLE without start");
  a_idle_go     : assert property (state == IDLE && start |=> state == PRIME)
    else `SPR_ASSERT_ERR("SVA/STREAM", "start in IDLE did not go to PRIME");
  a_prime       : assert property (state == PRIME |=> state == RUN)
    else `SPR_ASSERT_ERR("SVA/STREAM", "PRIME not followed by RUN");
  a_run         : assert property (state == RUN |=> state inside {RUN, WAITDONE})
    else `SPR_ASSERT_ERR("SVA/STREAM", "illegal exit from RUN");
  a_wait        : assert property (state == WAITDONE |=> state inside {WAITDONE, IDLE})
    else `SPR_ASSERT_ERR("SVA/STREAM", "illegal exit from WAITDONE");

  // ---- handshake ----
  a_busy_fsm    : assert property (busy == (state != IDLE))
    else `SPR_ASSERT_ERR("SVA/STREAM", "busy disagrees with FSM state");
  a_done_pulse  : assert property (frame_done |=> !frame_done)
    else `SPR_ASSERT_ERR("SVA/STREAM", "frame_done longer than one cycle");
  a_done_idle   : assert property (frame_done |-> !busy && state == IDLE)
    else `SPR_ASSERT_ERR("SVA/STREAM", "frame_done while still busy");
  a_pipe_kick   : assert property (pipe_start |-> $past(state) == IDLE && state == PRIME)
    else `SPR_ASSERT_ERR("SVA/STREAM", "pipe_start outside IDLE->PRIME");

  // ---- read burst: addresses 0..W-1, consecutive, exactly W of them ----
  a_idle_no_rd  : assert property (state == IDLE |-> !mem_en)
    else `SPR_ASSERT_ERR("SVA/STREAM", "BRAM read enabled in IDLE");
  a_first_addr  : assert property ($rose(mem_en) |-> mem_addr == '0)
    else `SPR_ASSERT_ERR("SVA/STREAM", "burst does not start at address 0");
  a_addr_incr   : assert property (mem_en && $past(mem_en) |-> mem_addr == $past(mem_addr) + 1'b1)
    else `SPR_ASSERT_ERR("SVA/STREAM", "burst address not incrementing by 1");
  a_burst_len   : assert property ($fell(mem_en) && $past(rst_n) |-> en_cnt == IMAGE_WIDTH)
    else `SPR_ASSERT_ERR("SVA/STREAM", $sformatf("burst length %0d != %0d", en_cnt, IMAGE_WIDTH));
  a_valid_len   : assert property ($fell(pipe_valid) && $past(rst_n) |-> vld_cnt == IMAGE_WIDTH)
    else `SPR_ASSERT_ERR("SVA/STREAM", $sformatf("valid_in pulses %0d != %0d", vld_cnt, IMAGE_WIDTH));

  // ---- liveness ----
  a_completes   : assert property ($rose(busy) |-> ##[1:MAX_LAT] frame_done)
    else `SPR_ASSERT_ERR("SVA/STREAM", "frame did not complete within the latency bound");

  c_frame       : cover property ($rose(busy) ##[1:MAX_LAT] frame_done);
  c_start_busy  : cover property (state != IDLE && start);   // ignored press
endmodule


// =====================================================================
module roi_centroid_sva #(
  parameter int IMAGE_WIDTH = 1280,
  parameter int ADDR_WIDTH  = 11,
  parameter int ACC_WIDTH   = 33,
  parameter int DEN_WIDTH   = 23
)(
  input logic                  clk,
  input logic                  rst_n,
  input logic                  start,
  input logic                  valid_in,
  input logic                  done,
  input logic                  busy,
  input logic [1:0]            state,
  input logic [5:0]            div_count,
  input logic [DEN_WIDTH-1:0]  div_divisor,
  input logic [ADDR_WIDTH-1:0] pix_count,
  input logic [ADDR_WIDTH-1:0] p_min
);
  localparam logic [1:0] IDLE = 2'd0, ACCUM = 2'd1, DIVIDE = 2'd2, DONE_ST = 2'd3;

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  a_idle_stay : assert property (state == IDLE && !start |=> state == IDLE)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "left IDLE without start");
  a_idle_go   : assert property (state == IDLE && start |=> state == ACCUM)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "start did not enter ACCUMULATE");
  a_accum     : assert property (state == ACCUM |=> state inside {ACCUM, DIVIDE})
    else `SPR_ASSERT_ERR("SVA/CENTROID", "illegal exit from ACCUMULATE");
  a_accum_end : assert property (state == ACCUM && valid_in && pix_count == IMAGE_WIDTH-1 |=> state == DIVIDE)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "last pixel did not start the divider");
  a_divide    : assert property (state == DIVIDE |=> state inside {DIVIDE, DONE_ST})
    else `SPR_ASSERT_ERR("SVA/CENTROID", "illegal exit from DIVIDE");
  a_div_bound : assert property (state == DIVIDE |-> div_count < ACC_WIDTH)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "divider ran past ACC_WIDTH iterations");
  a_div_last  : assert property (state == DIVIDE && div_count == ACC_WIDTH-1 |=> state == DONE_ST)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "divider did not stop after ACC_WIDTH iterations");
  a_div_zero  : assert property (state == DIVIDE && div_divisor == '0 |=> state == DONE_ST)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "div-by-zero guard not taken");
  a_done_st   : assert property (state == DONE_ST |=> state == IDLE && done)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "DONE state did not pulse done");
  a_done_pulse: assert property (done |=> !done)
    else `SPR_ASSERT_ERR("SVA/CENTROID", "done longer than one cycle");
  a_busy_fsm  : assert property (busy == (state != IDLE))
    else `SPR_ASSERT_ERR("SVA/CENTROID", "busy disagrees with FSM state");
  a_pmin_rng  : assert property (done |-> p_min < IMAGE_WIDTH)
    else `SPR_ASSERT_ERR("SVA/CENTROID", $sformatf("p_min %0d outside the line", p_min));

  c_div_zero  : cover property (state == DIVIDE && div_divisor == '0);
  c_div_full  : cover property (state == DIVIDE && div_count == ACC_WIDTH-1);
endmodule


// =====================================================================
module fwhm_calc_sva #(
  parameter int IMAGE_WIDTH = 1280,
  parameter int ADDR_WIDTH  = 11,
  parameter int PIXEL_WIDTH = 12
)(
  input logic                   clk,
  input logic                   rst_n,
  input logic                   start,
  input logic                   done,
  input logic                   busy,
  input logic [1:0]             state,
  input logic [PIXEL_WIDTH-1:0] max_depth,
  input logic [PIXEL_WIDTH-1:0] half_max,
  input logic [ADDR_WIDTH-1:0]  left_edge,
  input logic [ADDR_WIDTH-1:0]  right_edge,
  input logic                   found_left,
  input logic [ADDR_WIDTH-1:0]  fwhm,
  input logic [ADDR_WIDTH-1:0]  fwhm_center
);
  localparam logic [1:0] IDLE = 2'd0, STORE = 2'd1, SCAN = 2'd2, DONE_ST = 2'd3;

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  a_idle_stay : assert property (state == IDLE && !start |=> state == IDLE)
    else `SPR_ASSERT_ERR("SVA/FWHM", "left IDLE without start");
  a_idle_go   : assert property (state == IDLE && start |=> state == STORE)
    else `SPR_ASSERT_ERR("SVA/FWHM", "start did not enter STORE");
  a_store     : assert property (state == STORE |=> state inside {STORE, SCAN, DONE_ST})
    else `SPR_ASSERT_ERR("SVA/FWHM", "illegal exit from STORE");
  a_scan      : assert property (state == SCAN |=> state inside {SCAN, DONE_ST})
    else `SPR_ASSERT_ERR("SVA/FWHM", "illegal exit from SCAN");
  a_scan_len  : assert property ($rose(state == SCAN) |-> (state == SCAN)[*IMAGE_WIDTH+1] ##1 state == DONE_ST)
    else `SPR_ASSERT_ERR("SVA/FWHM", "SCAN did not last exactly IMAGE_WIDTH+1 cycles");
  a_done_st   : assert property (state == DONE_ST |=> state == IDLE && done)
    else `SPR_ASSERT_ERR("SVA/FWHM", "DONE state did not pulse done");
  a_done_pulse: assert property (done |=> !done)
    else `SPR_ASSERT_ERR("SVA/FWHM", "done longer than one cycle");
  a_busy_fsm  : assert property (busy == (state != IDLE))
    else `SPR_ASSERT_ERR("SVA/FWHM", "busy disagrees with FSM state");

  a_half      : assert property (state == SCAN |-> half_max != '0 && half_max <= max_depth)
    else `SPR_ASSERT_ERR("SVA/FWHM", $sformatf("half_max %0d vs max %0d", half_max, max_depth));
  a_edges     : assert property (found_left |-> left_edge <= right_edge)
    else `SPR_ASSERT_ERR("SVA/FWHM", "left_edge > right_edge");
  a_fwhm_eq   : assert property (done && found_left |-> fwhm == right_edge - left_edge + 1)
    else `SPR_ASSERT_ERR("SVA/FWHM", "fwhm != right - left + 1");
  a_center_in : assert property (done && found_left |-> fwhm_center >= left_edge && fwhm_center <= right_edge)
    else `SPR_ASSERT_ERR("SVA/FWHM", "fwhm_center outside [left,right]");
  a_no_dip    : assert property (done && !found_left |-> fwhm == '0 && fwhm_center == '0)
    else `SPR_ASSERT_ERR("SVA/FWHM", "no-dip frame produced non-zero fwhm");

  c_skip_scan : cover property (state == STORE ##1 state == DONE_ST);   // all-zero dip
  c_scan      : cover property (state == SCAN ##1 state == DONE_ST);
endmodule


// =====================================================================
module bg_subtraction_sva #(
  parameter int PIXEL_WIDTH = 12
)(
  input logic                   clk,
  input logic                   rst_n,
  input logic                   valid_in,
  input logic [PIXEL_WIDTH-1:0] current_pixel,
  input logic [PIXEL_WIDTH-1:0] ref_pixel,
  input logic                   valid_out,
  input logic [PIXEL_WIDTH-1:0] dip_depth,
  input logic [PIXEL_WIDTH-1:0] diff_pixel,
  input logic                   overflow_flag
);
  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  a_valid_lat : assert property ($past(rst_n) |-> valid_out == $past(valid_in))
    else `SPR_ASSERT_ERR("SVA/BGSUB", "valid_out is not valid_in delayed by 1");
  a_dip       : assert property (valid_in |=> dip_depth ==
                                 (($past(ref_pixel) > $past(current_pixel)) ?
                                  ($past(ref_pixel) - $past(current_pixel)) : 0))
    else `SPR_ASSERT_ERR("SVA/BGSUB", "dip_depth != max(ref - cur, 0)");
  a_diff      : assert property (valid_in |=> diff_pixel ==
                                 (($past(current_pixel) >= $past(ref_pixel)) ?
                                  ($past(current_pixel) - $past(ref_pixel)) : 0))
    else `SPR_ASSERT_ERR("SVA/BGSUB", "diff_pixel != max(cur - ref, 0)");
  a_exclusive : assert property (valid_out |-> (dip_depth == '0 || diff_pixel == '0))
    else `SPR_ASSERT_ERR("SVA/BGSUB", "dip_depth and diff_pixel both non-zero");
  a_flag      : assert property (valid_out |-> overflow_flag == (dip_depth != '0))
    else `SPR_ASSERT_ERR("SVA/BGSUB", "overflow_flag disagrees with dip_depth");
endmodule


// =====================================================================
module spr_top_sva #(
  parameter int ADDR_WIDTH = 11
)(
  input logic                  clk,
  input logic                  rst_n,
  input logic                  start_pulse,
  input logic                  busy,
  input logic                  frame_done,
  input logic                  result_ready,
  input logic [7:0]            led,
  input logic                  fwhm_valid,
  input logic [ADDR_WIDTH-1:0] p_min,
  input logic [ADDR_WIDTH-1:0] fwhm,
  input logic [ADDR_WIDTH-1:0] fwhm_center
);
  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  a_start_1cyc : assert property (start_pulse |=> !start_pulse)
    else `SPR_ASSERT_ERR("SVA/TOP", "start_pulse longer than one cycle");
  a_rr_set     : assert property (frame_done |=> result_ready)
    else `SPR_ASSERT_ERR("SVA/TOP", "result_ready not set after frame_done");
  a_rr_cause   : assert property ($rose(result_ready) |-> $past(frame_done))
    else `SPR_ASSERT_ERR("SVA/TOP", "result_ready rose without frame_done");
  a_rr_hold    : assert property (result_ready && !busy |=> result_ready)
    else `SPR_ASSERT_ERR("SVA/TOP", "result_ready dropped while idle");
  a_rr_clear   : assert property (result_ready && busy |=> !result_ready)
    else `SPR_ASSERT_ERR("SVA/TOP", "result_ready not cleared by a new frame");

  a_led_busy   : assert property (busy |-> led == 8'h80)
    else `SPR_ASSERT_ERR("SVA/TOP", "LED pattern wrong while busy");
  a_led_result : assert property (!busy && result_ready |-> led == {fwhm_valid, p_min[6:0]})
    else `SPR_ASSERT_ERR("SVA/TOP", "LED does not show {fwhm_valid, p_min[6:0]}");
  a_led_idle   : assert property (!busy && !result_ready |-> led == 8'h01)
    else `SPR_ASSERT_ERR("SVA/TOP", "LED idle pattern wrong");

  a_ctl_known  : assert property (!$isunknown({busy, frame_done, result_ready}))
    else `SPR_ASSERT_ERR("SVA/TOP", "X on busy/frame_done/result_ready");
  a_res_known  : assert property (frame_done |-> !$isunknown({p_min, fwhm, fwhm_center, fwhm_valid}))
    else `SPR_ASSERT_ERR("SVA/TOP", "X on results at frame_done (unloaded BRAM?)");
endmodule


// =====================================================================
// Binds. Parameter and port expressions resolve inside the target module.
// =====================================================================
module spr_sva_bind;

  bind image_stream image_stream_sva #(
    .IMAGE_WIDTH(IMAGE_WIDTH), .ADDR_WIDTH(ADDR_WIDTH)
  ) u_image_stream_sva (
    .clk(clk), .rst_n(rst_n), .start(start), .state(state),
    .mem_en(mem_en), .mem_addr(mem_addr),
    .pipe_start(pipe_start), .pipe_valid(pipe_valid),
    .busy(busy), .frame_done(frame_done)
  );

  bind roi_centroid roi_centroid_sva #(
    .IMAGE_WIDTH(IMAGE_WIDTH), .ADDR_WIDTH(ADDR_WIDTH),
    .ACC_WIDTH(ACC_WIDTH), .DEN_WIDTH(DEN_WIDTH)
  ) u_roi_centroid_sva (
    .clk(clk), .rst_n(rst_n), .start(start), .valid_in(valid_in),
    .done(done), .busy(busy), .state(state), .div_count(div_count),
    .div_divisor(div_divisor), .pix_count(pix_count), .p_min(p_min)
  );

  bind fwhm_calc fwhm_calc_sva #(
    .IMAGE_WIDTH(IMAGE_WIDTH), .ADDR_WIDTH(ADDR_WIDTH), .PIXEL_WIDTH(PIXEL_WIDTH)
  ) u_fwhm_calc_sva (
    .clk(clk), .rst_n(rst_n), .start(start), .done(done), .busy(busy),
    .state(state), .max_depth(max_depth), .half_max(half_max),
    .left_edge(left_edge), .right_edge(right_edge), .found_left(found_left),
    .fwhm(fwhm), .fwhm_center(fwhm_center)
  );

  bind bg_subtraction bg_subtraction_sva #(
    .PIXEL_WIDTH(PIXEL_WIDTH)
  ) u_bg_subtraction_sva (
    .clk(clk), .rst_n(rst_n), .valid_in(valid_in),
    .current_pixel(current_pixel), .ref_pixel(ref_pixel),
    .valid_out(valid_out), .dip_depth(dip_depth), .diff_pixel(diff_pixel),
    .overflow_flag(overflow_flag)
  );

  bind spr_top spr_top_sva #(
    .ADDR_WIDTH(ADDR_WIDTH)
  ) u_spr_top_sva (
    .clk(clk), .rst_n(rst_n), .start_pulse(start_pulse), .busy(busy),
    .frame_done(frame_done), .result_ready(result_ready), .led(led),
    .fwhm_valid(fwhm_valid), .p_min(p_min), .fwhm(fwhm), .fwhm_center(fwhm_center)
  );

endmodule

`endif // SPR_NO_SVA
