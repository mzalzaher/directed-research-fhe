// ------------------------------------------------------------
// Modular Subtraction
// ------------------------------------------------------------
//
// Subtracts two coefficients mod q. The difference is computed one bit
// wider, and when the borrow bit shows it went negative, q is added back
// once.

module mod_sub
  import fhe_pkg::*;
(
  input  coeff_t a,
  input  coeff_t b,
  output coeff_t out
);

logic [COEFF_W:0] temp;

always_comb begin
    temp = {1'b0, a} - {1'b0, b};

    if (temp[COEFF_W]) begin
        temp = temp + (COEFF_W+1)'(Q);
    end

    out = temp[COEFF_W-1:0];
end

endmodule
