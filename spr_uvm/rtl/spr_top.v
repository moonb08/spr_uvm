`timescale 1ns / 1ps

// spr_top.v — Camera-free SPRi accelerator top for ZedBoard.
//
// Image source is a dual-port BRAM loaded at RUNTIME from the Vivado TCL
// console over JTAG-to-AXI (no rebuild, no PS software). Port A is exposed
// as a Xilinx-style BRAM interface and connects to an AXI BRAM Controller
// in the block design; port B is read by image_stream and fed to the
// SPR pipeline. Results are held in registers and mirrored to the 8 LEDs.
//
// Packed word layout (32-bit, one per column index 0..IMAGE_WIDTH-1):
//     [11:0]  current_pixel
//     [27:16] ref_pixel
//
// Port A address (bram_addr) is a BYTE address from the AXI BRAM Controller;
// the low 2 bits are dropped to form the word index.

module spr_top #(
    parameter PIXEL_WIDTH  = 12,
    parameter IMAGE_WIDTH  = 1280,
    parameter ADDR_WIDTH   = 11,          // ceil(log2(IMAGE_WIDTH))
    parameter ACC_WIDTH    = 33,
    parameter DEN_WIDTH    = 23,
    parameter BRAM_AW      = 13           // byte-addr width: IMAGE_WIDTH*4 = 5120 B
)(
    input  wire                    clk,
    input  wire                    rst_n,       // active-low reset (see xdc)
    input  wire                    start_btn,   // pushbutton: run one frame

    // ---- Port A: image BRAM write side (to AXI BRAM Controller) ----
    input  wire                    bram_clk,
    input  wire                    bram_en,
    input  wire [3:0]              bram_we,
    input  wire [BRAM_AW-1:0]      bram_addr,   // byte address
    input  wire [31:0]             bram_wrdata,
    output reg  [31:0]             bram_rddata,

    // ---- Results (also brought to top for ILA / pins) ----
    output wire [ADDR_WIDTH-1:0]   p_min,
    output wire [ADDR_WIDTH-1:0]   fwhm,
    output wire [ADDR_WIDTH-1:0]   fwhm_center,
    output wire                    fwhm_valid,
    output wire                    frame_done,
    output wire                    busy,
    output wire                    result_ready,  // sticky version of frame_done;
                                                    // safe to poll over slow JTAG-AXI

    output reg  [7:0]              led
);

    // -------------------------------------------------------------------
    // Dual-port image memory (Vivado infers a Block RAM).
    // Port A: synchronous write/read on bram_clk (AXI BRAM Controller).
    // Port B: synchronous read on clk (streamer).
    // -------------------------------------------------------------------
    localparam MEM_DEPTH = IMAGE_WIDTH;
    (* ram_style = "block" *) reg [31:0] img_mem [0:MEM_DEPTH-1];

    wire [ADDR_WIDTH-1:0] a_word = bram_addr[BRAM_AW-1:2];   // drop byte lanes

    // Port A — write with byte-enables, plus read-back
    always @(posedge bram_clk) begin
        if (bram_en) begin
            if (bram_we[0]) img_mem[a_word][7:0]   <= bram_wrdata[7:0];
            if (bram_we[1]) img_mem[a_word][15:8]  <= bram_wrdata[15:8];
            if (bram_we[2]) img_mem[a_word][23:16] <= bram_wrdata[23:16];
            if (bram_we[3]) img_mem[a_word][31:24] <= bram_wrdata[31:24];
            bram_rddata <= img_mem[a_word];
        end
    end

    // Port B — read for the streamer
    wire [ADDR_WIDTH-1:0] b_addr;
    wire                  b_en;
    reg  [31:0]           b_dout;
    always @(posedge clk) begin
        if (b_en) b_dout <= img_mem[b_addr];
    end

    // -------------------------------------------------------------------
    // Start pushbutton -> single-cycle pulse (2-FF sync + rising edge)
    // -------------------------------------------------------------------
    reg [2:0] btn_sync;
    always @(posedge clk) begin
        if (!rst_n) btn_sync <= 3'b000;
        else        btn_sync <= {btn_sync[1:0], start_btn};
    end
    wire start_pulse = (btn_sync[2:1] == 2'b01);

    // -------------------------------------------------------------------
    // Streamer + pipeline
    // -------------------------------------------------------------------
    image_stream #(
        .PIXEL_WIDTH(PIXEL_WIDTH), .IMAGE_WIDTH(IMAGE_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH), .ACC_WIDTH(ACC_WIDTH), .DEN_WIDTH(DEN_WIDTH)
    ) u_stream (
        .clk(clk), .rst_n(rst_n),
        .start(start_pulse),
        .mem_addr(b_addr), .mem_en(b_en), .mem_dout(b_dout),
        .p_min(p_min), .fwhm(fwhm), .fwhm_center(fwhm_center),
        .fwhm_valid(fwhm_valid), .frame_done(frame_done), .busy(busy)
    );

    // -------------------------------------------------------------------
    // LED status: busy on LED7; on completion show p_min[6:0] and a
    // validity bit; before first frame, idle pattern.
    // -------------------------------------------------------------------
    reg done_latch;
    always @(posedge clk) begin
        if (!rst_n)          done_latch <= 1'b0;
        else if (frame_done) done_latch <= 1'b1;
        else if (busy)       done_latch <= 1'b0;
    end
    assign result_ready = done_latch;

    always @(*) begin
        if (busy)            led = 8'b1000_0000;             // running
        else if (done_latch) led = {fwhm_valid, p_min[6:0]};// result + valid
        else                 led = 8'b0000_0001;             // idle
    end

endmodule
