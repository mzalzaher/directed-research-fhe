// ------------------------------------------------------------
// Encode
// ------------------------------------------------------------
//
// Encodes a message for encryption: each message bit becomes 0 or Delta,
// so with t = 2 it is one mux per coefficient and no multiplier. The build
// stops with an error for any other t.

module encode
  import fhe_pkg::*;
(
  input  poly_t message,      // only bit 0 of each coefficient is used
  output poly_t result
);

  // this circuit assumes one message bit per  t=2
  if (T != 2) 
    $error("encode.sv only supports t = 2");

  // m is 0 or 1: output Delta if the bit is 1, else 0
  for (genvar i = 0; i < N; i++) 
    assign result[i] = message[i][0] ? coeff_t'(DELTA) : '0;

endmodule
