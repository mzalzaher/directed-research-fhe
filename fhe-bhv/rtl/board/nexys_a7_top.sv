// ------------------------------------------------------------
// Nexys A7 Synthesis Top Level
// ------------------------------------------------------------
//
// Top level for synthesis and place and route on the Nexys A7 (Artix-7
// XC7A100T): the clocked bootstrap and its two key ROMs, clocked by the
// 100 MHz oscillator, with no switches, buttons or LEDs. After reset it
// runs bootstraps back to back, the first on Python's chain input and each
// next one on the previous output, so its input is a register that
// synthesis cannot fold away. done pulses after every bootstrap and result
// is the XOR of all output bits, so all of the logic is kept with only two
// output pins. DATA_DIR says where the .hex files are.

module nexys_a7_top
  import tfhe_pkg::*;
#(
  parameter string DATA_DIR = "data/tfhe/input/"
)(
  input  logic CLK100MHZ,                 // 100 MHz oscillator
  input  logic CPU_RESETN,                // reset, 0 = reset
  output logic done,                      // a bootstrap has finished
  output logic result                     // XOR of the output LWE's bits
);

  // ---- constants: the chain's first input and the identity test polynomial ----
  coeff_t mem_ch_a [LWE_N];               // bs_ch_in_*.hex: the chain's input
  coeff_t mem_ch_b [1];
  coeff_t mem_v    [2 * N];               // bs_v.hex: identity, then NOT; identity is used

  initial begin
    $readmemh({DATA_DIR, "bs_ch_in_a.hex"}, mem_ch_a);
    $readmemh({DATA_DIR, "bs_ch_in_b.hex"}, mem_ch_b);
    $readmemh({DATA_DIR, "bs_v.hex"},    mem_v);
  end

  logic clk;

  // Registers
  logic [1:0] rst_sync;                   // reset, synchronized
  logic       first;                      // the next bootstrap is the first after reset

  // Datapath
  logic       rst;
  logic       start;
  lwe_mask_t  a_in, a_out;
  coeff_t     b_in, b_out;
  poly_t      v;
  logic [BR_STEP_W+ROW_W-1:0] bsk_idx;
  glwe_t      bsk_row;
  logic [KS_ROW_W-1:0] ksk_idx;
  lwe_t       ksk_row;
  logic       busy;

  bootstrap_seq bs (.clk(clk), .rst(rst), .start(start), .a_in(a_in), .b_in(b_in), .v(v),
                    .bsk_idx(bsk_idx), .bsk_row(bsk_row), .ksk_idx(ksk_idx),
                    .ksk_row(ksk_row), .a_out(a_out), .b_out(b_out), .busy(busy),
                    .done(done));

  bsk_rom #(.DATA_DIR(DATA_DIR)) bsk_mem (.idx(bsk_idx), .row(bsk_row));
  ksk_rom #(.DATA_DIR(DATA_DIR)) ksk_mem (.idx(ksk_idx), .row(ksk_row));

  always_comb begin
    clk   = CLK100MHZ;
    rst   = rst_sync[1];
    start = !rst && !busy;                // accepted in IDLE and DONE: back to back

    // the first input from Python, then the previous output
    for (int i = 0; i < LWE_N; i++) a_in[i] = first ? mem_ch_a[i] : a_out[i];
    b_in = first ? mem_ch_b[0] : b_out;

    for (int j = 0; j < N; j++) v[j] = mem_v[j];

    result = ^{a_out, b_out};
  end

  always_ff @(posedge clk) begin
    rst_sync <= {rst_sync[0], !CPU_RESETN};
    if (rst)        first <= 1'b1;
    else if (start) first <= 1'b0;
  end

endmodule
