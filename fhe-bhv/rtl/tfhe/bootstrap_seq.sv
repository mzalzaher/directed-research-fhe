// ------------------------------------------------------------
// Programmable Bootstrap (Clocked)
// ------------------------------------------------------------
//
// The programmable bootstrap: takes an LWE encryption of m and returns a
// fresh LWE encryption of f(m) under the same key, where f is set by the
// test polynomial v. It runs the four steps in order, mod_switch,
// blind_rotate_seq, sample_extract and keyswitch_seq, with both keys read
// from memories outside the module through bsk_idx / bsk_row and ksk_idx /
// ksk_row. busy is high while it runs, and done comes 1133 cycles after
// start at EP_LANES = 1.

module bootstrap_seq
  import tfhe_pkg::*;
(
  input  logic                       clk,
  input  logic                       rst,       // synchronous, active high
  input  logic                       start,     // one-cycle pulse: begin a bootstrap
  input  lwe_mask_t                  a_in,      // input LWE under s: mask
  input  coeff_t                     b_in,      //                    body
  input  poly_t                      v,         // test polynomial, v[j] = Delta * f(j / BOX)
  output logic [BR_STEP_W+ROW_W-1:0] bsk_idx,   // bootstrapping key row to show
  input  glwe_t                      bsk_row,   // that row
  output logic [KS_ROW_W-1:0]        ksk_idx,   // key switching key row to show
  input  lwe_t                       ksk_row,   // that row
  output lwe_mask_t                  a_out,     // output LWE under s: mask
  output coeff_t                     b_out,     //                     body
  output logic                       busy,      // 1 while a bootstrap runs (start is ignored)
  output logic                       done       // 1 when a_out, b_out are the result
);

  typedef enum logic [1:0] {IDLE, BR, KS, DONE} state_t;

  // Registers
  state_t           state;
  exp_t [LWE_N-1:0] a_ms_r;               // mod-switched input, held for the blind rotation
  exp_t             b_ms_r;

  // Datapath
  logic             accept;               // start, taken
  exp_t [LWE_N-1:0] a_ms;                 // 1. mod switch
  exp_t             b_ms;
  logic             br_done;              // 2. blind rotation
  poly_t            acc_a, acc_b;
  big_mask_t        ex_a;                 // 3. sample extract, LWE under S
  coeff_t           ex_b;
  logic             ks_start, ks_done;    // 4. key switch

  mod_switch ms (.a(a_in), .b(b_in), .a_ms(a_ms), .b_ms(b_ms));

  blind_rotate_seq br (.clk(clk), .rst(rst), .start(accept), .a_ms(a_ms_r), .b_ms(b_ms_r),
                       .v(v), .bsk_idx(bsk_idx), .bsk_row(bsk_row), .A_out(acc_a),
                       .B_out(acc_b), .done(br_done));

  sample_extract se (.A(acc_a), .B(acc_b), .a(ex_a), .b(ex_b));

  keyswitch_seq ks (.clk(clk), .rst(rst), .start(ks_start), .a_in(ex_a), .b_in(ex_b),
                    .ksk_idx(ksk_idx), .ksk_row(ksk_row), .a_out(a_out), .b_out(b_out),
                    .done(ks_done));

  always_comb begin
    accept   = start && (state == IDLE || state == DONE);
    ks_start = (state == BR) && br_done;
    busy     = (state == BR || state == KS);
    done     = (state == DONE);
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      state  <= IDLE;
      a_ms_r <= '0;
      b_ms_r <= '0;
    end else begin
      case (state)
        IDLE, DONE: begin
          if (accept) begin
            a_ms_r <= a_ms;
            b_ms_r <= b_ms;
            state  <= BR;
          end
        end
        BR:      if (br_done) state <= KS;
        KS:      if (ks_done) state <= DONE;
        default: state <= IDLE;
      endcase
    end
  end

endmodule
