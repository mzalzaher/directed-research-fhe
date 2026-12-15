// ------------------------------------------------------------
// Modular Addition
// ------------------------------------------------------------
//
// Adds two coefficients mod q. Both inputs are below q, so the sum is
// below 2q and one conditional subtraction of q brings it back into range;
// the sum is kept one bit wider so that it cannot overflow.

module mod_add
  import fhe_pkg::*;
(
  input  coeff_t a,
  input  coeff_t b,
  output coeff_t out
);

logic [COEFF_W:0] temp;

always_comb begin
    temp = {1'b0, a} + {1'b0, b};

    if (temp >= (COEFF_W+1)'(Q)) begin
        temp = temp - (COEFF_W+1)'(Q);
    end

    out = temp[COEFF_W-1:0];
end

endmodule
