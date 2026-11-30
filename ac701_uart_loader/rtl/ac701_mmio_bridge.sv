// Serialize ordinary AXI MMIO accesses onto a 32-bit AXI4-Lite port.
module ac701_mmio_bridge #(
    parameter type axi_req_t = logic,
    parameter type axi_resp_t = logic,
    parameter type lite_req_t = logic,
    parameter type lite_resp_t = logic,
    parameter type id_t = logic
) (
    input logic clk_i, rst_ni,
    input axi_req_t axi_req_i,
    output axi_resp_t axi_resp_o,
    output lite_req_t lite_req_o,
    input lite_resp_t lite_resp_i
);
  typedef enum logic [1:0] {WriteIdle, WriteTransfer, WriteReply, WriteReject} write_state_t;
  typedef enum logic [1:0] {ReadIdle, ReadAddress, ReadReply, ReadReject} read_state_t;
  write_state_t write_state;
  read_state_t read_state;
  id_t write_id, read_id;
  logic [63:0] write_addr, read_addr;
  logic [2:0] write_prot, read_prot;
  logic aw_sent, w_sent, write_rejected, atomic_read, b_sent;
  axi_pkg::len_t read_error_beats, atomic_error_beats;
  logic accept_atomic;

  function automatic logic supported(input logic [2:0] size, input logic [1:0] offset,
                                     input axi_pkg::len_t len, input logic lock);
    return len == 0 && !lock &&
           (size == 0 || (size == 1 && !offset[0]) || (size == 2 && offset == 0));
  endfunction

  assign lite_req_o.aw = '{addr: write_addr, prot: write_prot};
  assign lite_req_o.aw_valid = write_state == WriteTransfer && !aw_sent;
  assign lite_req_o.w.data = write_addr[2] ? axi_req_i.w.data[63:32] : axi_req_i.w.data[31:0];
  assign lite_req_o.w.strb = write_addr[2] ? axi_req_i.w.strb[7:4] : axi_req_i.w.strb[3:0];
  assign lite_req_o.w_valid = write_state == WriteTransfer && !w_sent && axi_req_i.w_valid;
  assign lite_req_o.b_ready = write_state == WriteReply && axi_req_i.b_ready;

  // ATOPs that require read data reserve the read channel until their error
  // beats have been returned. Ordinary reads and writes can proceed independently.
  assign accept_atomic = axi_req_i.aw_valid && axi_resp_o.aw_ready &&
                         axi_req_i.aw.atop[axi_pkg::ATOP_R_RESP];
  assign axi_resp_o.aw_ready = write_state == WriteIdle &&
                               (!axi_req_i.aw.atop[axi_pkg::ATOP_R_RESP] || read_state == ReadIdle);
  assign axi_resp_o.w_ready = (write_state == WriteTransfer && !w_sent && lite_resp_i.w_ready) ||
                              write_state == WriteReject;
  assign axi_resp_o.b_valid = write_state == WriteReply && !b_sent &&
                              (write_rejected || lite_resp_i.b_valid);
  assign axi_resp_o.b = '{id: write_id,
                          resp: write_rejected ? axi_pkg::RESP_SLVERR : lite_resp_i.b.resp, user: '0};

  assign lite_req_o.ar = '{addr: read_addr, prot: read_prot};
  assign lite_req_o.ar_valid = read_state == ReadAddress;
  assign lite_req_o.r_ready = read_state == ReadReply && axi_req_i.r_ready;
  assign axi_resp_o.ar_ready = read_state == ReadIdle && !atomic_read && !accept_atomic;
  assign axi_resp_o.r_valid = (read_state == ReadReply && lite_resp_i.r_valid) ||
                              read_state == ReadReject || (write_state == WriteReply && atomic_read);
  assign axi_resp_o.r = '{
      id: atomic_read ? write_id : read_id, user: '0,
      last: atomic_read ? atomic_error_beats == 0 : (read_state != ReadReject || read_error_beats == 0),
      resp: atomic_read || read_state == ReadReject ? axi_pkg::RESP_SLVERR : lite_resp_i.r.resp,
      data: atomic_read || read_state == ReadReject ? 64'b0 :
            (read_addr[2] ? {lite_resp_i.r.data, 32'b0} : {32'b0, lite_resp_i.r.data})
  };

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      write_state <= WriteIdle;
      write_id <= '0;
      write_addr <= '0;
      write_prot <= '0;
      aw_sent <= 0;
      w_sent <= 0;
      write_rejected <= 0;
      atomic_read <= 0;
      atomic_error_beats <= '0;
      b_sent <= 0;
    end else begin
      case (write_state)
        WriteIdle: if (axi_req_i.aw_valid && axi_resp_o.aw_ready) begin
          write_addr <= axi_req_i.aw.addr;
          write_prot <= axi_req_i.aw.prot;
          write_id <= axi_req_i.aw.id;
          aw_sent <= 0;
          w_sent <= 0;
          atomic_read <= accept_atomic;
          atomic_error_beats <= axi_req_i.aw.len;
          b_sent <= 0;
          if (axi_req_i.aw.atop == 0 && supported(axi_req_i.aw.size, axi_req_i.aw.addr[1:0],
                                                 axi_req_i.aw.len, axi_req_i.aw.lock)) begin
            write_rejected <= 0;
            write_state <= WriteTransfer;
          end else begin
            write_rejected <= 1;
            write_state <= WriteReject;
          end
        end
        WriteTransfer: begin
          if (lite_req_o.aw_valid && lite_resp_i.aw_ready) aw_sent <= 1;
          if (lite_req_o.w_valid && lite_resp_i.w_ready) w_sent <= 1;
          if (aw_sent && w_sent) write_state <= WriteReply;
        end
        WriteReject: if (axi_req_i.w_valid && axi_req_i.w.last) write_state <= WriteReply;
        WriteReply: begin
          if (axi_resp_o.b_valid && axi_req_i.b_ready) b_sent <= 1;
          if (atomic_read && axi_req_i.r_ready) begin
            if (atomic_error_beats == 0) atomic_read <= 0;
            else atomic_error_beats <= atomic_error_beats - 1'b1;
          end
          if (b_sent && !atomic_read) write_state <= WriteIdle;
        end
        default: write_state <= WriteIdle;
      endcase
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      read_state <= ReadIdle;
      read_addr <= '0;
      read_prot <= '0;
      read_id <= '0;
      read_error_beats <= '0;
    end else begin
      case (read_state)
        ReadIdle: if (axi_req_i.ar_valid && axi_resp_o.ar_ready) begin
          read_addr <= axi_req_i.ar.addr;
          read_prot <= axi_req_i.ar.prot;
          read_id <= axi_req_i.ar.id;
          read_error_beats <= axi_req_i.ar.len;
          read_state <= supported(axi_req_i.ar.size, axi_req_i.ar.addr[1:0],
                                  axi_req_i.ar.len, axi_req_i.ar.lock) ? ReadAddress : ReadReject;
        end
        ReadAddress: if (lite_resp_i.ar_ready) read_state <= ReadReply;
        ReadReply: if (lite_resp_i.r_valid && axi_req_i.r_ready) read_state <= ReadIdle;
        ReadReject: if (axi_req_i.r_ready) begin
          if (read_error_beats == 0) read_state <= ReadIdle;
          else read_error_beats <= read_error_beats - 1'b1;
        end
        default: read_state <= ReadIdle;
      endcase
    end
  end
endmodule
