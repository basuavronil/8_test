// Compile with: 0_common/*.sv 8_test/*.sv
// Icarus: iverilog -g2012 -s tb_asep_test_asd -o sim 0_common/*.sv 8_test/*.sv 8_test/tb/tb_asep_test_asd.sv && vvp sim
`timescale 1ns/1ps
module tb_asep_test_asd;
// ---- clock, checks and reference packet builder (same text in every testbench)
reg clk = 0, rst_n = 0;
integer errors = 0, checks = 0;
always #5 clk = ~clk;
initial begin #(20_000_000); $display("FAIL: timeout"); $fatal; end

task tick(input integer n); repeat (n) @(posedge clk); endtask
task reset; begin rst_n = 0; tick(4); rst_n <= 1; tick(2); end endtask
task ck(input [255:0] name, input [159:0] got, input [159:0] exp);
  begin
    checks = checks + 1;
    if (got !== exp) begin errors = errors + 1; $display("%0t MISMATCH %0s: got %0h expected %0h", $time, name, got, exp); end
  end
endtask
task finish_tb(input integer extra);
  begin
    errors = errors + extra;
    if (errors == 0) $display("PASS");
    else             $display("FAIL errors=%0d", errors);
    $finish;
  end
endtask

// ---- reference packet: pk[0..pn-1]
reg [7:0] pk [0:131071]; integer pn = 0; integer mhb = 1;
// IEEE 802.3 CRC32, right-shifting form
function [31:0] ref_crc(input integer from, input integer to);
  reg [31:0] c; integer i, k;
  begin
    c = 32'hFFFFFFFF;
    for (i = from; i <= to; i = i + 1) begin
      c = c ^ {24'h0, pk[i]};
      for (k = 0; k < 8; k = k + 1) c = c[0] ? (c >> 1) ^ 32'hEDB88320 : (c >> 1);
    end
    ref_crc = ~c;
  end
endfunction
task b(input [7:0] v);   begin pk[pn] = v; pn = pn + 1; end endtask
task b2(input [15:0] v); begin b(v[15:8]); b(v[7:0]); end endtask
task b3(input [23:0] v); begin b(v[23:16]); b2(v[15:0]); end endtask
task b4(input [31:0] v); begin b2(v[31:16]); b2(v[15:0]); end endtask
task crc_from(input integer from); reg [31:0] c; begin c = ref_crc(from, pn - 1); b4(c); end endtask
task hdr(input [6:0] st, input fol, input [1:0] tsm, input [31:0] tsv);   // Tables 7-4 .. 7-7
  begin
    pn = 0; b({st, fol}); b({6'd0, tsm}); mhb = 1;
    if (tsm != 0) begin b4(tsv); mhb = 5; end
  end
endtask

  wire sv, sr, sl, se, hv, dn, ok, xc, xl, xt, xa, fo; wire [31:0] sd, tsq; wire [2:0] sc; wire [1:0] tsmq;
  wire pv, pr, pl; wire [31:0] pd; wire [2:0] pc; reg fol; reg [1:0] tsm; reg [31:0] tsv;
  tb_src src (clk, sv, sr, sd, sc, sl, se);
  integer nd = 0; reg [4:0] st; always @(posedge clk) if (dn) begin nd = nd + 1; st = {ok, xc, xl, xt, xa}; end
  task rh(input [6:0] s); begin fol = $urandom; tsm = $urandom; tsv = $urandom; hdr(s, fol, tsm, tsv); end endtask
  task go(input [4:0] exp);                      // send pk[], wait for done, check {ok,crc,len,type,abort}
    integer q, n0; begin
      n0 = nd; for (q = 0; q < pn; q = q + 1) src.put(pk[q]); src.fin(0);
      while (nd == n0) tick(1); #1; ck("status", st, exp);
      if (exp[4]) ck("common header", {fo, tsmq, tsq}, {fol, tsm, tsm == 0 ? 32'h0 : tsv});
    end
  endtask
  reg en = 0; reg [1:0] cl = 3; reg [63:0] len = {16'd0, 16'd33, 16'd7, 16'd20}; reg [31:0] stt = 32'h40302010, sp = 32'h03FF0001; wire [31:0] gc, bc;
  asep_test_asd dut (.clk(clk), .rst_n(rst_n), .s_valid(sv), .s_ready(sr), .s_data(sd), .s_cnt(sc), .s_last(sl), .s_err(se), .h_valid(hv), .done(dn), .ok(ok),
    .e_crc(xc), .e_len(xl), .e_type(xt), .e_abort(xa), .follow(fo), .ts_mode(tsmq), .ts(tsq), .en(en), .cfg_last(cl), .cfg_len(len), .cfg_start(stt), .cfg_step(sp), .good_cnt(gc), .bad_cnt(bc));
  integer n, i; reg [7:0] v;
  task mk(input integer ix); begin rh(7'h37); n = len[16*ix +: 16]; b2(n); v = stt[8*ix +: 8]; for (i = 0; i < n; i = i + 1) begin b(v); v = v + sp[8*ix +: 8]; end end endtask
  task good(input integer ix); begin mk(ix); crc_from(0); go(5'b10000); tick(2); end endtask
  initial begin
    reset; en <= 1; tick(2);
    repeat (5) begin good(0); good(1); good(2); good(3); end ck("clean run", {gc, bc}, {32'd20, 32'd0});
    good(0); mk(1); pk[mhb+4] = pk[mhb+4] ^ 1; crc_from(0); go(5'b10000); tick(2); ck("wrong payload with valid CRC is caught", {gc, bc}, {32'd21, 32'd1});
    good(2); good(3); good(0); ck("continues", {gc, bc}, {32'd24, 32'd1});
    good(2); ck("lost packet costs one error", bc, 2); good(3); good(0); good(1); ck("back in step", {gc, bc}, {32'd27, 32'd2});
    mk(2); crc_from(0); pk[pn-1] = pk[pn-1] ^ 1; go(5'b01000); tick(2); ck("CRC error counted", bc, 3); good(3); ck("resumes", gc, 28);
    en <= 0; tick(2); ck("disable clears", {gc, bc}, 0); en <= 1; tick(2); good(2); good(3); good(0); ck("can start mid-sequence", {gc, bc}, {32'd3, 32'd0});
    finish_tb(0);
  end
endmodule
