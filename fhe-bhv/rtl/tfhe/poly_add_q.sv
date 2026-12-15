// ------------------------------------------------------------
// Polynomial Addition mod 2^16
// ------------------------------------------------------------
//
// Adds two polynomials coefficient by coefficient, mod q = 2^16. Because q
// is a power of two, a plain 16-bit adder already reduces mod q by
// dropping the carry, so no compare or correction is needed.

module poly_add_q
  import tfhe_pkg::*;
(
  input  poly_t x,                        // coefficients mod q
  input  poly_t y,
  output poly_t sum                       // x + y mod q
);

  always_comb begin
    for (int j = 0; j < N; j++) begin
      sum[j] = x[j] + y[j];               // 16 bits: wraps mod 2^16
    end
  end

endmodule
