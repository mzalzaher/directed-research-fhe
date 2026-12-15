// ------------------------------------------------------------
// Testbench: top_level, driven from data/
// ------------------------------------------------------------
//
// Reads the two messages, the public key and the noise that
// data/gen_data.py wrote to data/input/, drives them into top_level and
// checks all three ciphertexts against what Python got, in data/golden/:
//
//     c0, c1          golden/c0.hex,     c1.hex      (encrypt message)
//     c0_2, c1_2      golden/c0_2.hex,   c1_2.hex    (encrypt message_2)
//     add_c0, add_c1  golden/add_c0.hex, add_c1.hex  (ct_add of the two)
//
// One coefficient per line, coefficient 0 first. The path is relative to
// where the simulator runs (fhe-bhv/ for scripts/sim.sh).
//
// Then encode on its own (a second instance), encode(m) = Delta * m:
// all zeros -> 0, all ones -> Delta (20480), and every plaintext
// polynomial (t^N of them: 16 for t = 2, N = 4).

module tb_top_level
  import fhe_pkg::*;
;

  localparam string DATA_DIR = "data/";

  poly_t pk_b, pk_a;
  poly_t message,   u,   e1,   e2,   c0,   c1;
  poly_t message_2, u_2, e1_2, e2_2, c0_2, c1_2;
  poly_t add_c0, add_c1;

  // what Python got
  poly_t exp_c0, exp_c1, exp_c0_2, exp_c1_2, exp_add_c0, exp_add_c1;

  // encode alone, for the exhaustive check at the end
  poly_t enc_m, enc_out;
  encode enc (.message(enc_m), .result(enc_out));

  int errors = 0;

  top_level dut (
    .pk_b      (pk_b),
    .pk_a      (pk_a),
    .message   (message),
    .u         (u),
    .e1        (e1),
    .e2        (e2),
    .c0        (c0),
    .c1        (c1),
    .message_2 (message_2),
    .u_2       (u_2),
    .e1_2      (e1_2),
    .e2_2      (e2_2),
    .c0_2      (c0_2),
    .c1_2      (c1_2),
    .add_c0    (add_c0),
    .add_c1    (add_c1)
  );

  // Read one polynomial from DATA_DIR/<name>.hex; stop if the file is missing
  task automatic load(input string name, output poly_t p);
    coeff_t mem [N];
    string  path;
    int     fd;
    path = {DATA_DIR, name, ".hex"};
    fd = $fopen(path, "r");
    if (fd == 0)
      $fatal(1, "tb_top_level: cannot open %s; run python data/gen_data.py", path);
    $fclose(fd);
    $readmemh(path, mem);
    for (int i = 0; i < N; i++) p[i] = mem[i];
  endtask

  // Print and compare one ciphertext against Python's
  task automatic compare(input string name, input poly_t got0, input poly_t got1,
                         input poly_t want0, input poly_t want1);
    $display("%s:", name);
    for (int i = 0; i < N; i++) begin
      $display("  coeff %0d: %0d, %0d (expected %0d, %0d)",
               i, got0[i], got1[i], want0[i], want1[i]);
      if (got0[i] != want0[i]) errors++;
      if (got1[i] != want1[i]) errors++;
    end
  endtask

  // encode: compare every coefficient with Delta * m
  task automatic check_encode();
    #1;
    for (int i = 0; i < N; i++) begin
      if (enc_out[i] != coeff_t'(DELTA * longint'(enc_m[i]))) begin
        errors++;
        $display("FAIL encode: coefficient %0d, m = %0d -> got %0d, expected %0d",
                 i, enc_m[i], enc_out[i], DELTA * longint'(enc_m[i]));
      end
    end
  endtask

  initial begin
    load("input/pk_b",      pk_b);
    load("input/pk_a",      pk_a);
    load("input/message",   message);
    load("input/u",         u);
    load("input/e1",        e1);
    load("input/e2",        e2);
    load("input/message_2", message_2);
    load("input/u_2",       u_2);
    load("input/e1_2",      e1_2);
    load("input/e2_2",      e2_2);
    load("golden/c0",        exp_c0);
    load("golden/c1",        exp_c1);
    load("golden/c0_2",      exp_c0_2);
    load("golden/c1_2",      exp_c1_2);
    load("golden/add_c0",    exp_add_c0);
    load("golden/add_c1",    exp_add_c1);
    #1;

    compare("(c0, c1)",         c0,     c1,     exp_c0,     exp_c1);
    compare("(c0_2, c1_2)",     c0_2,   c1_2,   exp_c0_2,   exp_c1_2);
    compare("(add_c0, add_c1)", add_c0, add_c1, exp_add_c0, exp_add_c1);

    // encode on its own: the two hand-checked cases, then every plaintext
    // (coefficient i is digit i of p in base t)
    enc_m = {N{coeff_t'(0)}};
    check_encode();
    enc_m = {N{coeff_t'(1)}};
    check_encode();
    for (longint p = 0; p < T ** N; p++) begin
      longint rest = p;
      for (int i = 0; i < N; i++) begin
        enc_m[i] = coeff_t'(rest % T);
        rest = rest / T;
      end
      check_encode();
    end
    $display("encode: all %0d plaintexts", T ** N);

    if (errors == 0) $display("PASS tb_top_level");
    else             $fatal(1, "FAIL tb_top_level: %0d errors", errors);

    $finish;
  end

endmodule
