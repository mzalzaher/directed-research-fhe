// ------------------------------------------------------------
// Key Switching Key ROM
// ------------------------------------------------------------
//
// The key switching key as a ROM: returns one row (an LWE ciphertext under
// s) for a row number, with no clock. It is filled from
// data/tfhe/input/ks_ksk_a.hex and ks_ksk_b.hex when the design is built;
// DATA_DIR says where the files are.

module ksk_rom
  import tfhe_pkg::*;
#(
  parameter string DATA_DIR = "data/tfhe/input/"
)(
  input  logic [KS_ROW_W-1:0] idx,          // row j * KS_LEVEL + l
  output lwe_t                row           // that row: (a, b)
);

  coeff_t mem_a [KS_ROWS * LWE_N];
  coeff_t mem_b [KS_ROWS];

  initial begin
    $readmemh({DATA_DIR, "ks_ksk_a.hex"}, mem_a);
    $readmemh({DATA_DIR, "ks_ksk_b.hex"}, mem_b);
  end

  always_comb begin
    for (int i = 0; i < LWE_N; i++) begin
      row.a[i] = mem_a[int'(idx) * LWE_N + i];
    end
    row.b = mem_b[int'(idx)];
  end

endmodule
