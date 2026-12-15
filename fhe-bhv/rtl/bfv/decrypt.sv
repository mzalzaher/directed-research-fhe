// ------------------------------------------------------------
// Decrypt
// ------------------------------------------------------------
//
// Decrypts a BFV ciphertext: computes v = c0 + c1*s, with poly_mul_bin
// since the secret key s is binary, and decodes v to the message. v is an
// output too, as Python's decrypt returns it, so a testbench can measure
// the noise.

module decrypt
  import fhe_pkg::*;
(
  input  poly_t c0,
  input  poly_t c1,
  input  poly_t sk,            // binary secret key s
  output poly_t v,             // c0 + c1*s
  output poly_t message        // decode(v)
);

  poly_t c1s;                  // c1 * s

  poly_mul_bin u_mul_c1s (.a(c1), .u(sk), .out(c1s));

  poly_add u_add_v (.a(c0), .b(c1s), .out(v));

  decode u_decode (.v(v), .message(message));

endmodule
