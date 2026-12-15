// ------------------------------------------------------------
// Multiplication by a Power of X
// ------------------------------------------------------------
//
// Multiplies a polynomial by X^e, e in [0, 2N): the coefficients move up
// by e places, and those pushed past the top come back at the bottom with
// their sign flipped, since X^N = -1; if e is N or more, every coefficient
// is flipped once more. It uses only multiplexers and negations, no
// multipliers.

module monomial_mul
  import tfhe_pkg::*;
(
  input  poly_t poly_in,                  // coefficients mod q
  input  exp_t  e,                        // exponent mod 2N (from mod_switch)
  output poly_t poly_out                  // X^e * poly_in mod (X^N + 1, q)
);

  localparam int LOG_N = LOG_2N - 1;

  if ((1 << LOG_N) != N) begin
    $error("monomial_mul: N must be a power of two");
  end

  logic [LOG_N-1:0] r;        // rotate by r = e mod N
  logic             flip;     // e >= N: X^e = -X^r, negate everything
  logic [LOG_N-1:0] src;      // which input coefficient lands at output j
  logic             wrapped;  // it went past X^(N-1) and came back at the bottom
  logic             negate;   // flip its sign?

  always_comb begin
    r    = e[LOG_N-1:0];  // how many places to shift
    flip = e[LOG_N];      // determine whether we put a minus sign.

    for (int j = 0; j < N; j++) begin
      // output j comes from input (j - r) mod N; cycle back
      src = LOG_N'(j) - r;

      // check whether we wrapped around for the coefficients
      wrapped = (LOG_N'(j) < r);

      // each wrap flips the sign, and e >= N (flip) flips it once more (XOR)
      negate = wrapped ^ flip;

      if (negate)
        poly_out[j] = -poly_in[src];   // -x mod 2^LOG_Q: two's complement
      else
        poly_out[j] =  poly_in[src];
    end
  end

endmodule
