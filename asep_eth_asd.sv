// asep_eth_asd (7.6) : Ethernet decapsulator. packet_length = 0 (unset) is accepted;
// a set length must match the number of payload bytes.
module asep_eth_asd (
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
  output wire        fcs_present,              // Ethernet FCS is part of the payload
  output wire [14:0] length,                   // 0 = not set by the sender
  output wire        p_valid,
  input  wire        p_ready,
  output wire [31:0] p_data,
  output wire [2:0]  p_cnt,
  output wire        p_last
);
  wire [127:0] th; wire [20:0] u_pl; wire u_kn; wire [15:0] u_tl;
  asep_pkt_rx #(.STYPE(asep_pkg::ST_ETH)) u_rx (.clk(clk), .rst_n(rst_n), .s_valid(s_valid), .s_ready(s_ready),
    .s_data(s_data), .s_cnt(s_cnt), .s_last(s_last), .s_err(s_err), .hold(1'b0),
    .h_valid(h_valid), .follow(follow), .ts_mode(ts_mode), .ts(ts), .thdr(th), .plen(u_pl), .plen_known(u_kn),
    .p_valid(p_valid), .p_ready(p_ready), .p_data(p_data), .p_cnt(p_cnt), .p_last(p_last),
    .tail(u_tl), .done(done), .ok(ok), .e_crc(e_crc), .e_len(e_len), .e_type(e_type), .e_abort(e_abort));
  assign {fcs_present, length} = th[127:112];
endmodule
