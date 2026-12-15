// ------------------------------------------------------------
// Testbench: repeated homomorphic addition until decryption fails
// ------------------------------------------------------------
//
// The hardware version of the Python experiment
// (fhe-golden/experiments.py, run_addition_test):
//
//     level 1:  ct_L = (c0, c1)
//     level L:  ct_L = ct_{L-1} + (c0, c1)        (ct_add)
//
// so ct_L holds L copies of the same ciphertext and should decrypt to
// L * m mod t. At every level the testbench decrypts ct_L (decrypt) and
// measures the noise |v - Delta * expected| per coefficient. The noise
// grows with every addition; the run stops at the first level that
// decrypts wrong.
//
// Self-checking against Python: data/gen_data.py runs the same loop on
// the same ciphertext and writes the level where it fails to
// data/golden/add_fail_level.hex. The hardware must fail at exactly that level.
//
// Inputs from data/input/: message, sk. From data/golden/: c0, c1 (the
// ciphertext Python made, the starting point here), add_fail_level.
// Paths are relative to fhe-bhv/ (where scripts/sim.sh runs).

module tb_add_until_fail
  import fhe_pkg::*;
;

  localparam string DATA_DIR   = "data/";
  localparam int    MAX_LEVELS = 100000;    // same cap as MAX_ADD_LEVELS in gen_data.py

  // Print every level up to this one, then every PRINT_EVERY levels
  localparam int    PRINT_FIRST = 5;
  localparam int    PRINT_EVERY = 100;

  poly_t base0, base1;          // the ciphertext that gets added each level
  poly_t acc0, acc1;            // ct_L, the running sum
  poly_t next0, next1;          // ct_L + base = ct_{L+1}
  poly_t sk, m;
  poly_t v, dec;                // decrypt(ct_L)

  // ct_{L+1} = ct_L + base
  ct_add u_ct_add (
    .c0   (acc0),
    .c1   (acc1),
    .d0   (base0),
    .d1   (base1),
    .sum0 (next0),
    .sum1 (next1)
  );

  decrypt u_dec (.c0(acc0), .c1(acc1), .sk(sk), .v(v), .message(dec));

  task automatic load(input string name, output poly_t p);
    coeff_t mem [N];
    string  path;
    int     fd;
    path = {DATA_DIR, name, ".hex"};
    fd = $fopen(path, "r");
    if (fd == 0)
      $fatal(1, "tb_add_until_fail: cannot open %s; run python data/gen_data.py", path);
    $fclose(fd);
    $readmemh(path, mem);
    for (int i = 0; i < N; i++) p[i] = mem[i];
  endtask

  // Signed noise v - Delta * expected, centered into (-q/2, q/2]
  function automatic longint noise_of(coeff_t v_i, coeff_t exp_i);
    longint n = (longint'(v_i) - DELTA * longint'(exp_i) + Q) % Q;
    if (n > Q / 2) n = n - Q;
    return n;
  endfunction

  // One line per level, like the Python experiment
  function automatic string fmt(input int level, input poly_t expected);
    string line;
    longint worst = 0;
    line = $sformatf("level %0d | expected", level);
    for (int i = 0; i < N; i++) line = {line, $sformatf(" %0d", expected[i])};
    line = {line, " | decrypted"};
    for (int i = 0; i < N; i++) line = {line, $sformatf(" %0d", dec[i])};
    line = {line, " | noise"};
    for (int i = 0; i < N; i++) begin
      longint n = noise_of(v[i], expected[i]);
      line = {line, $sformatf(" %0d", n)};
      if (n < 0) n = -n;
      if (n > worst) worst = n;
    end
    return $sformatf("%s | max %0d", line, worst);
  endfunction

  initial begin
    coeff_t fail_mem [1];
    int     python_fail;
    int     hw_fail = 0;
    poly_t  expected;
    string  line, last_line = "";

    load("golden/c0",     base0);
    load("golden/c1",     base1);
    load("input/message", m);
    load("input/sk",      sk);
    $readmemh({DATA_DIR, "golden/add_fail_level.hex"}, fail_mem);
    python_fail = int'(fail_mem[0]);

    $display("Repeated homomorphic addition of (c0, c1), message =%s, decode limit q/4 = %0d",
             $sformatf(" %0d %0d %0d %0d", m[0], m[1], m[2], m[3]), Q / 4);

    // level 1: ct_1 = (c0, c1)
    acc0 = base0;
    acc1 = base1;

    for (int level = 1; level <= MAX_LEVELS; level++) begin
      #1;   // let ct_add and decrypt settle on ct_L

      for (int i = 0; i < N; i++)
        expected[i] = coeff_t'((longint'(level) * longint'(m[i])) % T);

      line = fmt(level, expected);

      if (dec != expected) begin
        hw_fail = level;
        // the last good level, unless it was just printed
        if (level > 1 && !(level - 1 <= PRINT_FIRST || (level - 1) % PRINT_EVERY == 0))
          $display("%s", last_line);
        $display("%s   <-- DECRYPTION FAILED", line);
        break;
      end

      if (level <= PRINT_FIRST || level % PRINT_EVERY == 0)
        $display("%s", line);

      last_line = line;

      // ct_{L+1} = ct_L + (c0, c1)
      acc0 = next0;
      acc1 = next1;
    end

    if (hw_fail == 0)
      $display("no failure within %0d levels", MAX_LEVELS);
    else
      $display("hardware: first failure at level %0d", hw_fail);
    $display("python:   first failure at level %0d (data/golden/add_fail_level.hex)", python_fail);

    if (hw_fail == python_fail) $display("PASS tb_add_until_fail");
    else $fatal(1, "FAIL tb_add_until_fail: hardware fails at %0d, Python at %0d",
                hw_fail, python_fail);

    $finish;
  end

endmodule
