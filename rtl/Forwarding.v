// Forwarding select logic, evaluated one cycle early in the ID stage.
//
// When the instruction in ID moves into EX, the instruction now in EX moves
// to MEM and the one in MEM moves to WB (all three registers share the same
// stall enable). So comparing ID's source registers against EX's and MEM's
// destinations here gives exactly the MEM- and WB-stage matches the
// instruction will see in EX. The selects are registered in ID/EX, so the
// EX operand muxes are driven straight from flops.
//
// While the pipeline is stalled the selects are held; the MEM/WB data
// registers are frozen during the same stall, so a WB-stage forward stays
// valid for the whole stall (this replaces the old saved_rs*_data buffers).
module Forwarding_Unit(
    // Source registers of the instruction in ID
    input  wire [4:0] id_rs1_raddr,
    input  wire [4:0] id_rs2_raddr,

    // Instruction currently in EX (will be in MEM)
    input  wire       ex_valid,
    input  wire       ex_regwrite,
    input  wire       ex_memread,
    input  wire [4:0] ex_rd_waddr,

    // Instruction currently in MEM (will be in WB)
    input  wire       mem_valid,
    input  wire       mem_regwrite,
    input  wire [4:0] mem_rd_waddr,

    // Registered into ID/EX
    output wire       fwd_a_mem,   // rs1 <- MEM-stage ALU result
    output wire       fwd_a_wb,    // rs1 <- WB-stage write data
    output wire       fwd_b_mem,
    output wire       fwd_b_wb
);
    wire ex_writes  = ex_valid  && ex_regwrite  && (ex_rd_waddr  != 5'd0);
    wire mem_writes = mem_valid && mem_regwrite && (mem_rd_waddr != 5'd0);

    wire a_ex  = ex_writes  && (ex_rd_waddr  == id_rs1_raddr);
    wire b_ex  = ex_writes  && (ex_rd_waddr  == id_rs2_raddr);
    wire a_mem = mem_writes && (mem_rd_waddr == id_rs1_raddr);
    wire b_mem = mem_writes && (mem_rd_waddr == id_rs2_raddr);

    // A load cannot forward from MEM (the hazard unit stalls the consumer);
    // a matching load still shadows any older match, as before.
    assign fwd_a_mem = a_ex && !ex_memread;
    assign fwd_b_mem = b_ex && !ex_memread;
    assign fwd_a_wb  = a_mem && !a_ex;
    assign fwd_b_wb  = b_mem && !b_ex;

endmodule
