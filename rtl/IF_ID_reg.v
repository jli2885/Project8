module IF_ID_reg(
  input  wire        i_clk,
  input  wire        i_rst,
  // Input Data from IF stage
  input  wire [31:0] if_pc,
  input  wire [31:0] if_inst,
  input  wire        if_inst_valid,

  // Control signals for IF/ID stage
  input  wire        stall_IFID,
  input  wire        flush_IFID,

  // Output Data to ID stage
  output reg         ifid_valid,
  output reg  [31:0] id_pc,
  output reg  [31:0] id_inst
);

  always @(posedge i_clk) begin
    if (i_rst || flush_IFID)
      ifid_valid <= 1'b0;
    else if (!stall_IFID)
      ifid_valid <= if_inst_valid;
  end

  // pc / inst are only meaningful when ifid_valid is set.
  always @(posedge i_clk) begin
    if (!stall_IFID) begin
      id_pc   <= if_pc;
      id_inst <= if_inst;
    end
  end

endmodule
