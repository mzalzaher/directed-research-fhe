// ------------------------------------------------------------
// Sample Extract
// ------------------------------------------------------------
//
// Sample extract, step 3 of the bootstrap: turns coefficient 0 of the
// message inside a GLWE ciphertext into an ordinary LWE ciphertext. The
// body is B[0], and the mask is A[0] followed by the other coefficients of
// A in reverse order and negated, which turns the polynomial product with
// the key into a plain dot product. It is only wiring and negation, and
// the key itself is never used.

module sample_extract
  import tfhe_pkg::*;
(
  input  poly_t     A,                    // GLWE mask polynomial (K = 1)
  // only B[0] is used: the other coefficients belong to M_1 .. M_{N-1}
  /* verilator lint_off UNUSEDSIGNAL */
  input  poly_t     B,                    // GLWE body polynomial
  /* verilator lint_on UNUSEDSIGNAL */
  output big_mask_t a,                    // LWE mask, dimension BIG_N = N
  output coeff_t    b                     // LWE body
);

  if (K != 1) begin
    $error("sample_extract: written for K = 1 (one mask polynomial)");
  end

  always_comb begin
    // key bit S_0 meets A_0 with a plus sign
    a[0] = A[0];

    // key bit S_j meets A_{N-j}, which wrapped past X^N: minus sign
    for (int j = 1; j < N; j++) begin
      a[j] = -A[N - j];                   // -x mod 2^LOG_Q: two's complement
    end

    // the body's constant coefficient
    b = B[0];
  end

endmodule
