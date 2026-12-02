`timescale 1ns / 1ps

// image_stream.v — Read a packed pixel BRAM (port B) and stream it into
// spr_pipeline, then latch the results.
//
// Memory word layout (32-bit per pixel), one word per column index:
//     word[11:0]  = current_pixel  (12-bit)
//     word[27:16] = ref_pixel      (12-bit)
//   Depth = IMAGE_WIDTH words.  Written from the TCL console over JTAG-to-AXI
//   (see load_and_run.tcl); read here, one word per cycle.
//
// Sequence on `start`:
//   pulse start_frame to the pipeline, then walk addr 0..IMAGE_WIDTH-1,
//   presenting current/ref with a 1-cycle BRAM read-latency alignment.
//   When BOTH centroid.done and fwhm_done have fired, latch results and
//   raise frame_done for one cycle (results stay held until the next frame).
//
// fwhm_valid is derived here, not inside fwhm_calc: the width is only
// trustworthy when both half-max crossings sit strictly inside the frame.
// left_edge==0 or right_edge==IMAGE_WIDTH-1 means the dip runs off the array.

module image_stream #(
    parameter PIXEL_WIDTH = 12,
    parameter IMAGE_WIDTH = 1280,
    parameter ADDR_WIDTH  = 11,
    parameter ACC_WIDTH   = 33,
    parameter DEN_WIDTH   = 23
)(
    input  wire                    clk,
    input  wire                    rst_n,
    input  wire                    start,          // 1-cycle pulse: run a frame

    // Pixel BRAM read port (port B of the dual-port image memory)
    output reg  [ADDR_WIDTH-1:0]   mem_addr,
    output reg                     mem_en,
    input  wire [31:0]             mem_dout,       // registered BRAM output

    // Latched results
    output reg  [ADDR_WIDTH-1:0]   p_min,
    output reg  [ADDR_WIDTH-1:0]   fwhm,
    output reg  [ADDR_WIDTH-1:0]   fwhm_center,
    output reg                     fwhm_valid,
    output reg                     frame_done,
    output reg                     busy
);

    // ---- pipeline wiring ----
    reg                    pipe_start;
    reg  [PIXEL_WIDTH-1:0] cur_px, ref_px;
    reg                    pipe_valid;

    wire [ADDR_WIDTH-1:0]  pl_p_min, pl_fwhm, pl_fwhm_center;
    wire                   pl_cent_done, pl_fwhm_done;
    wire [ADDR_WIDTH-1:0]  pl_left_edge, pl_right_edge;
    wire [PIXEL_WIDTH-1:0] pl_max_depth;

    spr_pipeline #(
        .PIXEL_WIDTH(PIXEL_WIDTH), .IMAGE_WIDTH(IMAGE_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH), .ACC_WIDTH(ACC_WIDTH), .DEN_WIDTH(DEN_WIDTH)
    ) u_pipe (
        .clk(clk), .rst_n(rst_n),
        .start_frame(pipe_start),
        .current_pixel(cur_px), .ref_pixel(ref_px), .valid_in(pipe_valid),
        .ready_out(),
        .p_min(pl_p_min), .done(pl_cent_done), .busy(),
        .fwhm(pl_fwhm), .fwhm_center(pl_fwhm_center),
        .fwhm_done(pl_fwhm_done), .fwhm_busy(),
        .diff_pixel(), .valid_out_pixel(), .overflow_flag(),
        .dbg_numerator(), .dbg_denominator(),
        .dbg_max_depth(pl_max_depth),
        .dbg_left_edge(pl_left_edge), .dbg_right_edge(pl_right_edge)
    );

    // ---- control FSM ----
    localparam IDLE = 2'd0, PRIME = 2'd1, RUN = 2'd2, WAITDONE = 2'd3;
    reg [1:0]            state;
    reg [ADDR_WIDTH-1:0] issue_cnt;   // addresses issued 0..IMAGE_WIDTH-1
    reg                  issued_d1;    // "an address was issued last cycle"
    reg                  seen_cent, seen_fwhm;

    always @(posedge clk) begin
        if (!rst_n) begin
            state       <= IDLE;
            mem_addr    <= {ADDR_WIDTH{1'b0}};
            mem_en      <= 1'b0;
            issue_cnt   <= {ADDR_WIDTH{1'b0}};
            issued_d1   <= 1'b0;
            pipe_start  <= 1'b0;
            pipe_valid  <= 1'b0;
            cur_px      <= {PIXEL_WIDTH{1'b0}};
            ref_px      <= {PIXEL_WIDTH{1'b0}};
            seen_cent   <= 1'b0;
            seen_fwhm   <= 1'b0;
            busy        <= 1'b0;
            frame_done  <= 1'b0;
            p_min       <= {ADDR_WIDTH{1'b0}};
            fwhm        <= {ADDR_WIDTH{1'b0}};
            fwhm_center <= {ADDR_WIDTH{1'b0}};
            fwhm_valid  <= 1'b0;
        end
        else begin
            pipe_start <= 1'b0;
            frame_done <= 1'b0;

            // valid_in is the read-latency-aligned version of "issued an addr"
            pipe_valid <= issued_d1;
            cur_px     <= mem_dout[PIXEL_WIDTH-1:0];
            ref_px     <= mem_dout[16+PIXEL_WIDTH-1:16];
            issued_d1  <= mem_en;

            case (state)
                IDLE: begin
                    mem_en <= 1'b0;
                    if (start) begin
                        pipe_start <= 1'b1;          // kick the pipeline out of IDLE
                        issue_cnt  <= {ADDR_WIDTH{1'b0}};
                        mem_addr   <= {ADDR_WIDTH{1'b0}};
                        seen_cent  <= 1'b0;
                        seen_fwhm  <= 1'b0;
                        busy       <= 1'b1;
                        state      <= PRIME;
                    end
                end

                // one dead cycle so the pipeline is in ACCUMULATE/STORE before
                // the first valid_in arrives
                PRIME: begin
                    mem_en    <= 1'b1;               // issue address 0
                    mem_addr  <= {ADDR_WIDTH{1'b0}};
                    issue_cnt <= {ADDR_WIDTH{1'b0}};
                    state     <= RUN;
                end

                // issue addresses 1..IMAGE_WIDTH-1; valid_in lags by one cycle
                RUN: begin
                    if (issue_cnt == IMAGE_WIDTH - 1) begin
                        mem_en <= 1'b0;              // last address already issued
                        state  <= WAITDONE;
                    end
                    else begin
                        issue_cnt <= issue_cnt + 1'b1;
                        mem_addr  <= mem_addr + 1'b1;
                        mem_en    <= 1'b1;
                    end
                end

                WAITDONE: begin
                    mem_en <= 1'b0;
                    if (pl_cent_done) seen_cent <= 1'b1;
                    if (pl_fwhm_done) seen_fwhm <= 1'b1;
                    if ((seen_cent || pl_cent_done) &&
                        (seen_fwhm || pl_fwhm_done)) begin
                        p_min       <= pl_p_min;
                        fwhm        <= pl_fwhm;
                        fwhm_center <= pl_fwhm_center;
                        // width trustworthy only if both edges are interior
                        fwhm_valid  <= (pl_fwhm != {ADDR_WIDTH{1'b0}}) &&
                                       (pl_left_edge  != {ADDR_WIDTH{1'b0}}) &&
                                       (pl_right_edge != (IMAGE_WIDTH-1));
                        frame_done  <= 1'b1;
                        busy        <= 1'b0;
                        state       <= IDLE;
                    end
                end
            endcase
        end
    end

endmodule
