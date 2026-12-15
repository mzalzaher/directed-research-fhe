// ------------------------------------------------------------
// Decode
// ------------------------------------------------------------
//
// Decodes v = c0 + c1*s back to the message bits. A coefficient near half
// of q decodes to 1, and one near 0 or near q decodes to 0, so with t = 2
// each coefficient takes only two comparisons against constants and no
// divider, rounding the same way as fhe-golden/encoding.py.

module decode
  import fhe_pkg::*;
(
  input  poly_t v,            // c0 + c1*s, each coefficient in [0, q)
  output poly_t message       // bit 0 of each coefficient, other bits 0
);

  // this circuit assumes one message bit per coefficient, t = 2
  if (T != 2)
    $error("decode.sv only supports t = 2");

  localparam coeff_t DEC_LO = coeff_t'((Q + 3) / 4);       // ceil(q/4)
  localparam coeff_t DEC_HI = coeff_t'((3 * Q + 3) / 4);   // ceil(3q/4)

  for (genvar i = 0; i < N; i++)
    assign message[i] = coeff_t'(v[i] >= DEC_LO && v[i] < DEC_HI);

endmodule
