// ------------------------------------------------------------
// BFV Parameters
// ------------------------------------------------------------
//
// Parameters and types of the BFV hardware, copied from fhe-
// golden/params.py: the ring degree N, the prime modulus Q, the plaintext
// modulus T, the scaling factor DELTA, and the coefficient and polynomial
// types every BFV module uses.

package fhe_pkg;

  localparam int     N     = 4;       // Polynomial ring: Z_q[x] / (x^N + 1), N a power of 2
  localparam longint Q     = 40961;   // Ciphertext modulus: prime, Q = 1 (mod 2N) for N <= 4096
  localparam longint T     = 2;       // Plaintext modulus

  localparam longint DELTA = Q / T;   // Compile-time constant, no divider built (floor: Q is odd)

  // Q < 2^16, so one coefficient fits in 16 bits
  localparam int COEFF_W = $clog2(Q);

  typedef logic   [COEFF_W-1:0] coeff_t;
  typedef coeff_t [N-1:0]       poly_t;

endpackage
