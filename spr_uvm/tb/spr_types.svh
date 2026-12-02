// spr_types.svh -- shared typedefs and analysis-imp declarations.
// Included inside spr_tb_pkg.

typedef bit [PIXEL_WIDTH-1:0] spr_pix_t;
typedef spr_pix_t             spr_line_t [IMAGE_WIDTH];

// Output of the bit-exact reference model (plus debug/coverage fields).
typedef struct {
  bit [ADDR_WIDTH-1:0] p_min;
  bit [ADDR_WIDTH-1:0] fwhm;
  bit [ADDR_WIDTH-1:0] fwhm_center;
  bit                  fwhm_valid;
  longint unsigned     num;          // sum p*dip  (ACC_WIDTH wrap applied)
  longint unsigned     den;          // sum dip    (DEN_WIDTH wrap applied)
  int unsigned         max_depth;
  int unsigned         half_max;
  int unsigned         left_edge;
  int unsigned         right_edge;
  bit                  found_left;
  int unsigned         dip_pixels;   // pixels with dip > 0
  int unsigned         segments;     // contiguous runs with dip >= half_max
} spr_model_t;

// Why fwhm_valid came out the way it did
typedef enum {FV_VALID, FV_NO_DIP, FV_LEFT_CLIP, FV_RIGHT_CLIP, FV_BOTH_CLIP} spr_fv_reason_e;

// Control-agent operations
typedef enum {SPR_RD_START, SPR_RD_RESET, SPR_RD_IDLE} spr_rd_op_e;

// Events published by the control monitor
typedef enum {
  SPR_EVT_START_PRESS,    // start_btn 0->1
  SPR_EVT_START_RELEASE,  // start_btn 1->0 (width = cycles held)
  SPR_EVT_FRAME_START,    // busy 0->1  (DUT accepted a start)
  SPR_EVT_FRAME_DONE,     // frame_done pulse, results attached
  SPR_EVT_RESET_ASSERT,   // rst_n 1->0
  SPR_EVT_RESET_RELEASE   // rst_n 0->1
} spr_evt_e;

// Stimulus profile shapes
typedef enum {
  PROF_GAUSS,        // interior gaussian dip on an illumination envelope
  PROF_SQUARE,       // rectangular dip, exact edges
  PROF_FLAT,         // cur == ref everywhere (no dip, den = 0)
  PROF_BRIGHT,       // cur >= ref everywhere (diff path only, no dip)
  PROF_LEFT_CLIP,    // dip runs off pixel 0       -> fwhm_valid = 0
  PROF_RIGHT_CLIP,   // dip runs off pixel W-1     -> fwhm_valid = 0
  PROF_SINGLE_PIXEL, // one-pixel dip
  PROF_DOUBLE_DIP,   // two separated dips (fwhm spans both by design)
  PROF_FULL_WIDTH,   // every pixel dips by the same depth
  PROF_MAX_DEPTH,    // dip reaches full scale (ref=4095, cur=0 at centre)
  PROF_RANDOM        // independent random cur/ref per pixel
} spr_profile_e;

`uvm_analysis_imp_decl(_wr)
`uvm_analysis_imp_decl(_rd)
`uvm_analysis_imp_decl(_frame)
