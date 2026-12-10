module IF #(
    parameter RESET_ADDR = 32'h00000000
)(
    input  wire        i_clk,
    input  wire        i_rst,
    input  wire        PCsrc,
    input  wire        if_stall,
    input  wire        i_imem_busy,
    input  wire [31:0] i_imem_rdata,
    input  wire [31:0] target_pc,

    output wire [31:0] o_imem_raddr,
    output wire        o_imem_ren,
    output wire [31:0] PC_4,
    output wire [31:0] PC,             // address of the instruction in `inst`
    output wire [31:0] inst,
    output wire        inst_valid
);
    // Address of the next fetch request. It advances as soon as a request
    // fires (hit or miss): the word at the old address is always delivered
    // later (now, from the buffer, or when the miss completes) unless a
    // redirect discards it, so the PC update does not wait for the I-cache
    // hit / miss result.
    reg [31:0] fetch_pc;

    // Instruction Fetch Control
    reg        request_pending;
    reg        discard_response;
    reg [31:0] saved_addr;

    // Instruction Buffer (holds one fetched instruction while IF is stalled)
    reg [31:0] inst_buffer;
    reg        buffer_valid;

    // Internal Control Signals
    wire request_fire;
    wire miss_complete;
    wire response;
    wire inst_fire;

    // PC + 4 ADDER
    assign PC_4 = fetch_pc + 32'd4;

    // Instruction Memory Address: the outstanding miss, else the next fetch.
    assign o_imem_raddr = request_pending ? saved_addr : fetch_pc;

    // saved_addr holds the address of a missed or buffered instruction, so
    // the delivered instruction's address is either saved_addr or fetch_pc.
    assign PC = (request_pending || buffer_valid) ? saved_addr : fetch_pc;

    // Instruction Memory Request
    //
    // A request is issued whenever the fetch slot is free. It depends only on
    // IF-local state, not on the pipeline stall or on the branch decision in
    // EX, which keeps those late signals off the I-cache lookup/miss path.
    // A hit that arrives while IF is stalled goes into the buffer; a response
    // that arrives with (or after) a redirect is dropped.
    assign request_fire = !i_rst && !request_pending && !buffer_valid;
    assign o_imem_ren   = request_fire;

    assign miss_complete = request_pending && !i_imem_busy;

    // An instruction word arrives from the cache this cycle
    assign response = (request_fire && !i_imem_busy) || (miss_complete && !discard_response);

    // Instruction Output
    assign inst       = buffer_valid ? inst_buffer : i_imem_rdata;
    assign inst_valid = !i_rst && !PCsrc && (buffer_valid || response);

    // Instruction Accepted by IF/ID
    assign inst_fire = inst_valid && !if_stall;

    // Fetch PC Register
    always @(posedge i_clk) begin
        if (i_rst)
            fetch_pc <= RESET_ADDR;
        else if (PCsrc)
            fetch_pc <= target_pc;
        else if (request_fire)
            fetch_pc <= PC_4;
    end

    // Memory Request Tracking
    always @(posedge i_clk) begin
        if (i_rst) begin
            request_pending  <= 1'b0;
            discard_response <= 1'b0;
        end else if (request_pending) begin
            if (miss_complete) begin
                request_pending  <= 1'b0;
                discard_response <= 1'b0;
            end else if (PCsrc) begin
                discard_response <= 1'b1;
            end
        end else if (request_fire && i_imem_busy) begin
            // Miss: the refill continues even if this fetch was on the
            // wrong path; its result is then discarded.
            request_pending  <= 1'b1;
            discard_response <= PCsrc;
        end else begin
            discard_response <= 1'b0;
        end
    end

    // Capture the fetch address every cycle the fetch slot is free (no miss
    // outstanding, nothing buffered), so the 32-bit load enable does not wait
    // for the cache's hit/miss result. It then holds the address of the
    // missed instruction, or of the buffered one.
    always @(posedge i_clk) begin
        if (!request_pending && !buffer_valid)
            saved_addr <= fetch_pc;
    end

    // Instruction Buffer
    always @(posedge i_clk) begin
        if (i_rst) begin
            buffer_valid <= 1'b0;
        end else if (PCsrc) begin
            buffer_valid <= 1'b0;
        end else if (response && if_stall) begin
            buffer_valid <= 1'b1;
        end else if (inst_fire) begin
            buffer_valid <= 1'b0;
        end
    end

    // Same idea: the buffer data loads whenever the buffer is empty; only
    // buffer_valid depends on the response.
    always @(posedge i_clk) begin
        if (!buffer_valid)
            inst_buffer <= i_imem_rdata;
    end

endmodule
