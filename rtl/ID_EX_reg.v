module ID_EX_reg(
  input  wire        i_clk,
  input  wire        i_rst,
  input  wire        flush_IDEX,
  input  wire        mem_stall,        // hold (data-memory stall)

  // Inputs Data
  input  wire        ifid_valid,
  input  wire [31:0] id_pc,
  input  wire [31:0] id_inst,
  input  wire [31:0] id_rs1_rdata,
  input  wire [31:0] id_rs2_rdata,
  input  wire [31:0] id_imm,

  // Inputs Control signals
  input  wire        id_regwrite,
  input  wire        id_memread,
  input  wire        id_memwrite,
  input  wire        id_branch,
  input  wire        id_jal,
  input  wire        id_jalr,
  input  wire        id_ALUsrc,
  input  wire        id_AUIPC,
  input  wire        id_alu_sub,
  input  wire        id_res_sum,
  input  wire        id_res_slt,
  input  wire        id_res_sltu,
  input  wire        id_res_and,
  input  wire        id_res_or,
  input  wire        id_res_xor,
  input  wire        id_res_sll,
  input  wire        id_res_sr,
  input  wire        id_res_lui,
  input  wire        id_res_link,
  input  wire        id_sh_arith,
  input  wire        id_fwd_a_mem,
  input  wire        id_fwd_a_wb,
  input  wire        id_fwd_b_mem,
  input  wire        id_fwd_b_wb,

  // Outputs Data
  output reg         idex_valid,
  output reg  [31:0] ex_pc,
  output reg  [31:0] ex_inst,
  output reg  [31:0] ex_rs1_rdata,
  output reg  [31:0] ex_rs2_rdata,
  output reg  [31:0] ex_imm,

  // Outputs Control signals
  output reg         ex_regwrite,
  output reg         ex_memread,
  output reg         ex_memwrite,
  output reg         ex_branch,
  output reg         ex_jal,
  output reg         ex_jalr,
  output reg         ex_ALUsrc,
  output reg         ex_AUIPC,
  output reg         ex_alu_sub,
  output reg         ex_res_sum,
  output reg         ex_res_slt,
  output reg         ex_res_sltu,
  output reg         ex_res_and,
  output reg         ex_res_or,
  output reg         ex_res_xor,
  output reg         ex_res_sll,
  output reg         ex_res_sr,
  output reg         ex_res_lui,
  output reg         ex_res_link,
  output reg         ex_sh_arith,
  output reg         ex_fwd_a_mem,
  output reg         ex_fwd_a_wb,
  output reg         ex_fwd_b_mem,
  output reg         ex_fwd_b_wb
);

  // Valid bit: the only thing a flush has to clear. Every consumer of the
  // control/data fields is qualified by idex_valid.
  always @(posedge i_clk) begin
    if (i_rst || flush_IDEX)
      idex_valid <= 1'b0;
    else if (!mem_stall)
      idex_valid <= ifid_valid;
  end

  // Control fields. No reset: every consumer is qualified by idex_valid,
  // so the only load condition is the stall (a plain clock enable).
  always @(posedge i_clk) begin
    if (!mem_stall) begin
      ex_regwrite  <= id_regwrite;
      ex_memread   <= id_memread;
      ex_memwrite  <= id_memwrite;
      ex_branch    <= id_branch;
      ex_jal       <= id_jal;
      ex_jalr      <= id_jalr;
      ex_ALUsrc    <= id_ALUsrc;
      ex_AUIPC     <= id_AUIPC;
      ex_alu_sub   <= id_alu_sub;
      ex_res_sum   <= id_res_sum;
      ex_res_slt   <= id_res_slt;
      ex_res_sltu  <= id_res_sltu;
      ex_res_and   <= id_res_and;
      ex_res_or    <= id_res_or;
      ex_res_xor   <= id_res_xor;
      ex_res_sll   <= id_res_sll;
      ex_res_sr    <= id_res_sr;
      ex_res_lui   <= id_res_lui;
      ex_res_link  <= id_res_link;
      ex_sh_arith  <= id_sh_arith;
      ex_fwd_a_mem <= id_fwd_a_mem;
      ex_fwd_a_wb  <= id_fwd_a_wb;
      ex_fwd_b_mem <= id_fwd_b_mem;
      ex_fwd_b_wb  <= id_fwd_b_wb;
    end
  end

  // Data fields: no reset / flush needed (qualified by idex_valid).
  always @(posedge i_clk) begin
    if (!mem_stall) begin
      ex_pc        <= id_pc;
      ex_inst      <= id_inst;
      ex_rs1_rdata <= id_rs1_rdata;
      ex_rs2_rdata <= id_rs2_rdata;
      ex_imm       <= id_imm;
    end
  end

endmodule
