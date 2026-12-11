module IF #(
    parameter RESET_ADDR = 32'h00000000,
    // 1: predict every conditional branch taken
    // 0: predict backward branches taken, forward not taken (BTFN)
    parameter PREDICT_ALL_TAKEN = 0
)(
    input i_clk,
    input i_rst,
    input PCsrc,
    input if_stall,
    input i_imem_busy,
    input [31:0] i_imem_rdata,
    input [31:0] target_pc,

    output wire [31:0] o_imem_raddr,
    output wire o_imem_ren,
    output wire [31:0] PC_4,
    output reg [31:0] PC,
    output wire [31:0] inst,
    output wire inst_valid,
    output wire pred_taken
);
    // Instruction Fetch Control
    reg request_pending;
    reg discard_response;
    reg [31:0] saved_addr;

    // Instruction Buffer
    reg [31:0] inst_buffer;
    reg buffer_valid;

    // Internal Control Signals
    wire request_fire;
    wire miss_complete;
    wire inst_fire;

    // PC + 4 ADDER
    assign PC_4 = PC + 32'd4;

    // Static Branch Prediction (predecode the fetched instruction)
    wire [6:0] pd_opcode;
    wire pd_is_branch;
    wire pd_is_jal;
    wire [31:0] pd_imm_b;
    wire [31:0] pd_imm_j;
    wire [31:0] pred_target;

    assign pd_opcode = inst[6:0];
    assign pd_is_branch = (pd_opcode == 7'b1100011);
    assign pd_is_jal = (pd_opcode == 7'b1101111);
    assign pd_imm_b = {{20{inst[31]}}, inst[7], inst[30:25], inst[11:8], 1'b0};
    assign pd_imm_j = {{12{inst[31]}}, inst[19:12], inst[20], inst[30:21], 1'b0};

    // JAL is always taken; branches per PREDICT_ALL_TAKEN
    assign pred_taken = inst_valid && (pd_is_jal ||
                        (pd_is_branch && (PREDICT_ALL_TAKEN ? 1'b1 : inst[31])));
    assign pred_target = PC + (pd_is_jal ? pd_imm_j : pd_imm_b);

    // Instruction Memory Address
    assign o_imem_raddr = request_pending ? saved_addr : PC;

    // Instruction Memory Request
    assign request_fire = !i_rst && !request_pending && !buffer_valid && !if_stall && !PCsrc;

    assign o_imem_ren = request_fire;

    //assign miss_complete = request_pending && !i_imem_busy;

    // Instruction Memory Response
    //assign response_fire = request_pending && i_imem_busy;

    assign miss_complete = request_pending && !i_imem_busy;

    // Instruction Output
    assign inst = buffer_valid ? inst_buffer : i_imem_rdata;

    assign inst_valid = !i_rst && !PCsrc && (buffer_valid || (request_fire && !i_imem_busy) || (miss_complete && !discard_response));

    // Instruction Accepted by IF/ID
    assign inst_fire = inst_valid && !if_stall;

    // PC Register
    always @(posedge i_clk) begin
        if (i_rst)
            PC <= RESET_ADDR;
        else if (PCsrc)
            PC <= target_pc;
        else if (inst_fire)
            PC <= pred_taken ? pred_target : PC_4;
    end

    // Memory Request Tracking
    always @(posedge i_clk) begin
        if (i_rst) begin
            request_pending <= 1'b0;
            discard_response <= 1'b0;
            saved_addr <= RESET_ADDR;
        end
        else if (request_pending) begin
            if (miss_complete)begin
                request_pending <= 1'b0;
                discard_response <= 1'b0;
            end else if (PCsrc) begin
                //request_pending <= 1'b0;
                discard_response <= 1'b1;
            end
        end else begin
            discard_response <= 1'b0;
            if (request_fire && i_imem_busy) begin
                request_pending <= 1'b1;
                saved_addr <= PC;
            end
        end
    end

    // Instruction Buffer
    always @(posedge i_clk) begin
        if (i_rst) begin
            inst_buffer <= 32'b0;
            buffer_valid <= 1'b0;
        end else if (PCsrc) begin
            buffer_valid <= 1'b0;
        end else if (miss_complete && !discard_response && if_stall) begin
            inst_buffer <= i_imem_rdata;
            buffer_valid <= 1'b1;
        end else if (inst_fire) begin
            buffer_valid <= 1'b0;
        end
    end

endmodule
