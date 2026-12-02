// spr_frame.sv -- one line-profile stimulus (cur + ref, IMAGE_WIDTH pixels).
//
// The solver only picks a handful of shape knobs; post_randomize() renders
// the 2 x IMAGE_WIDTH pixel arrays (randomizing 2560 array elements directly
// would be slow and pointless).

class spr_frame extends uvm_object;
  `uvm_object_utils(spr_frame)

  localparam int W = IMAGE_WIDTH;

  rand spr_profile_e kind;
  rand int unsigned  center;    // dip centre (pixel)
  rand int unsigned  width;     // GAUSS/CLIP/DOUBLE/MAX: sigma;  SQUARE: full width
  rand int unsigned  depth;     // dip depth (codes)
  rand int unsigned  baseline;  // reference level at beam centre
  rand int unsigned  envelope;  // parabolic droop of ref towards the edges
  rand int unsigned  noise;     // +/- uniform noise on cur
  rand int unsigned  center2;   // DOUBLE_DIP second centre
  rand int unsigned  depth2;    // DOUBLE_DIP second depth

  spr_line_t cur;
  spr_line_t refp;
  string     src = "random";

  // ------------------------------------------------------------------
  constraint c_ranges {
    center   <  W;
    center2  <  W;
    width    inside {[1:W]};
    baseline inside {[1:PIX_MAX]};
    depth    inside {[1:PIX_MAX]};
    depth2   inside {[1:PIX_MAX]};
    depth    <= baseline;
    depth2   <= baseline;
    envelope <= baseline / 4;
    noise    <= depth / 8;
    noise    <= 32;
  }

  constraint c_dist {
    kind dist {PROF_GAUSS := 35, PROF_SQUARE := 10, PROF_FLAT := 3, PROF_BRIGHT := 3,
               PROF_LEFT_CLIP := 8, PROF_RIGHT_CLIP := 8, PROF_SINGLE_PIXEL := 6,
               PROF_DOUBLE_DIP := 8, PROF_FULL_WIDTH := 4, PROF_MAX_DEPTH := 8,
               PROF_RANDOM := 7};
    depth    dist {[1:63] :/ 15, [64:2047] :/ 45, [2048:PIX_MAX-1] :/ 30, PIX_MAX :/ 10};
    baseline dist {[1:2047] :/ 20, [2048:PIX_MAX-1] :/ 50, PIX_MAX :/ 30};
  }

  constraint c_shape {
    if (kind == PROF_GAUSS) {
      width  inside {[1 : W/16]};
      center inside {[W/8 : W-1-W/8]};
    }
    if (kind == PROF_SQUARE) {
      width  inside {[1 : W/2]};
      center >= (width/2) + 1;            // left edge >= 1
      center + (width/2) + 1 < W;         // right edge <= W-2
    }
    if (kind == PROF_LEFT_CLIP) {
      center inside {[0 : W/32]};
      width  inside {[4 : W/16]};
      width  >  2*center;                 // half-max crossing falls off pixel 0
    }
    if (kind == PROF_RIGHT_CLIP) {
      center inside {[W-1-W/32 : W-1]};
      width  inside {[4 : W/16]};
      width  >  2*(W-1-center);
    }
    if (kind == PROF_DOUBLE_DIP) {
      width   inside {[1 : W/64]};
      center  inside {[W/8 : W/2-1]};
      center2 inside {[W/2+1 : W-1-W/8]};
      center2 - center > 8*width;
    }
    if (kind == PROF_MAX_DEPTH) {
      depth    == PIX_MAX;
      baseline == PIX_MAX;
      envelope == 0;
      noise    == 0;
      width  inside {[1 : W/16]};
      center inside {[W/8 : W-1-W/8]};
    }
    if (kind inside {PROF_SQUARE, PROF_FLAT, PROF_BRIGHT, PROF_SINGLE_PIXEL, PROF_FULL_WIDTH})
      noise == 0;
  }

  function new(string name = "spr_frame");
    super.new(name);
  endfunction

  function void post_randomize();
    render();
  endfunction

  // ------------------------------------------------------------------
  static function spr_pix_t clamp(int v);
    if (v < 0)       return '0;
    if (v > PIX_MAX) return spr_pix_t'(PIX_MAX);
    return spr_pix_t'(v);
  endfunction

  static function int gauss(int p, int c, int sigma, int a);
    real z;
    z = real'(p - c) / real'(sigma);
    return $rtoi(real'(a) * $exp(-0.5 * z * z) + 0.5);
  endfunction

  // Render cur/refp from the knobs.
  function void render();
    real x;
    int  r, d, cv, lo, hi;
    for (int p = 0; p < W; p++) begin
      x  = (2.0 * p - (W - 1)) / real'(W - 1);              // -1 .. +1 across the line
      r  = int'(baseline) - $rtoi(real'(envelope) * x * x + 0.5);
      d  = 0;
      case (kind)
        PROF_GAUSS, PROF_LEFT_CLIP, PROF_RIGHT_CLIP, PROF_MAX_DEPTH:
          d = gauss(p, center, width, depth);
        PROF_DOUBLE_DIP:
          d = gauss(p, center, width, depth) + gauss(p, center2, width, depth2);
        PROF_SQUARE: begin
          lo = int'(center) - int'(width/2);
          hi = lo + int'(width) - 1;
          d  = (p >= lo && p <= hi) ? int'(depth) : 0;
        end
        PROF_SINGLE_PIXEL:
          d = (p == center) ? int'(depth) : 0;
        PROF_FULL_WIDTH: begin
          r = baseline;               // flat reference
          d = depth;
        end
        default: d = 0;
      endcase

      cv = r - d;
      if (noise > 0) cv += int'($urandom_range(0, 2*noise)) - int'(noise);

      case (kind)
        PROF_FLAT:   cv = r;
        PROF_BRIGHT: cv = r + int'($urandom_range(0, 64));
        PROF_RANDOM: begin
          r  = int'($urandom_range(0, PIX_MAX));
          cv = int'($urandom_range(0, PIX_MAX));
        end
        default: ;
      endcase

      refp[p] = clamp(r);
      cur[p]  = clamp(cv);
    end
  endfunction

  // Load pixel arrays directly (directed / file-driven frames).
  function void set_lines(spr_line_t c, spr_line_t r, string name = "directed");
    cur  = c;
    refp = r;
    src  = name;
  endfunction

  // 32-bit BRAM word for column p: [11:0]=cur, [27:16]=ref.
  // junk_pad=1 fills the unused bits [31:28],[15:12] with random data
  // (the DUT must ignore them).
  function bit [31:0] packed_word(int unsigned p, bit junk_pad = 0);
    bit [31:0] w;
    w = junk_pad ? $urandom : 32'h0;
    w[PIXEL_WIDTH-1:0]   = cur[p];
    w[16 +: PIXEL_WIDTH] = refp[p];
    return w;
  endfunction

  // Read a frame_to_hex.py style file: one hex value per line, '//' comment
  // lines allowed. Returns number of values read, -1 if the file can't open.
  static function int read_hex(string fname, output spr_line_t arr);
    int        fd, n, code;
    string     s;
    bit [31:0] v;
    arr = '{default: 0};
    n   = 0;
    fd  = $fopen(fname, "r");
    if (fd == 0) return -1;
    while (!$feof(fd) && n < W) begin
      code = $fgets(s, fd);
      if (code == 0) break;
      if ($sscanf(s, "%h", v) == 1) begin
        if (v > PIX_MAX)
          `uvm_warning("FRAME/HEX", $sformatf("%s line value 0x%0h exceeds %0d bits, truncated",
                                              fname, v, PIXEL_WIDTH))
        arr[n] = v[PIXEL_WIDTH-1:0];
        n++;
      end
    end
    $fclose(fd);
    return n;
  endfunction

  function string convert2string();
    return $sformatf("%s kind=%s center=%0d width=%0d depth=%0d base=%0d env=%0d noise=%0d c2=%0d d2=%0d",
                     src, kind.name(), center, width, depth, baseline, envelope, noise, center2, depth2);
  endfunction

endclass
