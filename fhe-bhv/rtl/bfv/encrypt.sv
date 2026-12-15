// ------------------------------------------------------------
// Encrypt
// ------------------------------------------------------------
//
// Public-key encryption of an encoded message: c0 is b*u plus e1 plus the
// encoded message, and c1 is a*u plus e2, built from poly_mul_bin and
// poly_add. The ephemeral u and the errors e1, e2 come in as ports, made
// by Python, since there is no random sampler in hardware.

module encrypt
  import fhe_pkg::*;
(
  input  poly_t message_delta, // encoded message Delta*m (output of encode)
  input  poly_t pk_b,          // public key, first part  (b)
  input  poly_t pk_a,          // public key, second part (a)
  input  poly_t u,             // binary ephemeral polynomial
  input  poly_t e1,            // small error for c0, already reduced mod q
  input  poly_t e2,            // small error for c1, already reduced mod q
  output poly_t c0,
  output poly_t c1
);

  poly_t bu;                    // b * u
  poly_t au;                    // a * u
  poly_t bu_e1;                 // b * u + e1

  // u is binary, so both products need no multipliers
  poly_mul_bin u_mul_bu (.a(pk_b), .u(u), .out(bu));
  poly_mul_bin u_mul_au (.a(pk_a), .u(u), .out(au));

  // c0 = b*u + e1 + Delta*m
  poly_add u_add_e1 (.a(bu),    .b(e1),            .out(bu_e1));
  poly_add u_add_m  (.a(bu_e1), .b(message_delta), .out(c0));

  // c1 = a*u + e2
  poly_add u_add_e2 (.a(au),    .b(e2),            .out(c1));

endmodule
