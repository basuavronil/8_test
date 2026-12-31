// asep_test_ase (7.11) : TestDummy generator. Sends packets 0..cfg_last (up to four)
// over and over while 'en' is high.
// ASSUMPTION: the payload configuration registers (3.6.5) were not supplied. Here every
// packet has a length, a start byte and a step: byte n (n = 1, 2, ...) = start + (n-1)*step.
module asep_test_ase (
  input  wire        clk, rst_n,
  input  wire        en,
  input  wire [1:0]  cfg_last,                 // index of the last packet in the sequence
  input  wire [63:0] cfg_len,                  // {len3, len2, len1, len0}
  input  wire [31:0] cfg_start, cfg_step,      // {pkt3, pkt2, pkt1, pkt0}
  input  wire        c_follow,
  input  wire [1:0]  c_ts_mode,
  input  wire [31:0] c_ts,
  output wire        m_valid,
  input  wire        m_ready,
  output wire [31:0] m_data,
  output wire [2:0]  m_cnt,
  output wire        m_last,
  output reg         pkt_sent                  // pulse per started packet
);
  reg  [1:0]  ix;
  reg  [15:0] left;
  reg  [7:0]  b, step;
  wire        rdy, kr, lerr;
  wire [15:0] len = cfg_len[ix*16 +: 16];
  wire        kv  = (left != 16'd0);
  wire        kl  = (left <= 16'd4);
  wire [7:0]  b1 = b + step, b2 = b1 + step, b3 = b2 + step;
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin ix <= '0; left <= '0; b <= '0; step <= '0; pkt_sent <= 1'b0; end
    else begin
      pkt_sent <= 1'b0;
      if (en && rdy) begin
        left <= len; b <= cfg_start[ix*8 +: 8]; step <= cfg_step[ix*8 +: 8];
        ix <= (ix >= cfg_last) ? 2'd0 : ix + 2'd1; pkt_sent <= 1'b1;
      end else if (kv && kr) begin
        left <= kl ? 16'd0 : left - 16'd4; b <= b3 + step;
      end else if (!en && rdy) ix <= '0;
    end
  asep_pkt_tx u_tx (.clk(clk), .rst_n(rst_n), .d_valid(en), .d_ready(rdy), .d_stype(asep_pkg::ST_TEST),
    .d_follow(c_follow), .d_ts_mode(c_ts_mode), .d_ts(c_ts), .d_thdr({len, 112'h0}), .d_tlen(5'd2),
    .d_hcrc(1'b0), .d_nocrc(1'b0), .d_has_pay(len != 16'd0), .d_plen({5'd0, len}), .d_plen_chk(1'b1),
    .d_tail_en(1'b0), .d_tail(16'h0), .p_valid(kv), .p_ready(kr), .p_data({b, b1, b2, b3}),
    .p_cnt(kl ? left[2:0] : 3'd4), .p_last(kl), .m_valid(m_valid), .m_ready(m_ready), .m_data(m_data),
    .m_cnt(m_cnt), .m_last(m_last), .len_err(lerr));
endmodule
