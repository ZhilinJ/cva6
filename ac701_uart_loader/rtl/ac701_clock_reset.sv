module ac701_clock_reset (
    input wire sys_clk_p, sys_clk_n,
    input wire cpu_reset,
    output wire clk_o, rst_no
);
  wire clk200, clk_unbuffered, feedback, feedback_buffered, locked;
  IBUFDS #(.DIFF_TERM("FALSE")) input_buffer (
      .I(sys_clk_p), .IB(sys_clk_n), .O(clk200)
  );
  MMCME2_BASE #(
      .CLKIN1_PERIOD(5.0), .DIVCLK_DIVIDE(1),
      .CLKFBOUT_MULT_F(5.0), .CLKOUT0_DIVIDE_F(25.0)
  ) mmcm (
      .CLKIN1(clk200), .CLKFBIN(feedback_buffered), .CLKFBOUT(feedback),
      .CLKOUT0(clk_unbuffered), .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
  );
  BUFG feedback_buffer (.I(feedback), .O(feedback_buffered));
  BUFG cpu_buffer (.I(clk_unbuffered), .O(clk_o));

  wire reset_request = cpu_reset || !locked;
  (* ASYNC_REG = "TRUE" *) logic [2:0] release_sync = '0;
  always_ff @(posedge clk_o or posedge reset_request)
    if (reset_request)
      release_sync <= '0;
    else
      release_sync <= {release_sync[1:0], 1'b1};
  assign rst_no = release_sync[2];
endmodule
