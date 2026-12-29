// Compile with: 0_common/*.sv 3_ethernet/*.sv
// Icarus: iverilog -g2012 -s tb_asep_eth_ase -o sim 0_common/*.sv 3_ethernet/*.sv 3_ethernet/tb/tb_asep_eth_ase.sv && vvp sim
`timescale 1ns/1ps
// Table 7-31/7-32: frames with and without FCS removal, errored / short / oversize frames
module tb_asep_eth_ase;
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

  reg strip = 0, fol = 0; reg [1:0] tsm = 0; reg [31:0] tsv = 0; wire sv, sr, sl, se, mv, mr, ml, le, drop; wire [31:0] sd, md; wire [2:0] sc, mc;
  tb_src #(.RND(0)) src (clk, sv, sr, sd, sc, sl, se); tb_sink #(.NAME("packet")) snk (clk, mv, mr, md, mc, ml, 1'b0);
  asep_eth_ase #(.AW(9)) dut (.clk(clk), .rst_n(rst_n), .strip_fcs(strip), .follow(fol), .ts_mode(tsm), .ts(tsv), .s_valid(sv && rst_n), .s_ready(sr), .s_data(sd),
    .s_cnt(sc), .s_last(sl), .s_err(se), .drop(drop), .m_valid(mv), .m_ready(mr), .m_data(md), .m_cnt(mc), .m_last(ml), .len_err(le));
  integer k, i, n, nd = 0, xd = 0; reg [7:0] v, fr [0:4095]; reg bad;
  always @(posedge clk) if (rst_n && drop) nd = nd + 1;
  initial begin
    reset;
    for (k = 0; k < 120; k = k + 1) begin
      while (src.pk > 0) tick(1); tick(3); if (k % 10 == 0) while (snk.left(0) > 0) tick(1);
      strip = $urandom; fol = $urandom; tsm = $urandom; tsv = $urandom; bad = (k % 9 == 4);
      n = (k % 20 == 13) ? 2100 : (k % 20 == 7) ? 1 + $urandom % 4 : 60 + $urandom % 200;
      for (i = 0; i < n; i = i + 1) begin fr[i] = $urandom; src.put(fr[i]); end src.fin(bad);
      if (bad || n > 2048 || (strip && n <= 4)) xd = xd + 1;
      else begin
        if (strip) n = n - 4; hdr(7'h03, fol, tsm, tsv); b({!strip, n[14:8]}); b(n[7:0]);
        for (i = 0; i < n; i = i + 1) b(fr[i]); crc_from(0);
        for (i = 0; i < pn; i = i + 1) snk.ex(pk[i]); snk.ex_end(0);
      end
      if (k % 20 == 12) while (snk.left(0) > 0) tick(1);
    end
    while (src.pk > 0 || snk.left(0) > 0) tick(1); tick(20);
    ck("dropped frames", nd, xd); finish_tb(snk.errors);
  end
endmodule
