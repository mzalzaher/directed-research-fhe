// ------------------------------------------------------------
// Polynomial Digit Decomposition
// ------------------------------------------------------------
//
// Splits every coefficient of a polynomial into digits, with one decompose
// per coefficient, and regroups them by level, so digit polynomial l holds
// digit l of every coefficient. These digit polynomials are what the
// external product multiplies by the key rows.

module decompose_poly
  import tfhe_pkg::*;
#(
  parameter int BASE_LOG = PBS_BASE_LOG,  // log2 of the base B
  parameter int LEVELS   = PBS_LEVEL      // number of digits
)(
  input  poly_t                      poly_in,                   // coefficients mod q
  output logic signed [BASE_LOG-1:0] digit_polys [LEVELS][N]    // [l][j]: digit l of coefficient j
);

  // digits of coefficient j, from its own decompose
  logic signed [BASE_LOG-1:0] coeff_digits [N-1:0][LEVELS];

  // an array of N decompose instances: dec[j] gets poly_in[j]
  decompose #(.BASE_LOG(BASE_LOG), .LEVELS(LEVELS)) dec [N-1:0] (
    .x      (poly_in),
    .digits (coeff_digits)
  );

  always_comb begin
    // regroup: by level first, then by coefficient
    for (int l = 0; l < LEVELS; l++) begin
      for (int j = 0; j < N; j++) begin
        digit_polys[l][j] = coeff_digits[j][l];
      end
    end
  end

endmodule
