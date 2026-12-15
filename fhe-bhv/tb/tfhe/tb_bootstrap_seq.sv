// ------------------------------------------------------------
// Testbench: the clocked programmable bootstrap (bootstrap_seq)
// ------------------------------------------------------------
//
// Bootstraps NUM_BS inputs (m = 0 and 1, f = identity and NOT, some with
// extra noise) and checks each output against Python bit for bit, that it
// decrypts to f(m), and that done comes after exactly LATENCY cycles. Then
// a chain of NUM_CHAIN bootstraps, each on the previous output; a reset
// mid-run; and the board wrapper nexys_a7_top running the same chain.
// Inputs and keys come from data/tfhe/input/, Python's results from
// data/tfhe/golden/.

module tb_bootstrap_seq
  import tfhe_pkg::*;
;

  localparam string IN_DIR    = "data/tfhe/input/";    // keys and inputs
  localparam string GOLD_DIR  = "data/tfhe/golden/";   // Python's results
  localparam int    NUM_BS    = 10;             // same as len(BS_CASES) in gen_tfhe_data.py
  localparam int    NUM_CHAIN = 4;              // same as BS_CHAIN in gen_tfhe_data.py
  localparam int    BR_EDGES  = 2 + LWE_N * (5 + GGSW_ROWS * N / EP_LANES);
  localparam int    LATENCY   = BR_EDGES + KS_ROWS + 3;   // edges from start to done (bootstrap_seq.sv)

  logic              clk = 1'b0;
  logic              rst;
  logic              start;
  lwe_mask_t         a_in;
  coeff_t            b_in;
  poly_t             v;
  logic [BR_STEP_W+ROW_W-1:0] bsk_idx;
  glwe_t             bsk_row;
  logic [KS_ROW_W-1:0] ksk_idx;
  lwe_t              ksk_row;
  lwe_mask_t         a_out;
  coeff_t            b_out;
  logic              busy;
  logic              done;

  bootstrap_seq dut (.clk(clk), .rst(rst), .start(start), .a_in(a_in), .b_in(b_in), .v(v),
                     .bsk_idx(bsk_idx), .bsk_row(bsk_row), .ksk_idx(ksk_idx),
                     .ksk_row(ksk_row), .a_out(a_out), .b_out(b_out), .busy(busy),
                     .done(done));

  bsk_rom #(.DATA_DIR(IN_DIR)) bsk_mem (.idx(bsk_idx), .row(bsk_row));
  ksk_rom #(.DATA_DIR(IN_DIR)) ksk_mem (.idx(ksk_idx), .row(ksk_row));

  // The synthesis wrapper, with its own bootstrap and key ROMs (part 4)
  logic board_resetn = 1'b0;
  logic board_done;
  logic board_result;
  nexys_a7_top #(.DATA_DIR(IN_DIR)) board (.CLK100MHZ(clk), .CPU_RESETN(board_resetn),
                                             .done(board_done), .result(board_result));

  always #5 clk = ~clk;

  int errors = 0;

  function automatic string mask_str(lwe_mask_t x);
    string str = "[";
    for (int i = 0; i < LWE_N; i++) begin
      str = {str, $sformatf("%0d", x[i])};
      if (i < LWE_N - 1) str = {str, ", "};
    end
    return {str, "]"};
  endfunction

  task automatic fail(string msg);
    errors++;
    if (errors <= 20) $display("FAIL: %s", msg);
  endtask

  function automatic void check_file(string path);
    int fd = $fopen(path, "r");
    if (fd == 0)
      $fatal(1, "tb_bootstrap_seq: cannot open %s; run python data/tfhe/gen_tfhe_data.py", path);
    $fclose(fd);
  endfunction

  logic [0:0] mem_s     [LWE_N];
  coeff_t     mem_v     [2 * N];
  logic [0:0] mem_m     [NUM_BS];
  logic [0:0] mem_f     [NUM_BS];
  logic [0:0] mem_fm    [NUM_BS];
  coeff_t     mem_in_a  [NUM_BS * LWE_N];
  coeff_t     mem_in_b  [NUM_BS];
  coeff_t     mem_out_a [NUM_BS * LWE_N];
  coeff_t     mem_out_b [NUM_BS];
  coeff_t     mem_ch_a  [(NUM_CHAIN + 1) * LWE_N];
  coeff_t     mem_ch_b  [NUM_CHAIN + 1];

  logic [LWE_N-1:0] s;                          // LWE key

  // Decrypt under s: noise = (b - <a, s>) - Delta * m, centered; m = round(phase / Delta) mod 2p
  task automatic decrypt(lwe_mask_t a, coeff_t b, output longint m, output longint noise);
    longint ph = longint'(b);
    for (int i = 0; i < LWE_N; i++) ph -= longint'(a[i]) * longint'(s[i]);
    ph    = ((ph % Q) + Q) % Q;
    m     = ((ph + DELTA / 2) / DELTA) % (2 * P);
    noise = ph - DELTA * m;
    if (noise >= Q / 2) noise -= Q;
  endtask

  task automatic set_v(int f);
    for (int j = 0; j < N; j++) v[j] = mem_v[f * N + j];
  endtask

  // One bootstrap of (a, b): pulse start, wait LATENCY edges, check done on
  // each. scramble: change a_in, b_in after the start edge and pulse start
  // again at edge 5 (both must be ignored).
  task automatic run(string label, lwe_mask_t a, coeff_t b, bit scramble);
    a_in  = a;
    b_in  = b;
    start = 1'b1;
    for (int cyc = 1; cyc <= LATENCY; cyc++) begin
      @(posedge clk);
      #1;
      start = (scramble && cyc == 5);
      if (scramble) begin
        a_in = lwe_mask_t'({$urandom, $urandom, $urandom, $urandom});
        b_in = coeff_t'($urandom);
      end
      if (done !== (cyc == LATENCY))
        fail($sformatf("%s edge %0d: done = %b, expected %b", label, cyc, done, cyc == LATENCY));
      if (busy !== (cyc < LATENCY))
        fail($sformatf("%s edge %0d: busy = %b, expected %b", label, cyc, busy, cyc < LATENCY));
    end
    start = 1'b0;
  endtask

  // (b) bit-exact against Python, (c) decrypts to f(m); one line per case
  task automatic check_out(string label, lwe_mask_t want_a, coeff_t want_b, longint want_m);
    longint m, noise;
    if (a_out !== want_a || b_out !== want_b) begin
      fail({label, ": output differs from Python"});
      if (errors <= 20) begin
        $display("      got      a = %s, b = %0d", mask_str(a_out), b_out);
        $display("      expected a = %s, b = %0d", mask_str(want_a), want_b);
      end
    end
    decrypt(a_out, b_out, m, noise);
    if (m != want_m) fail($sformatf("%s: decrypts to %0d, expected %0d", label, m, want_m));
    $display("   %s  out = (%s, %0d)  %s, decrypts to %0d (noise %0d)", label, mask_str(a_out),
             b_out, (a_out === want_a && b_out === want_b) ? "== Python" : "MISMATCH", m, noise);
  endtask

  // Part 4: wait for the wrapper's done; return the number of clock edges
  task automatic board_wait_done(output int cycles);
    cycles = 0;
    do begin
      @(posedge clk);
      #1;
      cycles++;
    end while (board_done !== 1'b1 && cycles < 2 * LATENCY);
  endtask

  // Part 4: compare the wrapper's output with Python's link t of the chain
  task automatic board_check_link(int t, int cycles, int want_cycles);
    lwe_mask_t want_a;
    coeff_t    want_b;
    logic      want_result;
    for (int i = 0; i < LWE_N; i++) want_a[i] = mem_ch_a[t * LWE_N + i];
    want_b      = mem_ch_b[t];
    want_result = ^{want_a, want_b};
    if (board_done !== 1'b1)
      fail($sformatf("board link %0d: no done within %0d cycles", t, 2 * LATENCY));
    if (cycles != want_cycles)
      fail($sformatf("board link %0d: done after %0d cycles, expected %0d", t, cycles, want_cycles));
    if (board.a_out !== want_a || board.b_out !== want_b)
      fail($sformatf("board link %0d: output differs from Python", t));
    if (board_result !== want_result)
      fail($sformatf("board link %0d: result = %b, expected %b", t, board_result, want_result));
    $display("   board link %0d: done after %0d cycles, b = %h (Python %h), result %b",
             t, cycles, board.b_out, want_b, board_result);
    @(posedge clk);
    #1;
    if (board_done !== 1'b0) fail($sformatf("board link %0d: done held longer than one cycle", t));
  endtask

  // Part 4: hold the wrapper in reset, release it; the reset synchronizer
  // holds rst for 2 more edges, and the edge after that samples the first start
  task automatic board_reset();
    board_resetn = 1'b0;
    repeat (5) @(posedge clk);
    #1;
    if (board_done !== 1'b0) fail("board: done during reset");
    board_resetn = 1'b1;
    repeat (2) @(posedge clk);
    #1;
  endtask

  initial begin
    int        cycles;
    lwe_mask_t ca, wa;
    coeff_t    cb;
    longint    m, noise;
    void'($urandom(1));

    check_file({IN_DIR, "lwe_s.hex"});
    check_file({IN_DIR, "br_bsk_a.hex"});
    check_file({IN_DIR, "br_bsk_b.hex"});
    check_file({IN_DIR, "ks_ksk_a.hex"});
    check_file({IN_DIR, "ks_ksk_b.hex"});
    check_file({IN_DIR, "bs_v.hex"});
    check_file({IN_DIR, "bs_m.hex"});
    check_file({IN_DIR, "bs_f.hex"});
    check_file({GOLD_DIR, "bs_fm.hex"});
    check_file({IN_DIR, "bs_in_a.hex"});
    check_file({IN_DIR, "bs_in_b.hex"});
    check_file({GOLD_DIR, "bs_out_a.hex"});
    check_file({GOLD_DIR, "bs_out_b.hex"});
    check_file({IN_DIR,   "bs_ch_in_a.hex"});
    check_file({IN_DIR,   "bs_ch_in_b.hex"});
    check_file({GOLD_DIR, "bs_ch_out_a.hex"});
    check_file({GOLD_DIR, "bs_ch_out_b.hex"});
    $readmemh({IN_DIR, "lwe_s.hex"},    mem_s);
    $readmemh({IN_DIR, "bs_v.hex"},     mem_v);
    $readmemh({IN_DIR, "bs_m.hex"},     mem_m);
    $readmemh({IN_DIR, "bs_f.hex"},     mem_f);
    $readmemh({GOLD_DIR, "bs_fm.hex"},    mem_fm);
    $readmemh({IN_DIR, "bs_in_a.hex"},  mem_in_a);
    $readmemh({IN_DIR, "bs_in_b.hex"},  mem_in_b);
    $readmemh({GOLD_DIR, "bs_out_a.hex"}, mem_out_a);
    $readmemh({GOLD_DIR, "bs_out_b.hex"}, mem_out_b);
    // the chain: link 0 (the input) first, then Python's links 1 .. NUM_CHAIN
    $readmemh({IN_DIR,   "bs_ch_in_a.hex"},  mem_ch_a, 0, LWE_N - 1);
    $readmemh({GOLD_DIR, "bs_ch_out_a.hex"}, mem_ch_a, LWE_N);
    $readmemh({IN_DIR,   "bs_ch_in_b.hex"},  mem_ch_b, 0, 0);
    $readmemh({GOLD_DIR, "bs_ch_out_b.hex"}, mem_ch_b, 1);

    for (int i = 0; i < LWE_N; i++) s[i] = mem_s[i][0];

    // Reset for two cycles
    rst   = 1'b1;
    start = 1'b0;
    a_in  = '0;
    b_in  = '0;
    set_v(0);
    repeat (2) @(posedge clk);
    #1;
    rst = 1'b0;
    if (done !== 1'b0) fail("done = 1 after reset");

    // 1. Python's bootstraps, back to back
    $display("1. %0d bootstraps against bootstrap.programmable_bootstrap", NUM_BS);
    for (int c = 0; c < NUM_BS; c++) begin
      for (int i = 0; i < LWE_N; i++) ca[i] = mem_in_a[c * LWE_N + i];
      cb = mem_in_b[c];
      decrypt(ca, cb, m, noise);
      set_v(int'(mem_f[c]));
      run($sformatf("case %0d", c), ca, cb, c == 3);
      for (int i = 0; i < LWE_N; i++) wa[i] = mem_out_a[c * LWE_N + i];
      check_out($sformatf("case %0d: m = %0d (input noise %6d), f = %s -> %0d%s", c, mem_m[c],
                          noise, mem_f[c] ? "NOT" : "id ", mem_fm[c],
                          c == 3 ? " [input scrambled + extra start]" : ""),
                wa, mem_out_b[c], longint'(mem_fm[c]));
    end

    // 2. chain: feed the hardware's own output back in
    $display("2. chain: m = 1, f = identity, %0d bootstraps in a row", NUM_CHAIN);
    set_v(0);
    for (int i = 0; i < LWE_N; i++) ca[i] = mem_ch_a[i];
    cb = mem_ch_b[0];
    decrypt(ca, cb, m, noise);
    $display("   input: decrypts to %0d (noise %0d)", m, noise);
    for (int t = 1; t <= NUM_CHAIN; t++) begin
      run($sformatf("link %0d", t), ca, cb, 1'b0);
      for (int i = 0; i < LWE_N; i++) wa[i] = mem_ch_a[t * LWE_N + i];
      check_out($sformatf("link %0d", t), wa, mem_ch_b[t], 1);
      ca = a_out;
      cb = b_out;
    end

    // 3. reset in the middle of a run, then a normal run
    for (int i = 0; i < LWE_N; i++) ca[i] = mem_in_a[i];
    set_v(int'(mem_f[0]));
    a_in  = ca;
    b_in  = mem_in_b[0];
    start = 1'b1;
    @(posedge clk);
    #1;
    start = 1'b0;
    repeat (500) @(posedge clk);
    #1;
    rst = 1'b1;
    @(posedge clk);
    #1;
    rst = 1'b0;
    if (done !== 1'b0 || a_out !== '0 || b_out !== '0)
      fail("reset mid-run: done or output not cleared");
    $display("3. reset mid-run: done = 0, output = 0");
    set_v(int'(mem_f[1]));
    for (int i = 0; i < LWE_N; i++) ca[i] = mem_in_a[LWE_N + i];
    run("after reset", ca, mem_in_b[1], 1'b0);
    for (int i = 0; i < LWE_N; i++) wa[i] = mem_out_a[LWE_N + i];
    check_out("after reset: case 1", wa, mem_out_b[1], longint'(mem_fm[1]));

    // 4. the synthesis wrapper: the chain back to back, then a reset mid-run
    $display("4. nexys_a7_top: the chain back to back after reset");
    board_reset();
    for (int t = 1; t <= NUM_CHAIN; t++) begin
      board_wait_done(cycles);
      // after the first done, one cycle was already used by board_check_link
      board_check_link(t, cycles, t == 1 ? LATENCY : LATENCY - 1);
    end
    repeat (500) @(posedge clk);
    #1;
    board_reset();
    board_wait_done(cycles);
    board_check_link(1, cycles, LATENCY);
    $display("   a reset mid-run starts the chain again");

    $display("done after %0d clock edges (counting the one that samples start) in every run, EP_LANES = %0d",
             LATENCY, EP_LANES);
    if (errors == 0) $display("PASS tb_bootstrap_seq");
    else             $fatal(1, "FAIL tb_bootstrap_seq: %0d errors", errors);

    $finish;
  end

endmodule
