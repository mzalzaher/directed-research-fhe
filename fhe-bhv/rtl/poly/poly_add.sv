// ------------------------------------------------------------
// Polynomial Addition
// ------------------------------------------------------------
//
// Adds two polynomials mod q, coefficient by coefficient, with one mod_add
// per coefficient.

module poly_add
  import fhe_pkg::*;
(
  input  poly_t a,              // first polynomial, coefficients in [0, q)
  input  poly_t b,              // second polynomial, coefficients in [0, q)
  output poly_t out             // a + b, coefficients in [0, q)
);

  // one mod_add per coefficient
  for (genvar i = 0; i < N; i++) begin 
    mod_add u_mod_add (
      .a   (a[i]),
      .b   (b[i]),
      .out (out[i])
    );
  end

endmodule
