// spr_ref_calc.sv -- bit-exact math of the spr_top datapath (used by spr_ref_model).
//
// Mirrors, stage by stage:
//   bg_subtraction : dip[p] = (ref > cur) ? ref - cur : 0
//   roi_centroid   : num = sum p*dip (ACC_WIDTH wrap), den = sum dip (DEN_WIDTH wrap),
//                    p_min = den ? (num / den)[ADDR_WIDTH-1:0] : 0   (restoring divider = floor)
//   fwhm_calc      : half = (max+1) >> 1 (round up), left/right = first/last p with dip >= half,
//                    fwhm = right-left+1, center = (left+right) >> 1; all zero when max == 0
//   image_stream   : fwhm_valid = fwhm != 0 && left != 0 && right != IMAGE_WIDTH-1
//
// Pure static functions, no UVM dependency: the reference-model COMPONENT
// (spr_ref_model.sv) owns the memory and timing, this class owns the arithmetic.

class spr_ref_calc;

  static function spr_model_t compute(spr_line_t cur, spr_line_t refp);
    spr_model_t      m;
    int unsigned     dip [IMAGE_WIDTH];
    longint unsigned acc_mask;
    longint unsigned den_mask;
    bit              in_run;

    acc_mask = (64'd1 << ACC_WIDTH) - 1;
    den_mask = (64'd1 << DEN_WIDTH) - 1;
    m        = '{default: 0};
    in_run   = 0;

    // ---- stage 1 + centroid accumulation + max tracking ----
    for (int p = 0; p < IMAGE_WIDTH; p++) begin
      dip[p] = (refp[p] > cur[p]) ? (int'(refp[p]) - int'(cur[p])) : 0;
      m.num  = (m.num + 64'(p) * 64'(dip[p])) & acc_mask;
      m.den  = (m.den + 64'(dip[p]))          & den_mask;
      if (dip[p] > m.max_depth) m.max_depth = dip[p];
      if (dip[p] != 0)          m.dip_pixels++;
    end

    // ---- centroid divide ----
    if (m.den == 0) m.p_min = '0;
    else            m.p_min = ADDR_WIDTH'(m.num / m.den);

    // ---- FWHM two-pass ----
    if (m.max_depth == 0) begin
      m.half_max    = 0;
      m.found_left  = 0;
      m.left_edge   = 0;
      m.right_edge  = 0;
      m.fwhm        = '0;
      m.fwhm_center = '0;
    end
    else begin
      m.half_max = (m.max_depth + 1) >> 1;
      for (int p = 0; p < IMAGE_WIDTH; p++) begin
        if (dip[p] >= m.half_max) begin
          if (!m.found_left) begin
            m.left_edge  = p;
            m.found_left = 1;
          end
          m.right_edge = p;
          if (!in_run) begin
            m.segments++;
            in_run = 1;
          end
        end
        else begin
          in_run = 0;
        end
      end
      m.fwhm        = ADDR_WIDTH'(m.right_edge - m.left_edge + 1);
      m.fwhm_center = ADDR_WIDTH'((m.left_edge + m.right_edge) >> 1);
    end

    // ---- image_stream validity ----
    m.fwhm_valid = (m.fwhm != 0) && (m.left_edge != 0) && (m.right_edge != IMAGE_WIDTH - 1);
    return m;
  endfunction

  static function spr_fv_reason_e reason(spr_model_t m);
    if (m.max_depth == 0)                                          return FV_NO_DIP;
    if (m.left_edge == 0 && m.right_edge == IMAGE_WIDTH - 1)       return FV_BOTH_CLIP;
    if (m.left_edge == 0)                                          return FV_LEFT_CLIP;
    if (m.right_edge == IMAGE_WIDTH - 1)                           return FV_RIGHT_CLIP;
    return FV_VALID;
  endfunction

  static function string to_string(spr_model_t m);
    return $sformatf({"p_min=%0d fwhm=%0d fwhm_center=%0d fwhm_valid=%0d | ",
                      "num=%0d den=%0d max=%0d half=%0d left=%0d right=%0d segs=%0d dip_px=%0d"},
                     m.p_min, m.fwhm, m.fwhm_center, m.fwhm_valid,
                     m.num, m.den, m.max_depth, m.half_max, m.left_edge, m.right_edge,
                     m.segments, m.dip_pixels);
  endfunction

endclass
