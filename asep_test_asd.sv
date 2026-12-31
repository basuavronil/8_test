// asep_test_asd (7.11) : TestDummy checker. Follows the same packet sequence as the
// generator; after an error it searches for the entry that matches the next packet
// (length and first byte), so one lost packet costs one error only.
module asep_test_asd (
  input  wire        clk, rst_n,
  input  wire        s_valid,
  output wire        s_ready,
  input  wire [31:0] s_data,
  input  wire [2:0]  s_cnt,
  input  wire        s_last, s_err,
  // packet status: h_valid = fields valid, done = packet closed, ok = all checks passed
  output wire        h_valid, done, ok, e_crc, e_len, e_type, e_abort,
  output wire        follow,
  output wire [1:0]  ts_mode,
  output wire [31:0] ts,
  input  wire        en,                       // 0 clears counters and sequence
  input  wire [1:0]  cfg_last,
  input  wire [63:0] cfg_len,
  input  wire [31:0] cfg_start, cfg_step,
  output reg  [31:0] good_cnt, bad_cnt
);
  wire [127:0] th; wire [20:0] u_pl; wire u_kn; wire [15:0] u_tl;
  wire kv, kl; wire [31:0] kd; wire [2:0] kc;
  asep_pkt_rx #(.STYPE(asep_pkg::ST_TEST)) u_rx (.clk(clk), .rst_n(rst_n), .s_valid(s_valid), .s_ready(s_ready),
    .s_data(s_data), .s_cnt(s_cnt), .s_last(s_last), .s_err(s_err), .hold(1'b0),
    .h_valid(h_valid), .follow(follow), .ts_mode(ts_mode), .ts(ts), .thdr(th), .plen(u_pl), .plen_known(u_kn),
    .p_valid(kv), .p_ready(!h_valid), .p_data(kd), .p_cnt(kc), .p_last(kl),
    .tail(u_tl), .done(done), .ok(ok), .e_crc(e_crc), .e_len(e_len), .e_type(e_type), .e_abort(e_abort));
  wire [15:0] plen = th[127:112];
  reg  [1:0]  ix;                              // expected entry
  reg         sync, first, bad;
  reg  [7:0]  b, step;

  // entry used for this packet: the expected one, or a search when out of sync
  reg [1:0] sel; reg hit;
  always_comb begin
    sel = ix; hit = (cfg_len[ix*16 +: 16] == plen);
    if (!hit || (!sync && first && kv && cfg_start[ix*8 +: 8] != kd[31:24])) begin
      hit = 1'b0;
      for (int k = 3; k >= 0; k = k - 1)
        if (k[1:0] <= cfg_last && cfg_len[k*16 +: 16] == plen &&
            (!kv || cfg_start[k*8 +: 8] == kd[31:24])) begin sel = k[1:0]; hit = 1'b1; end
    end
  end
  wire        take = kv && !h_valid;
  wire [7:0]  e0 = first ? cfg_start[sel*8 +: 8] : b;
  wire [7:0]  sp = first ? cfg_step[sel*8 +: 8]  : step;
  wire [7:0]  e1 = e0 + sp, e2 = e1 + sp, e3 = e2 + sp;
  wire        diff = (asep_pkg::keep({e0, e1, e2, e3}, kc) != kd);
  wire        in_seq = (sel == ix);
  wire [1:0]  cur    = first ? sel : ix;       // entry of the packet being closed

  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin
      ix <= '0; sync <= 1'b0; first <= 1'b1; bad <= 1'b0; b <= '0; step <= '0; good_cnt <= '0; bad_cnt <= '0;
    end else if (!en) begin
      ix <= '0; sync <= 1'b0; first <= 1'b1; bad <= 1'b0; good_cnt <= '0; bad_cnt <= '0;
    end else begin
      if (h_valid) begin first <= 1'b1; bad <= 1'b0; end
      if (take) begin
        first <= 1'b0; b <= e3 + sp; step <= sp;
        if (diff || (first && (!hit || (sync && !in_seq)))) bad <= 1'b1;
        if (first) ix <= sel;
      end
      if (done) begin
        if (ok && !bad && (hit || !first)) begin
          good_cnt <= good_cnt + 32'd1; sync <= 1'b1;
        end else begin
          bad_cnt <= bad_cnt + 32'd1; sync <= 1'b0;
        end
        ix <= (cur >= cfg_last) ? 2'd0 : cur + 2'd1;
      end
    end
endmodule
