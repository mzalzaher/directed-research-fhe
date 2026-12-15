// ------------------------------------------------------------
// Key Switch (Clocked)
// ------------------------------------------------------------
//
// Key switch, step 4 of the bootstrap, clocked: turns the LWE ciphertext
// under the extracted key (dimension 16) back into one under the original
// key s (dimension 8), with the same message. Every mask entry is split
// into digits, and each digit times its row of the key switching key is
// subtracted from (0, b_in), one key row per clock cycle with 9
// multipliers. The rows are read one cycle ahead through ksk_idx, the
// products are subtracted a cycle later, and done comes 66 cycles after
// start.

module keyswitch_seq
  import tfhe_pkg::*;
(
  input  logic                clk,
  input  logic                rst,        // synchronous, active high
  input  logic                start,      // one-cycle pulse: begin
  input  big_mask_t           a_in,       // mask under the extracted key, dimension BIG_N
  input  coeff_t              b_in,       // body
  output logic [KS_ROW_W-1:0] ksk_idx,    // key switching key row to show
  input  lwe_t                ksk_row,    // that row
  output lwe_mask_t           a_out,      // mask under s, dimension LWE_N
  output coeff_t              b_out,      // body
  output logic                done        // 1 when a_out, b_out are the result
);

  if (KS_BASE_LOG * KS_LEVEL > LOG_Q) begin
    $error("keyswitch_seq: KS_BASE_LOG * KS_LEVEL must be <= LOG_Q");
  end

  typedef enum logic [1:0] {IDLE, RUN, DRAIN, DONE} state_t;

  // Registers
  state_t              state;
  logic [KS_ROW_W-1:0] t;                 // current key row (the one in row_r)
  logic [KS_ROW_W-1:0] fetch;             // key row to read next: t + 1 in RUN, 0 otherwise
  lwe_t                row_r;             // key row t, read one cycle earlier
  ks_digit_t           dig [KS_ROWS];     // digits still to use: row t's at [0]
  lwe_mask_t           prod_a;            // d * row.a of the last cycle
  coeff_t              prod_b;            // d * row.b of the last cycle
  logic                prod_v;            // prod_a, prod_b hold products still to subtract
  lwe_mask_t           a_acc;             // running mask, starts at 0
  coeff_t              b_acc;             // running body, starts at b_in

  // Datapath
  ks_digit_t           digits [BIG_N-1:0][KS_LEVEL];   // from decompose, [j][0] most significant
  ks_digit_t           d;                 // the digit of row t
  (* use_dsp = "yes" *)
  lwe_mask_t           mul_a;             // d * row.a, mod q
  (* use_dsp = "yes" *)
  coeff_t              mul_b;             // d * row.b, mod q
  lwe_mask_t           a_next;            // a_acc - prod_a
  coeff_t              b_next;            // b_acc - prod_b

  decompose #(.BASE_LOG(KS_BASE_LOG), .LEVELS(KS_LEVEL)) dec [BIG_N-1:0] (
    .x      (a_in),
    .digits (digits)
  );

  always_comb begin
    // the digit of row t: the front of the shift register
    d = dig[0];

    // stage 1: d * row, mod q
    for (int i = 0; i < LWE_N; i++) begin
      mul_a[i] = mul_ks_digit(d, row_r.a[i]);
    end
    mul_b = mul_ks_digit(d, row_r.b);

    // stage 2: subtract last cycle's products, mod q
    for (int i = 0; i < LWE_N; i++) begin
      a_next[i] = a_acc[i] - prod_a[i];
    end
    b_next = b_acc - prod_b;

    ksk_idx = fetch;
    a_out   = a_acc;
    b_out   = b_acc;
    done    = (state == DONE);
  end

  // stage 1 registers: no reset (prod_v says when they count), so that
  // they can be the DSP48's product register
  always_ff @(posedge clk) begin
    prod_a <= mul_a;
    prod_b <= mul_b;
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      state  <= IDLE;
      t      <= '0;
      fetch  <= '0;
      prod_v <= 1'b0;
      a_acc  <= '0;
      b_acc  <= '0;
    end else begin
      // stage 2: subtract the products registered on the last edge
      prod_v <= (state == RUN);
      if (prod_v) begin
        a_acc <= a_next;
        b_acc <= b_next;
      end

      case (state)
        IDLE, DONE: begin
          if (start) begin
            for (int j = 0; j < BIG_N; j++) begin
              for (int l = 0; l < KS_LEVEL; l++) begin
                dig[j * KS_LEVEL + l] <= digits[j][l];
              end
            end
            a_acc <= '0;
            b_acc <= b_in;
            row_r <= ksk_row;             // row 0 (fetch is 0 here)
            t     <= '0;
            fetch <= KS_ROW_W'(1);
            state <= RUN;
          end
        end
        RUN: begin
          // next digit to the front (the last place keeps its old value, never used)
          for (int r = 0; r < KS_ROWS - 1; r++) begin
            dig[r] <= dig[r + 1];
          end
          row_r <= ksk_row;               // row t + 1
          t     <= t + 1'b1;
          fetch <= fetch + 1'b1;
          if (t == KS_ROW_W'(KS_ROWS - 1)) begin
            fetch <= '0;                  // row 0 ready for the next start
            state <= DRAIN;
          end
        end
        DRAIN:   state <= DONE;           // the last products are subtracted on this edge
        default: state <= IDLE;
      endcase
    end
  end

endmodule
