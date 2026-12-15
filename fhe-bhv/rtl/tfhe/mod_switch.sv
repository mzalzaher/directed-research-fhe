// ------------------------------------------------------------
// Modulus Switch
// ------------------------------------------------------------
//
// Modulus switch, step 1 of the bootstrap: scales every value of an LWE
// ciphertext down from mod q to mod 2N, so that each one can be used as a
// power of X in the blind rotation. Both moduli are powers of two, so this
// keeps the top LOG_2N bits of each value and rounds with the first bit
// dropped.

module mod_switch
  import tfhe_pkg::*;
(
  input  coeff_t [LWE_N-1:0] a,           // mask, values mod q
  input  coeff_t             b,           // body, mod q
  output exp_t   [LWE_N-1:0] a_ms,        // mask, mod 2N
  output exp_t               b_ms         // body, mod 2N
);

  if (SHIFT < 1) begin
    $error("mod_switch: needs q > 2N (SHIFT >= 1)");
  end

  always_comb begin
    // for each coefficient of the mask
    for (int i = 0; i < LWE_N; i++) begin
      a_ms[i] = a[i][LOG_Q-1 -: LOG_2N] + exp_t'(a[i][SHIFT-1]);
    end

    b_ms = b[LOG_Q-1 -: LOG_2N] + exp_t'(b[SHIFT-1]);
  end

endmodule
