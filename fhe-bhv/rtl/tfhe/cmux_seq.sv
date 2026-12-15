// ------------------------------------------------------------
// CMux (Clocked)
// ------------------------------------------------------------
//
// One blind-rotation step, clocked: computes ACC + GGSW(s_i) times (X^e *
// ACC - ACC), which is X^e * ACC when the encrypted key bit s_i is 1 and
// ACC when it is 0, without learning s_i. The difference is registered
// first, then the clocked external product runs on it, and the final
// addition is combinational; done pulses 132 cycles after start at
// EP_LANES = 1.

module cmux_seq
  import tfhe_pkg::*;
(
  input  logic             clk,
  input  logic             rst,           // synchronous, active high
  input  logic             start,         // one-cycle pulse: begin
  input  poly_t            A,             // ACC before this step: mask (K = 1)
  input  poly_t            B,             //                       body
  input  exp_t             e,             // shift a~_i, in [0, 2N)
  output logic [ROW_W-1:0] row_idx,       // GGSW row the key memory should show
  input  glwe_t            row,           // that row of GGSW(s_i)
  output poly_t            A_out,         // ACC after this step: mask
  output poly_t            B_out,         //                      body
  output logic             done           // one-cycle pulse: A_out, B_out are the result
);

  typedef enum logic [1:0] {IDLE, DIFF, RUN} state_t;

  // Registers
  state_t state;
  poly_t  diff_a_r, diff_b_r;             // rotated - ACC

  // Datapath
  poly_t  rot_A, rot_B;                   // 1. ACC shifted by e places
  poly_t  diff_A, diff_B;                 //    shifted minus ACC
  poly_t  prod_A, prod_B;                 // 2. diff if s_i = 1, zero if s_i = 0
  logic   ep_start, ep_done;

  monomial_mul rotate_A (.poly_in(A), .e(e), .poly_out(rot_A));
  monomial_mul rotate_B (.poly_in(B), .e(e), .poly_out(rot_B));

  poly_sub_q sub_A (.x(rot_A), .y(A), .diff(diff_A));
  poly_sub_q sub_B (.x(rot_B), .y(B), .diff(diff_B));

  external_product_seq ep (.clk(clk), .rst(rst), .start(ep_start), .A(diff_a_r), .B(diff_b_r),
                           .row_idx(row_idx), .row(row), .A_out(prod_A), .B_out(prod_B),
                           .done(ep_done));

  // 3. ACC + prod
  poly_add_q add_A (.x(A), .y(prod_A), .sum(A_out));
  poly_add_q add_B (.x(B), .y(prod_B), .sum(B_out));

  always_comb begin
    ep_start = (state == DIFF);
    done     = (state == RUN) && ep_done;
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      state <= IDLE;
    end else begin
      case (state)
        IDLE: begin
          if (start) begin
            diff_a_r <= diff_A;
            diff_b_r <= diff_B;
            state    <= DIFF;
          end
        end
        DIFF:    state <= RUN;
        RUN:     if (ep_done) state <= IDLE;
        default: state <= IDLE;
      endcase
    end
  end

endmodule
