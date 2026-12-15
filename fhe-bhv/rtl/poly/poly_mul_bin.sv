// ------------------------------------------------------------
// Polynomial Multiplication by a Binary Polynomial
// ------------------------------------------------------------
//
// Multiplies a polynomial by a polynomial with 0/1 coefficients in Z_q[x]
// / (x^N + 1), without multipliers: each product term is either a
// coefficient of a or zero, so every output coefficient is a chain of
// mod_add and mod_sub stages, subtracting the terms that wrap past x^N =
// -1. Used for b*u and a*u in encrypt and for c1*s in decrypt.

module poly_mul_bin
  import fhe_pkg::*;
(
  input  poly_t a,
  input  poly_t u,
  output poly_t out
);

  coeff_t acc  [N][N+1] /* verilator split_var */;
  coeff_t step [N][N]   /* verilator split_var */;

  for (genvar k = 0; k < N; k++) begin    // one chain per output coefficient out[k] (N chains, in parallel)

    assign acc[k][0] = '0;

    for (genvar j = 0; j < N; j++) begin  // one stage per u[j] (N stages in a row)

      if (j <= k) begin
        mod_add u_mod_add (
          .a   (acc[k][j]),
          .b   (a[k - j]),
          .out (step[k][j])
        );
      end else begin                      // wrapped: x^N = -1
        mod_sub u_mod_sub (
          .a   (acc[k][j]),
          .b   (a[k - j + N]),
          .out (step[k][j])
        );
      end

      always_comb begin
        if (u[j] != '0)
          acc[k][j+1] = step[k][j];    // u[j] = 1: take the new total (term added or subtracted)
        else
          acc[k][j+1] = acc[k][j];     // u[j] = 0: skip, pass the old total through
      end

    end

    assign out[k] = acc[k][N];

  end

endmodule
