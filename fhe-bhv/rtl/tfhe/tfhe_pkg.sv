// ------------------------------------------------------------
// TFHE Parameters
// ------------------------------------------------------------
//
// Parameters, types and small multiply functions of the TFHE hardware,
// copied from TINY in fhe-golden/tfhe/params.py. It is separate from
// fhe_pkg because TFHE uses q = 2^16, a power of two, so reduction mod q
// is free. EP_LANES can be set from the build command.

package tfhe_pkg;

  localparam int     LOG_Q  = 16;                 // q = 2^16
  localparam longint Q      = longint'(1) << LOG_Q;
  localparam int     N      = 16;                 // GLWE ring degree: Z_q[X] / (X^N + 1)
  localparam int     K      = 1;                  // GLWE dimension
  localparam int     LWE_N  = 8;                  // LWE dimension n (params.n)
  localparam int     P      = 2;                  // plaintext modulus
  localparam longint DELTA  = Q / (2 * P);        // one padding bit on top of the message

  // Test polynomial: message m owns coefficients m*BOX .. (m+1)*BOX - 1.
  // The blind rotation adds H (half a box) so that phase~ + H lands in the
  // middle of box m: modulus-switch noise below H still finds the right box.
  localparam int     BOX    = N / P;              // coefficients per message: 8
  localparam int     H      = BOX / 2;            // half a box: 4

  // Modulus switch q -> 2N: keep the top LOG_2N bits of a coefficient
  localparam int     LOG_2N = $clog2(2 * N);      // 5
  localparam int     SHIFT  = LOG_Q - LOG_2N;     // 11 low bits dropped (bit SHIFT-1 rounds)

  // Gadget decomposition: split a coefficient into LEVEL signed digits in
  // base 2^BASE_LOG. BASE_LOG * LEVEL = LOG_Q here, so it is exact.
  localparam int     PBS_BASE_LOG = 4;            // blind rotation (external product): base 16
  localparam int     PBS_LEVEL    = 4;            //   4 digits
  localparam int     KS_BASE_LOG  = 4;            // key switch: base 16
  localparam int     KS_LEVEL     = 4;            //   4 digits

  typedef logic [LOG_Q-1:0]  coeff_t;             // one value mod q
  typedef logic [LOG_2N-1:0] exp_t;               // one value mod 2N: an exponent of X
  typedef coeff_t [N-1:0]    poly_t;              // one polynomial, coefficient 0 at [0]

  // Sample extract: an LWE ciphertext under the extracted key (the K*N
  // coefficients of the GLWE key S in a row). The key switch takes it back
  // to dimension LWE_N.
  localparam int     BIG_N  = K * N;              // extracted LWE dimension: 16
  typedef coeff_t [BIG_N-1:0] big_mask_t;         // its mask a, a[0] at [0]

  // External product: one signed PBS digit (in [-8, 8) at TINY), and a
  // GLWE ciphertext (A, B) with K = 1 as one value.
  typedef logic signed [PBS_BASE_LOG-1:0] digit_t;
  typedef struct packed {
    poly_t A;                                     // mask polynomial
    poly_t B;                                     // body polynomial
  } glwe_t;

  // GGSW ciphertext: (K+1) * PBS_LEVEL GLWE rows, as in glwe.ggsw_encrypt.
  // Row r = c * PBS_LEVEL + l: c = 0 goes with the digits of A, c = 1 (= K)
  // with the digits of B; l = 0 is the most significant digit.
  localparam int     GGSW_ROWS = (K + 1) * PBS_LEVEL;   // 8
  typedef glwe_t [GGSW_ROWS-1:0] ggsw_t;          // row r at [r]

  // LWE ciphertext under the LWE key s (dimension LWE_N), as one value
  typedef coeff_t [LWE_N-1:0] lwe_mask_t;         // its mask a, a[0] at [0]
  typedef struct packed {
    lwe_mask_t a;                                 // mask
    coeff_t    b;                                 // body
  } lwe_t;

  // Key switching key: BIG_N * KS_LEVEL LWE ciphertexts under s, as in
  // lwe.ks_keygen. Row r = j * KS_LEVEL + l encrypts S_j * 2^(LOG_Q - (l+1)*KS_BASE_LOG),
  // S_j = bit j of the extracted key; l = 0 is the most significant digit.
  localparam int     KS_ROWS = BIG_N * KS_LEVEL;  // 64
  typedef lwe_t [KS_ROWS-1:0] ksk_t;              // row r at [r]
  typedef logic signed [KS_BASE_LOG-1:0] ks_digit_t;  // one signed KS digit, in [-8, 8) at TINY

  // ---- Clocked (folded) datapath: the *_seq modules ----
  //
  // external_product_seq handles EP_LANES digits of one GGSW row per clock
  // cycle, with 2 * N * EP_LANES multipliers (A and B). EP_LANES = 1: 32
  // multipliers, N = 16 is the fully parallel row. Must divide N.
  // Default 1; a build can set it with a define, e.g. Verilator
  // -DEP_LANES=4 or Vivado synth_design -verilog_define EP_LANES=4.
`ifdef EP_LANES
  localparam int     EP_LANES  = `EP_LANES;
`else
  localparam int     EP_LANES  = 1;
`endif
  localparam int     ROW_W     = $clog2(GGSW_ROWS);       // index of a GGSW row: 3 bits
  localparam int     KS_ROW_W  = $clog2(KS_ROWS);         // index of a key switching key row: 6 bits
  localparam int     BR_STEP_W = $clog2(LWE_N);           // index of a blind rotation step: 3 bits

  // digit * p mod q, as a small multiplier: the digit stays signed and
  // narrow (4 bits) and p is read as a positive 17-bit number, so the
  // tools see a 4 x 17 product, not 16 x 16. The low LOG_Q bits of the
  // exact product are d * p mod q.
  function automatic coeff_t mul_digit(digit_t d, coeff_t p);
    /* verilator lint_off UNUSEDSIGNAL */
    logic signed [PBS_BASE_LOG+LOG_Q:0] prod;    // exact product; only the low LOG_Q bits count
    /* verilator lint_on UNUSEDSIGNAL */
    prod = (PBS_BASE_LOG + LOG_Q + 1)'(d) * (PBS_BASE_LOG + LOG_Q + 1)'($signed({1'b0, p}));
    return coeff_t'(prod);
  endfunction

  function automatic coeff_t mul_ks_digit(ks_digit_t d, coeff_t p);
    /* verilator lint_off UNUSEDSIGNAL */
    logic signed [KS_BASE_LOG+LOG_Q:0] prod;    // exact product; only the low LOG_Q bits count
    /* verilator lint_on UNUSEDSIGNAL */
    prod = (KS_BASE_LOG + LOG_Q + 1)'(d) * (KS_BASE_LOG + LOG_Q + 1)'($signed({1'b0, p}));
    return coeff_t'(prod);
  endfunction

endpackage
