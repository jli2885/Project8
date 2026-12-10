// Write-back value select (instantiated at the end of the MEM stage so the
// MEM/WB register holds the final write data).
module WB(
   input  wire [31:0] ALU_result,
   input  wire [31:0] Mem_data,

   input  wire        MemtoReg,

   output wire [31:0] WB_data
);

    assign WB_data = MemtoReg ? Mem_data : ALU_result;

endmodule
