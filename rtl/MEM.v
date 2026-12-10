module MEM (
    input  wire        i_clk,
    input  wire        i_rst,

    input  wire        MemRead,
    input  wire        MemWrite,
    input  wire [31:0] ALU_result,
    input  wire [31:0] WriteData,
    input  wire [ 2:0] funct3,

    input  wire        acc_ok,
    input  wire        load_ok,
    output wire [31:0] wb_data,        // value written back by this instruction
    output wire        mem_stall,

    // Data from/to dmem
    input  wire [31:0] i_dmem_rdata,
    input  wire        i_dmem_busy,
    output wire        o_dmem_ren,
    output wire        o_dmem_wen,
    output wire [31:0] o_dmem_addr,
    output wire [31:0] o_dmem_wdata,
    output wire [ 3:0] o_dmem_mask
);
    wire [31:0] ReadData;

    mem_control mem_ctrl (
        .i_clk(i_clk),
        .i_rst(i_rst),
        .i_dmem_busy(i_dmem_busy),
        .mem_read(MemRead),
        .mem_write(MemWrite),
        .acc_ok(acc_ok),
        .request_read(o_dmem_ren),
        .request_write(o_dmem_wen),
        .mem_stall(mem_stall)
    );

    Data_Memory data_mem (
        .MemRead(MemRead),
        .funct3(funct3),
        .ALU_result(ALU_result),
        .WriteData(WriteData),
        .load_ok(load_ok),
        .ReadData(ReadData),
        .i_dmem_rdata(i_dmem_rdata),
        .o_dmem_addr(o_dmem_addr),
        .o_dmem_wdata(o_dmem_wdata),
        .o_dmem_mask(o_dmem_mask)
    );

    // Write-back select happens here, so MEM/WB stores a single value.
    WB u_wb (
        .ALU_result(ALU_result),
        .Mem_data(ReadData),
        .MemtoReg(MemRead),
        .WB_data(wb_data)
    );

endmodule
