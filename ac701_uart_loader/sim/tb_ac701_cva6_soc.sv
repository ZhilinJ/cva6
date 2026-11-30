`timescale 1ns/1ps
module tb_ac701_cva6_soc;
  // The simulation ROM programs divisor 2 at 40 MHz.
  localparam time BitTime = 800ns;
  logic clk = 0, rst_n = 0, uart_rx = 1;
  wire uart_tx;
  logic [7:0] frame_a [0:1023], frame_b [0:1023];
  byte unsigned replies [0:63];
  int length_a, length_b, written = 0, consumed = 0;
  logic app_executed = 0;

  always #12.5 clk = ~clk;
  ac701_cva6_soc dut (.clk_i(clk), .rst_ni(rst_n), .pass_o(),
                     .uart_rx_i(uart_rx), .uart_tx_o(uart_tx));

  always @(posedge clk)
    if (!rst_n)
      app_executed <= 0;
    else if (dut.cpu.commit_ack[0] && !dut.cpu.commit_instr_id_commit[0].ex.valid &&
             dut.cpu.commit_instr_id_commit[0].pc[63:16] == 48'h0000_0000_8000)
      app_executed <= 1;

  initial begin
    byte unsigned received;
    forever begin
      do begin
        @(negedge uart_tx);
        #1ps;
      end while (uart_tx !== 1'b0);
      #(BitTime / 2);
      if (uart_tx !== 1'b0) $fatal(1, "Invalid UART start bit");
      for (int bit_index = 0; bit_index < 8; bit_index++) begin
        #(BitTime);
        received[bit_index] = uart_tx;
      end
      #(BitTime);
      if (uart_tx !== 1'b1) $fatal(1, "Invalid UART stop bit");
      if (written >= $size(replies)) $fatal(1, "Unexpected extra UART output");
      replies[written++] = received;
    end
  end

  task automatic send_byte(input byte unsigned value);
    uart_rx = 0;
    #(BitTime);
    for (int bit_index = 0; bit_index < 8; bit_index++) begin
      uart_rx = value[bit_index];
      #(BitTime);
    end
    uart_rx = 1;
    #(BitTime);
  endtask

  task automatic expect_byte(input byte unsigned expected);
    wait (written > consumed);
    if (replies[consumed] !== expected)
      $fatal(1, "Reply %0d: expected %h, got %h", consumed, expected, replies[consumed]);
    consumed++;
  endtask

  task automatic upload(input bit image_b, input bit bad_crc);
    int length;
    byte unsigned value;
    length = image_b ? length_b : length_a;
    send_byte("U");
    expect_byte("R");
    for (int i = 0; i < 8; i++) begin
      value = image_b ? frame_b[i] : frame_a[i];
      if (bad_crc && i == 4) value ^= 8'h01;
      send_byte(value);
    end
    for (int i = 8; i < length; i++) begin
      if ((i - 8) % 64 == 0) expect_byte("R");
      send_byte(image_b ? frame_b[i] : frame_a[i]);
    end
    expect_byte(bad_crc ? "C" : "K");
  endtask

  task automatic reset_cpu();
    @(negedge clk);
    rst_n = 0;
    repeat (8) @(negedge clk);
    rst_n = 1;
    #20us;
  endtask

  initial begin
    int fd;
    $readmemh("test_a.hex", frame_a);
    $readmemh("test_b.hex", frame_b);
    length_a = 8 + {frame_a[3], frame_a[2], frame_a[1], frame_a[0]};
    length_b = 8 + {frame_b[3], frame_b[2], frame_b[1], frame_b[0]};
    if (length_a < 12 || length_a > 1024 || length_b < 12 || length_b > 1024)
      $fatal(1, "Invalid fixture size");

    reset_cpu();
    upload(0, 1);
    if (app_executed) $fatal(1, "CRC failure executed the application");
    $display("CRC mismatch rejected without executing BRAM code");
    upload(0, 0);
    expect_byte("A");
    if (!app_executed) $fatal(1, "Application A did not retire instructions from BRAM");

    reset_cpu();
    upload(1, 0);
    expect_byte("M");
    expect_byte("M");
    expect_byte("I");
    expect_byte("O");
    expect_byte(" ");
    expect_byte("P");
    expect_byte("A");
    expect_byte("S");
    expect_byte("S");
    expect_byte(8'h0d);
    expect_byte(8'h0a);
    if (!app_executed) $fatal(1, "Application B did not retire instructions from BRAM");
    fd = $fopen("boot_result.txt", "w");
    if (fd == 0) $fatal(1, "Cannot open boot_result.txt");
    $fdisplay(fd, "AC701 CVA6 UART LOADER PASS (CRC rejection, two uploaded applications and MMIO)");
    $fclose(fd);
    $display("AC701 CVA6 UART LOADER PASS (CRC rejection, two uploaded applications and MMIO)");
    $finish;
  end

  initial begin
    #20ms;
    $fatal(1, "UART loader timeout after receiving %0d replies and checking %0d", written, consumed);
  end
endmodule
