// ------------------------------------------------------------
// Blind Rotation (Clocked)
// ------------------------------------------------------------
//
// Blind rotation, step 2 of the bootstrap: starts the accumulator as the
// test polynomial rotated by the mod-switched body, then runs one clocked
// CMux (cmux_seq) per LWE key bit, which rotates it further by a~_i only
// where the encrypted key bit is 1. At the end, coefficient 0 of the
// accumulator holds Delta * f(m). The bootstrapping key is read one GGSW
// row at a time from a memory through bsk_idx and bsk_row; done comes 1066
// cycles after start at EP_LANES = 1.

module blind_rotate_seq
  import tfhe_pkg::*;
(
  input  logic                       clk,
  input  logic                       rst,       // synchronous, active high
  input  logic                       start,     // one-cycle pulse: begin
  input  exp_t [LWE_N-1:0]           a_ms,      // mod-switched mask a~_i, in [0, 2N)
  input  exp_t                       b_ms,      // mod-switched body b~
  input  poly_t                      v,         // test polynomial, v[j] = Delta * f(j / BOX)
  output logic [BR_STEP_W+ROW_W-1:0] bsk_idx,   // bootstrapping key row to show
  input  glwe_t                      bsk_row,   // that row: GGSW row r of bsk[step]
  output poly_t                      A_out,     // ACC: mask (K = 1)
  output poly_t                      B_out,     //      body
  output logic                       done       // 1 when A_out, B_out are the result
);

  typedef enum logic [2:0] {IDLE, INIT, GO, WAIT, DONE} state_t;

  // Registers
  state_t               state;
  logic [BR_STEP_W-1:0] step;               // which CMux step (i)
  exp_t                 e_r;                // a~_step, the shift of this step
  poly_t                acc_a, acc_b;       // the accumulator ACC = (A, B)

  // Datapath
  exp_t                 init_e;             // -(b~ + H) mod 2N
  poly_t                v_rot;              // X^-(b~ + H) * v
  exp_t                 e_next;             // a~_(step+1)
  logic                 last_step;
  logic                 cm_start, cm_done;
  logic [ROW_W-1:0]     cm_row_idx;         // GGSW row the CMux wants
  poly_t                cm_a, cm_b;         // ACC after this step

  monomial_mul rotate_v (.poly_in(v), .e(init_e), .poly_out(v_rot));

  cmux_seq cm (.clk(clk), .rst(rst), .start(cm_start), .A(acc_a), .B(acc_b), .e(e_r),
               .row_idx(cm_row_idx), .row(bsk_row), .A_out(cm_a), .B_out(cm_b),
               .done(cm_done));

  always_comb begin
    // -(b~ + H) in LOG_2N bits: the wrap mod 2N is free
    init_e    = -(b_ms + exp_t'(H));
    last_step = (step == BR_STEP_W'(LWE_N - 1));

    // a~_(step+1): a mux over the LWE_N shifts (constant indices)
    e_next = '0;
    for (int i = 0; i < LWE_N - 1; i++) begin
      if (step == BR_STEP_W'(i)) e_next = a_ms[i + 1];
    end

    cm_start = (state == GO);
    bsk_idx  = {step, cm_row_idx};

    A_out = acc_a;
    B_out = acc_b;
    done  = (state == DONE);
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      state <= IDLE;
      step  <= '0;
      e_r   <= '0;
      acc_a <= '0;
      acc_b <= '0;
    end else begin
      case (state)
        IDLE, DONE: begin
          if (start) state <= INIT;
        end
        INIT: begin
          acc_a <= '0;                      // trivial GLWE: A = 0
          acc_b <= v_rot;                   //               B = X^-(b~ + H) * v
          step  <= '0;
          e_r   <= a_ms[0];
          state <= GO;
        end
        GO: state <= WAIT;
        WAIT: begin
          if (cm_done) begin
            acc_a <= cm_a;
            acc_b <= cm_b;
            if (last_step) begin
              state <= DONE;
            end else begin
              step  <= step + 1'b1;
              e_r   <= e_next;
              state <= GO;
            end
          end
        end
        default: state <= IDLE;
      endcase
    end
  end

endmodule
