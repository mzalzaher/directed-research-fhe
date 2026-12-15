// ------------------------------------------------------------
// BFV Top Level
// ------------------------------------------------------------
//
// The BFV system: encodes and encrypts two messages under the same public
// key, each with its own noise, and adds the two ciphertexts with ct_add,
// so the sum decrypts to the XOR of the two messages. There is no key
// generation or sampler in hardware: the keys and the noise come in as
// ports. It is combinational, so every output follows the inputs directly.

module top_level
  import fhe_pkg::*;
(
  input  poly_t pk_b,           // public key, first part  (b)
  input  poly_t pk_a,           // public key, second part (a)

  // first ciphertext
  input  poly_t message,        // plaintext m, only bit 0 of each coefficient is used
  input  poly_t u,              // binary ephemeral polynomial
  input  poly_t e1,             // small error for c0, already reduced mod q
  input  poly_t e2,             // small error for c1, already reduced mod q
  output poly_t c0,
  output poly_t c1,

  // second ciphertext: same key, fresh noise
  input  poly_t message_2,
  input  poly_t u_2,
  input  poly_t e1_2,
  input  poly_t e2_2,
  output poly_t c0_2,
  output poly_t c1_2,

  // homomorphic sum of the two
  output poly_t add_c0,
  output poly_t add_c1
);

  poly_t message_delta;         // Delta * m
  poly_t message_delta_2;       // Delta * m_2

  // first ciphertext
  encode u_encode (
    .message (message),
    .result  (message_delta)
  );

  encrypt u_encrypt (
    .message_delta (message_delta),
    .pk_b          (pk_b),
    .pk_a          (pk_a),
    .u             (u),
    .e1            (e1),
    .e2            (e2),
    .c0            (c0),
    .c1            (c1)
  );

  // second ciphertext
  encode u_encode_2 (
    .message (message_2),
    .result  (message_delta_2)
  );

  encrypt u_encrypt_2 (
    .message_delta (message_delta_2),
    .pk_b          (pk_b),
    .pk_a          (pk_a),
    .u             (u_2),
    .e1            (e1_2),
    .e2            (e2_2),
    .c0            (c0_2),
    .c1            (c1_2)
  );

  // homomorphic addition
  ct_add u_ct_add (
    .c0   (c0),
    .c1   (c1),
    .d0   (c0_2),
    .d1   (c1_2),
    .sum0 (add_c0),
    .sum1 (add_c1)
  );

endmodule
