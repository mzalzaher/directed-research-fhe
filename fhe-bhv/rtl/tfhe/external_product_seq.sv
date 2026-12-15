// ------------------------------------------------------------
// External Product (Clocked)
// ------------------------------------------------------------
//
// The external product, clocked: multiplies an encrypted bit (a GGSW
// ciphertext from the bootstrapping key) by an encrypted polynomial (a
// GLWE ciphertext) and returns an encryption of their product, without the
// key. The input is split into small digits, and each digit polynomial is
// multiplied by its GGSW row, one row at a time and EP_LANES digits per
// clock cycle, so only 2 * N * EP_LANES multipliers are needed. The
// products are registered and summed in the next cycle, the key rows are
// asked for one row ahead through row_idx, and done comes 131 cycles after
// start at EP_LANES = 1.

module external_product_seq
  import tfhe_pkg::*;
(
  input  logic             clk,
  input  logic             rst,           // synchronous, active high
  input  logic             start,         // one-cycle pulse: begin
  input  poly_t            A,             // input GLWE of M: mask (K = 1)
  input  poly_t            B,             //                  body
  output logic [ROW_W-1:0] row_idx,       // GGSW row the key memory should show
  input  glwe_t            row,           // that row of GGSW(mu)
  output poly_t            A_out,         // output GLWE of mu * M: mask
  output poly_t            B_out,         //                        body
  output logic             done           // 1 when A_out, B_out are the result
);

  if (N % EP_LANES != 0) begin
    $error("external_product_seq: EP_LANES must divide N");
  end

  localparam int I_W    = $clog2(N);
  localparam int LAST_I = N - EP_LANES;   // first digit of the last cycle of a row
  localparam int DIGITS = GGSW_ROWS * N;  // digits per external product: 128

  typedef enum logic [2:0] {IDLE, LOAD, MAC, DRAIN, DONE} state_t;

  // Registers
  state_t           state;
  logic [ROW_W-1:0] r;                    // current GGSW row
  logic [ROW_W-1:0] fetch;                // GGSW row to load next, shown on row_idx
  logic [I_W-1:0]   i;                    // first digit of this cycle
  digit_t           dig [DIGITS];         // digits still to use: d_i of row r at [r * N + i] at the start
  poly_t            sh_a, sh_b;           // X^i * row_r.A, X^i * row_r.B
  poly_t            prod_a [EP_LANES];    // stage 1: lane j's products (wrapped ones not yet negated)
  poly_t            prod_b [EP_LANES];
  logic             prod_v;               // prod_a, prod_b hold products still to add
  poly_t            acc_a, acc_b;         // running sums

  // Datapath
  digit_t           dig_A [PBS_LEVEL][N]; // digits of A and B, from decompose_poly
  digit_t           dig_B [PBS_LEVEL][N];
  digit_t           d_lane [EP_LANES];    // this cycle's digits d_(i+j)
  (* use_dsp = "yes" *)
  poly_t            mul_a [EP_LANES];     // lane j, coefficient k: d_(i+j) * (X^j * sh)[k], up to sign
  (* use_dsp = "yes" *)
  poly_t            mul_b [EP_LANES];
  coeff_t           node_a [EP_LANES];    // adder tree over the lanes, one coefficient at a time
  coeff_t           node_b [EP_LANES];
  logic             node_neg [EP_LANES];  // the node holds minus the sum it stands for
  poly_t            mac_a, mac_b;         // accumulator + the registered products
  poly_t            rot_a, rot_b;         // sh rotated by EP_LANES places
  logic             last_i;               // last cycle of this row
  logic             last_r;               // last row

  decompose_poly dec_A (.poly_in(A), .digit_polys(dig_A));
  decompose_poly dec_B (.poly_in(B), .digit_polys(dig_B));

  always_comb begin
    last_i = (i == I_W'(LAST_I));
    last_r = (r == ROW_W'(GGSW_ROWS - 1));

    // key row: a register, no logic before the key memory
    row_idx = fetch;

    // d_(i+j) of row r: the front of the digit shift register
    for (int j = 0; j < EP_LANES; j++) begin
      d_lane[j] = dig[j];
    end

    // stage 1, multiply: lane j, coefficient k: d_(i+j) * (X^j * sh)[k].
    // A coefficient that wrapped past X^N (k < j) is subtracted in stage 2.
    for (int j = 0; j < EP_LANES; j++) begin
      for (int k = 0; k < N; k++) begin
        if (k >= j) begin
          mul_a[j][k] = mul_digit(d_lane[j], sh_a[k - j]);
          mul_b[j][k] = mul_digit(d_lane[j], sh_b[k - j]);
        end else begin
          mul_a[j][k] = mul_digit(d_lane[j], sh_a[k - j + N]);
          mul_b[j][k] = mul_digit(d_lane[j], sh_b[k - j + N]);
        end
      end
    end

    // stage 2, sum: for each coefficient k, an adder tree over the lanes,
    // then into the accumulator. Lane j's product counts negative when it
    // wrapped (k < j). Each node keeps that sign: two nodes of the same
    // sign are added, of different signs subtracted. The signs are
    // constants, so each node is a plain adder or subtractor.
    for (int k = 0; k < N; k++) begin
      for (int j = 0; j < EP_LANES; j++) begin
        node_a[j]   = prod_a[j][k];
        node_b[j]   = prod_b[j][k];
        node_neg[j] = (k < j);
      end
      for (int w = EP_LANES; w > 1; w = w / 2) begin
        for (int j = 0; j < w / 2; j++) begin
          if (node_neg[2 * j] == node_neg[2 * j + 1]) begin
            node_a[j] = node_a[2 * j] + node_a[2 * j + 1];
            node_b[j] = node_b[2 * j] + node_b[2 * j + 1];
          end else begin
            node_a[j] = node_a[2 * j] - node_a[2 * j + 1];
            node_b[j] = node_b[2 * j] - node_b[2 * j + 1];
          end
          node_neg[j] = node_neg[2 * j];
        end
      end
      if (node_neg[0]) begin
        mac_a[k] = acc_a[k] - node_a[0];
        mac_b[k] = acc_b[k] - node_b[0];
      end else begin
        mac_a[k] = acc_a[k] + node_a[0];
        mac_b[k] = acc_b[k] + node_b[0];
      end
    end

    // rotate sh by EP_LANES places: X^EP_LANES * sh
    for (int k = 0; k < N; k++) begin
      if (k >= EP_LANES) begin
        rot_a[k] = sh_a[k - EP_LANES];
        rot_b[k] = sh_b[k - EP_LANES];
      end else begin
        rot_a[k] = -sh_a[k - EP_LANES + N];
        rot_b[k] = -sh_b[k - EP_LANES + N];
      end
    end

    A_out = acc_a;
    B_out = acc_b;
    done  = (state == DONE);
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
      r      <= '0;
      fetch  <= '0;
      i      <= '0;
      prod_v <= 1'b0;
      acc_a  <= '0;
      acc_b  <= '0;
    end else begin
      // stage 2: add the products registered on the last edge
      prod_v <= (state == MAC);
      if (prod_v) begin
        acc_a <= mac_a;
        acc_b <= mac_b;
      end

      case (state)
        IDLE, DONE: begin
          if (start) begin
            // digits in row order: r = c * PBS_LEVEL + l (c = 0: A, c = 1: B)
            for (int l = 0; l < PBS_LEVEL; l++) begin
              for (int c = 0; c < N; c++) begin
                dig[l * N + c]               <= dig_A[l][c];
                dig[(PBS_LEVEL + l) * N + c] <= dig_B[l][c];
              end
            end
            acc_a <= '0;
            acc_b <= '0;
            r     <= '0;
            fetch <= '0;
            i     <= '0;
            state <= LOAD;
          end
        end
        LOAD: begin
          sh_a  <= row.A;                 // row 0
          sh_b  <= row.B;
          fetch <= fetch + 1'b1;
          state <= MAC;
        end
        MAC: begin
          // next digits to the front (the last EP_LANES places keep old values, never used)
          for (int p = 0; p < DIGITS - EP_LANES; p++) begin
            dig[p] <= dig[p + EP_LANES];
          end
          if (last_i) begin
            // row done: the next row (fetch = r + 1) is already on `row`
            sh_a  <= row.A;
            sh_b  <= row.B;
            fetch <= fetch + 1'b1;
            i     <= '0;
            r     <= r + 1'b1;
            if (last_r) state <= DRAIN;
          end else begin
            sh_a <= rot_a;
            sh_b <= rot_b;
            i    <= i + I_W'(EP_LANES);
          end
        end
        DRAIN:   state <= DONE;           // the last products are added on this edge
        default: state <= IDLE;
      endcase
    end
  end

endmodule
