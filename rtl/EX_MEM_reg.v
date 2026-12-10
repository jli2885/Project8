module EX_MEM_reg(
  input  wire        i_clk,
  input  wire        i_rst,
  input  wire        mem_stall,

  input  wire        idex_valid,

  // Input data from EX stage
  input  wire [31:0] ex_pc,
  input  wire [31:0] ex_inst,
  input  wire [31:0] ex_next_pc,
  input  wire [31:0] ex_ALU_result,   // includes pc+4 for JAL / JALR
  input  wire [31:0] forward_rs1,
  input  wire [31:0] forward_rs2,

  // Control signal Input
  input  wire        ex_regwrite,
  input  wire        ex_memread,
  input  wire        ex_memwrite,
  input  wire        ex_acc_ok,
  input  wire        ex_load_ok,
  input  wire        ex_acc_trap,

  output reg         exmem_valid,
  // Output data to MEM stage
  output reg  [31:0] mem_pc,
  output reg  [31:0] mem_inst,
  output reg  [31:0] mem_next_pc,
  output reg  [31:0] mem_ALU_result,
  output reg  [31:0] mem_rs2_rdata,
  output reg  [31:0] mem_rs1_rdata,

  // Control signal Output
  output reg         mem_regwrite,
  output reg         mem_memread,
  output reg         mem_memwrite,
  output reg         mem_acc_ok,
  output reg         mem_load_ok,
  output reg         mem_trap
);

  always @(posedge i_clk) begin
    if (i_rst) begin
      exmem_valid <= 1'b0;
      mem_acc_ok  <= 1'b0;
      mem_load_ok <= 1'b0;
      mem_trap    <= 1'b0;
    end else if (!mem_stall) begin
      exmem_valid <= idex_valid;
      mem_acc_ok  <= idex_valid && ex_acc_ok;
      mem_load_ok <= idex_valid && ex_load_ok;
      mem_trap    <= idex_valid && ex_acc_trap;
    end
  end

  // Control fields: qualified by exmem_valid everywhere, so no reset.
  always @(posedge i_clk) begin
    if (!mem_stall) begin
      mem_regwrite <= ex_regwrite;
      mem_memread  <= ex_memread;
      mem_memwrite <= ex_memwrite;
    end
  end

  always @(posedge i_clk) begin
    if (!mem_stall) begin
      mem_pc         <= ex_pc;
      mem_inst       <= ex_inst;
      mem_next_pc    <= ex_next_pc;
      mem_ALU_result <= ex_ALU_result;
      mem_rs2_rdata  <= forward_rs2;
      mem_rs1_rdata  <= forward_rs1;
    end
  end

endmodule
