module MEM_WB_reg(
  input  wire        i_clk,
  input  wire        i_rst,
  input  wire        mem_stall,
  input  wire        exmem_valid,
  input  wire [31:0] mem_pc,
  input  wire [31:0] mem_next_pc,
  input  wire [31:0] mem_inst,
  input  wire [31:0] mem_wb_data,
  input  wire [31:0] mem_rs1_rdata,
  input  wire [31:0] mem_rs2_rdata,
  input  wire [31:0] o_dmem_addr,
  input  wire [31:0] i_dmem_rdata,
  input  wire [31:0] o_dmem_wdata,
  input  wire [ 3:0] o_dmem_mask,
  input  wire        mem_regwrite,
  input  wire        mem_trap,
  input  wire        mem_memread,
  input  wire        mem_memwrite,
  output reg         memwb_valid,
  output reg  [31:0] wb_pc,
  output reg  [31:0] wb_next_pc,
  output reg  [31:0] wb_inst,
  output reg  [31:0] wb_data,
  output reg  [31:0] wb_rs1_rdata,
  output reg  [31:0] wb_rs2_rdata,
  output reg  [31:0] wb_dmem_addr,
  output reg  [31:0] wb_dmem_rdata,
  output reg  [31:0] wb_dmem_wdata,
  output reg  [ 3:0] wb_dmem_mask,
  output reg         wb_dmem_ren,
  output reg         wb_dmem_wen,
  output reg         wb_regwrite,
  output reg         wb_trap
);

  // An instruction retires from WB the cycle after it leaves MEM.
  always @(posedge i_clk) begin
    if (i_rst)
      memwb_valid <= 1'b0;
    else
      memwb_valid <= exmem_valid && !mem_stall;
  end

  // Only the write-back value has to be frozen while MEM is stalled: an
  // instruction held in EX may still need it as its WB-stage forward (this
  // replaces the old saved-forwarding registers). Everything else is only
  // looked at when memwb_valid is set, so it is simply reloaded every cycle.
  always @(posedge i_clk) begin
    if (!mem_stall)
      wb_data <= mem_wb_data;
  end

  always @(posedge i_clk) begin
    if (i_rst) begin
      wb_regwrite <= 1'b0;
      wb_trap     <= 1'b0;
      wb_dmem_ren <= 1'b0;
      wb_dmem_wen <= 1'b0;
    end else begin
      wb_regwrite <= mem_regwrite;
      wb_trap     <= exmem_valid && !mem_stall && mem_trap;
      wb_dmem_ren <= mem_memread  && exmem_valid && !mem_stall && !mem_trap;
      wb_dmem_wen <= mem_memwrite && exmem_valid && !mem_stall && !mem_trap;
    end
  end

  always @(posedge i_clk) begin
    wb_pc         <= mem_pc;
    wb_next_pc    <= mem_next_pc;
    wb_inst       <= mem_inst;
    wb_rs1_rdata  <= mem_rs1_rdata;
    wb_rs2_rdata  <= mem_rs2_rdata;
    wb_dmem_addr  <= o_dmem_addr;
    wb_dmem_rdata <= (mem_memread && !mem_stall && !mem_trap) ? i_dmem_rdata : 32'b0;
    wb_dmem_wdata <= o_dmem_wdata;
    wb_dmem_mask  <= o_dmem_mask;
  end

endmodule
