module ac701_aes128_axi #(
    parameter [31:0] BASE_ADDR = 32'h50002000
) (
    input wire clk, resetn,
    input wire awvalid, wvalid, bready, arvalid, rready,
    input wire [31:0] awaddr, wdata, araddr,
    input wire [3:0] wstrb,
    output wire awready, wready, arready,
    output reg bvalid, rvalid,
    output reg [1:0] bresp, rresp,
    output reg [31:0] rdata
);
    reg have_aw, have_w;
    localparam [31:0] CTRL = BASE_ADDR;
    localparam [31:0] STATUS = BASE_ADDR + 4;
    localparam [31:0] KEY = BASE_ADDR + 8;
    localparam [31:0] PLAIN = BASE_ADDR + 24;
    localparam [31:0] CIPHER = BASE_ADDR + 40;

    reg [31:0] write_addr, write_data;
    reg [3:0] write_strobe;
    reg [127:0] key, plaintext;
    reg completed;
    wire busy, done;
    wire [127:0] ciphertext;
    wire commit = have_aw && have_w;
    wire word_write = write_strobe == 4'hf && write_addr[1:0] == 0;
    wire start = commit && word_write && write_addr == CTRL && write_data[0] && !busy;

    assign awready = resetn && !have_aw && !bvalid;
    assign wready = resetn && !have_w && !bvalid;
    assign arready = resetn && !rvalid;

    wire [31:0] key_offset = (write_addr - KEY) >> 2;
    wire [31:0] plain_offset = (write_addr - PLAIN) >> 2;
    wire [31:0] cipher_offset = (araddr - CIPHER) >> 2;
    ac701_aes128 core (.clk(clk), .resetn(resetn), .start(start), .key(key),
                      .plaintext(plaintext), .busy(busy), .done(done), .ciphertext(ciphertext));

    always @(posedge clk) begin
        if (!resetn) begin
            have_aw <= 0;
            have_w <= 0;
            bvalid <= 0;
            rvalid <= 0;
            bresp <= 0;
            rresp <= 0;
            rdata <= 0;
            key <= 0;
            plaintext <= 0;
            completed <= 0;
        end else begin
            if (done) completed <= 1;
            if (start) completed <= 0;
            if (awvalid && awready) begin
                have_aw <= 1;
                write_addr <= awaddr;
            end
            if (wvalid && wready) begin
                have_w <= 1;
                write_data <= wdata;
                write_strobe <= wstrb;
            end
            if (bvalid && bready)
                bvalid <= 0;
            if (commit) begin
                have_aw <= 0;
                have_w <= 0;
                bvalid <= 1;
                bresp <= 2'b00;
                if (!word_write || busy)
                    bresp <= 2'b10;
                else if (write_addr >= KEY && write_addr < PLAIN)
                    key[127-32*key_offset[1:0] -: 32] <= write_data;
                else if (write_addr >= PLAIN && write_addr < CIPHER)
                    plaintext[127-32*plain_offset[1:0] -: 32] <= write_data;
                else if (write_addr != CTRL)
                    bresp <= 2'b10;
            end
            if (rvalid && rready)
                rvalid <= 0;
            if (arvalid && arready) begin
                rvalid <= 1;
                rresp <= 2'b00;
                rdata <= 0;
                if (araddr == STATUS)
                    rdata <= {30'b0, completed, busy};
                else if (araddr >= CIPHER && araddr < CIPHER + 16 && araddr[1:0] == 0)
                    rdata <= ciphertext[127-32*cipher_offset[1:0] -: 32];
                else
                    rresp <= 2'b10;
            end
        end
    end
endmodule
