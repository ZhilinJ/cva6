`timescale 1ns/1ps
module tb_ac701_accelerator;
`ifdef AES128_SIM
  localparam ImageFile = "aes128_demo.mem";
  localparam PassLine = "AES-128 BATCH PASS";
  localparam FailLine = "AES-128 BATCH FAIL";
`elsif CRC32_SIM
  localparam ImageFile = "crc32_demo.mem";
  localparam PassLine = "CRC32 PASS";
  localparam FailLine = "CRC32 FAIL";
`else
  localparam ImageFile = "dot_product_demo.mem";
  localparam PassLine = "DOT PRODUCT PASS";
  localparam FailLine = "DOT PRODUCT FAIL";
`endif
  localparam time BitTime = 800ns;  // Divisor 2 at 40 MHz.
  logic clk = 0, rst_n = 0;
  wire uart_tx;

  always #12.5 clk = ~clk;
  ac701_cva6_soc dut (.clk_i(clk), .rst_ni(rst_n), .pass_o(),
                     .uart_rx_i(1'b1), .uart_tx_o(uart_tx));

  initial begin
    $readmemh(ImageFile, dut.app_bram.words);
    repeat (8) @(negedge clk);
    rst_n = 1;
  end

  initial begin
    byte unsigned received;
    string line;
    int fd;
    line = "";
    forever begin
      do begin
        @(negedge uart_tx);
        #1ps;
      end while (uart_tx !== 1'b0);
      #(BitTime / 2);
      if (uart_tx !== 1'b0) $fatal(1, "Invalid UART start bit");
      for (int i = 0; i < 8; i++) begin
        #(BitTime);
        received[i] = uart_tx;
      end
      #(BitTime);
      if (uart_tx !== 1'b1) $fatal(1, "Invalid UART stop bit");

      if (received == 8'h0a) begin
        $display("%s", line);
`ifdef AES128_SIM
        if (line == "AES-128 FAIL") $fatal(1, "AES-128 known-answer test failed");
`endif
        if (line == FailLine) $fatal(1, "Accelerator firmware reported a mismatch");
        if (line == PassLine) begin
          fd = $fopen("boot_result.txt", "w");
          if (!fd) $fatal(1, "Cannot open boot_result.txt");
          $fdisplay(fd, "%s", PassLine);
          $fclose(fd);
          $finish;
        end
        line = "";
      end else if (received != 8'h0d) begin
        line = {line, string'(received)};
      end
    end
  end

  initial begin
    #16ms;
    $fatal(1, "Timed out waiting for %s", PassLine);
  end
endmodule
