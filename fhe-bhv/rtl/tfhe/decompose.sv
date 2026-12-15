// ------------------------------------------------------------
// Signed Digit Decomposition
// ------------------------------------------------------------
//
// Splits one coefficient into LEVELS small signed digits in base
// 2^BASE_LOG, each between -B/2 and B/2 - 1, whose weighted sum gives the
// coefficient back (after rounding away any low bits the digits do not
// cover). It works BASE_LOG bits at a time from the bottom, turning a
// piece of half the base or more into a negative digit and carrying 1 up.
// Used by the external product and, with its own base, by the key switch.

module decompose
  import tfhe_pkg::*;
#(
  parameter int BASE_LOG = PBS_BASE_LOG,  // log2 of the base B
  parameter int LEVELS   = PBS_LEVEL      // number of digits
)(
  input  coeff_t                    x,                // value mod q
  output logic signed [BASE_LOG-1:0] digits [LEVELS]  // digits[0] most significant
);

  localparam int TOTAL       = BASE_LOG * LEVELS;      // bits kept
  localparam int ROUND_SHIFT = LOG_Q - TOTAL;          // low bits dropped by rounding
  localparam int B           = 1 << BASE_LOG;          // the base: 16
  localparam int HALF        = B / 2;                  // 8: digits must be below this

  if (TOTAL > LOG_Q) begin
    $error("decompose: BASE_LOG * LEVELS must be <= LOG_Q");
  end

  logic [LOG_Q:0]      x_ext;   // x with an extra 0 below bit 0 (see step 1)
  logic [TOTAL-1:0]    x_r;     // x rounded to its top TOTAL bits; at TINY just x
  logic [BASE_LOG-1:0] chunk;   // the next BASE_LOG bits of x_r (4 bits at TINY)
  int                  raw;     // chunk + carry from the digit below: 0 .. B
  logic                carry;   // 1 if the digit below was made negative

  always_comb begin
    // 1. Round: keep the top TOTAL bits and add the first dropped bit.
    //    At TINY nothing is dropped (TOTAL = 16) and x_r = x. The extra 0
    //    in x_ext is that "first dropped bit" when nothing is dropped.
    x_ext = {x, 1'b0};
    x_r   = x_ext[LOG_Q -: TOTAL] + TOTAL'(x_ext[ROUND_SHIFT]);

    // 2. Cut x_r into digits, lowest first (digit LEVELS-1 is x_r[3:0] at TINY)
    carry = 1'b0;
    for (int l = LEVELS - 1; l >= 0; l--) begin
      // next 4 bits + carry from below
      chunk = x_r[(LEVELS - 1 - l) * BASE_LOG +: BASE_LOG]; // x_r[3:0], x_r[7:4]...
      raw   = int'(chunk) + int'(carry);

      if (raw >= HALF) begin
        // 8 .. 16 is too big: subtract 16 and carry 1.
        digits[l] = BASE_LOG'(raw - B);
        carry     = 1'b1;
      end else begin
        // 0 .. 7 is fine as it is
        digits[l] = BASE_LOG'(raw);
        carry     = 1'b0;
      end
    end
    // the carry out of digit 0 is a multiple of q, so it is dropped
  end

endmodule
