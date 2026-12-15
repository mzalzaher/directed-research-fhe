// ------------------------------------------------------------
// Homomorphic Addition
// ------------------------------------------------------------
//
// Homomorphic addition of two BFV ciphertexts: the first parts are added
// together and the second parts together, with two poly_add. The result
// decrypts to the sum of the two messages mod t (their XOR for t = 2),
// with the two noises added, so every addition makes the ciphertext
// noisier. Mirrors operations.ciphertext_add in fhe-golden.

module ct_add
  import fhe_pkg::*;
(
  input  poly_t c0,             // first ciphertext (c0, c1), coefficients in [0, q)
  input  poly_t c1,
  input  poly_t d0,             // second ciphertext (d0, d1), coefficients in [0, q)
  input  poly_t d1,
  output poly_t sum0,           // c0 + d0
  output poly_t sum1            // c1 + d1
);

  poly_add u_add0 (.a(c0), .b(d0), .out(sum0));
  poly_add u_add1 (.a(c1), .b(d1), .out(sum1));

endmodule
