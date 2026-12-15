// ------------------------------------------------------------
// Polynomial Subtraction mod 2^16
// ------------------------------------------------------------
//
// Subtracts two polynomials coefficient by coefficient, mod q = 2^16.
// Because q is a power of two, a plain 16-bit subtractor already reduces
// mod q by dropping the borrow, so no compare or correction is needed.

module poly_sub_q
  import tfhe_pkg::*;
(
  input  poly_t x,                        // coefficients mod q
  input  poly_t y,
  output poly_t diff                      // x - y mod q
);

  always_comb begin
    for (int j = 0; j < N; j++) begin
      diff[j] = x[j] - y[j];              // 16 bits: wraps mod 2^16
    end
  end

endmodule
