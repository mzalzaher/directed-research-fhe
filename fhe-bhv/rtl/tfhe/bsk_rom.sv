// ------------------------------------------------------------
// Bootstrapping Key ROM
// ------------------------------------------------------------
//
// The bootstrapping key as a ROM: returns one GGSW row (a GLWE ciphertext)
// for a row number, with no clock. It is filled from
// data/tfhe/input/br_bsk_a.hex and br_bsk_b.hex when the design is built, so the
// key is part of the FPGA image; DATA_DIR says where the files are.

module bsk_rom
  import tfhe_pkg::*;
#(
  parameter string DATA_DIR = "data/tfhe/input/"
)(
  input  logic [BR_STEP_W+ROW_W-1:0] idx,   // row i * GGSW_ROWS + r
  output glwe_t                      row    // that GGSW row: (A, B)
);

  localparam int ROWS = LWE_N * GGSW_ROWS;

  coeff_t mem_a [ROWS * N];
  coeff_t mem_b [ROWS * N];

  initial begin
    $readmemh({DATA_DIR, "br_bsk_a.hex"}, mem_a);
    $readmemh({DATA_DIR, "br_bsk_b.hex"}, mem_b);
  end

  always_comb begin
    for (int j = 0; j < N; j++) begin
      row.A[j] = mem_a[int'(idx) * N + j];
      row.B[j] = mem_b[int'(idx) * N + j];
    end
  end

endmodule
