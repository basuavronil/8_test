// Compile with: 0_common/*.sv 8_test/*.sv
// Icarus: iverilog -g2012 -s tb_asep_test_ase -o sim 0_common/*.sv 8_test/*.sv 8_test/tb/tb_asep_test_ase.sv && vvp sim
`timescale 1ns/1ps
// Tables 7-88 .. 7-90, sequence of one to four packets
module tb_asep_test_ase;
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

  reg en = 0; reg [1:0] cl = 3; reg [63:0] len; reg [31:0] st, sp; reg [1:0] tsm = 0; wire mv, mr, ml, ps; wire [31:0] md; wire [2:0] mc;
  asep_test_ase dut (.clk(clk), .rst_n(rst_n), .en(en), .cfg_last(cl), .cfg_len(len), .cfg_start(st), .cfg_step(sp), .c_follow(1'b0), .c_ts_mode(tsm), .c_ts(32'hCAFE0123),
    .m_valid(mv), .m_ready(mr), .m_data(md), .m_cnt(mc), .m_last(ml), .pkt_sent(ps));
  tb_sink #(.NAME("packet")) snk (clk, mv, mr, md, mc, ml, 1'b0);
  integer r, k, i, n, np, seen; reg [7:0] v; always @(posedge clk) if (ps) seen = seen + 1;
  initial begin
    reset;
    for (r = 0; r < 12; r = r + 1) begin
      cl = r % 4; tsm = r % 3; st = $urandom; sp = $urandom; for (i = 0; i < 4; i = i + 1) len[16*i +: 16] = $urandom % 80; if (r == 5) len[15:0] = 0; np = 9;
      for (k = 0; k < np; k = k + 1) begin
        i = k % (cl + 1); n = len[16*i +: 16]; hdr(7'h37, 0, tsm, 32'hCAFE0123); b2(n); v = st[8*i +: 8];
        for (n = 0; n < len[16*i +: 16]; n = n + 1) begin b(v); v = v + sp[8*i +: 8]; end crc_from(0); for (n = 0; n < pn; n = n + 1) snk.ex(pk[n]); snk.ex_end(0);
      end
      seen = 0; en <= 1; while (seen < np) @(negedge clk); en <= 0; while (snk.left(0) > 0) tick(1); tick(20);
    end
    ck("packets", snk.pkts, 108); finish_tb(snk.errors);
  end
endmodule
