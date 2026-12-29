// asep_eth_ase (7.6) : Ethernet encapsulator. Frames are buffered completely so that
// packet_length can always be set (mandatory for packets that fit one container).
// strip_fcs=1 removes the last 4 bytes and sends ETH-CRCflag=0.
// Input beats hold 4 bytes except the last one. Frames that overflow the buffer,
// end with s_err, or are too short to strip are dropped ('drop' pulse).
module asep_eth_ase #(parameter integer AW = 10) (   // buffer = 4 << AW bytes
  input  wire        clk, rst_n,
  input  wire        strip_fcs, follow,
  input  wire [1:0]  ts_mode,
  input  wire [31:0] ts,                       // sampled with the first beat of a frame
  input  wire        s_valid,
  output wire        s_ready,
  input  wire [31:0] s_data,
  input  wire [2:0]  s_cnt,
  input  wire        s_last, s_err,
  output wire        m_valid,
  input  wire        m_ready,
  output wire [31:0] m_data,
  output wire [2:0]  m_cnt,
  output wire        m_last,
  output reg         drop,
  output wire        len_err
);
  reg  [14:0] cnt;                             // bytes of the incoming frame
  reg         bad, sof;
  reg  [31:0] ts_q;
  wire        full, lfull, dv, lv;
  wire [31:0] dq;
  wire [50:0] lq;                              // {follow, ts_mode, ts, fcs_in, length}
  assign      s_ready = !lfull;                // on data overflow the frame is discarded
  wire        wr   = s_valid && s_ready;
  wire [15:0] cntx = {1'b0, cnt} + {13'd0, s_cnt};
  wire [14:0] plen_w = cntx[14:0] - (strip_fcs ? 15'd4 : 15'd0);
  wire        bad_c = bad || full || cntx[15] || (s_last && (s_err || cntx <= (strip_fcs ? 16'd4 : 16'd0)));
  wire        good = wr && s_last && !bad_c;

  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin cnt <= '0; bad <= 1'b0; sof <= 1'b1; ts_q <= '0; drop <= 1'b0; end
    else begin
      drop <= wr && s_last && bad_c;
      if (wr) begin
        cnt <= s_last ? '0 : cntx[14:0]; bad <= s_last ? 1'b0 : bad_c; sof <= s_last;
        if (sof) ts_q <= ts;
      end
    end

  reg  drd, lrd;
  asep_fifo #(.DW(32), .AW(AW)) u_df (.clk(clk), .rst_n(rst_n), .wr(wr && !bad), .wdata(s_data), .full(full),
    .commit(good), .rollback(wr && s_last && bad_c), .rvalid(dv), .rdata(dq), .rd(drd));
  asep_fifo #(.DW(51), .AW(4)) u_lf (.clk(clk), .rst_n(rst_n), .wr(good),
    .wdata({follow, ts_mode, sof ? ts : ts_q, !strip_fcs, plen_w}), .full(lfull),
    .commit(1'b1), .rollback(1'b0), .rvalid(lv), .rdata(lq), .rd(lrd));

  // read side: send plen bytes, then discard a stripped FCS word if one is left over
  typedef enum logic [1:0] {IDLE, SEND, TRIM} st_t;
  st_t st;
  reg  [14:0] left;
  reg         strip;
  wire        d_ready, p_ready;
  wire        p_valid = (st == SEND) && dv;
  wire        p_last  = (left <= 15'd4);
  wire [2:0]  p_cnt   = p_last ? left[2:0] : 3'd4;
  // FCS removal shortens the frame by exactly one word
  always_comb begin
    lrd = (st == IDLE) && lv && d_ready;
    drd = (p_valid && p_ready) || (st == TRIM);
  end
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin st <= IDLE; left <= '0; strip <= 1'b0; end
    else case (st)
      IDLE: if (lrd) begin left <= lq[14:0]; strip <= !lq[15]; st <= SEND; end
      SEND: if (p_valid && p_ready) begin
        left <= left - {12'd0, p_cnt};
        if (p_last) st <= strip ? TRIM : IDLE;
      end
      default: st <= IDLE;
    endcase

  asep_pkt_tx u_tx (.clk(clk), .rst_n(rst_n), .d_valid((st == IDLE) && lv), .d_ready(d_ready),
    .d_stype(asep_pkg::ST_ETH), .d_follow(lq[50]), .d_ts_mode(lq[49:48]), .d_ts(lq[47:16]),
    .d_thdr({lq[15:0], 112'h0}), .d_tlen(5'd2), .d_hcrc(1'b0), .d_nocrc(1'b0), .d_has_pay(1'b1),
    .d_plen({6'd0, lq[14:0]}), .d_plen_chk(1'b1), .d_tail_en(1'b0), .d_tail(16'h0),
    .p_valid(p_valid), .p_ready(p_ready), .p_data(dq), .p_cnt(p_cnt), .p_last(p_last),
    .m_valid(m_valid), .m_ready(m_ready), .m_data(m_data), .m_cnt(m_cnt), .m_last(m_last), .len_err(len_err));
endmodule
