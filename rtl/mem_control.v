module mem_control (
    input wire i_clk,
    input wire i_rst,

    input wire i_dmem_busy,

    input wire mem_read,
    input wire mem_write,
    input wire access_valid,
    input wire misaligned,

    output wire request_read,
    output wire request_write,
    output wire response_fire,
    output wire mem_stall
);

    reg request_pending;
    wire legal_access;
    wire request_fire;

    // Memory access legality signal
    assign legal_access = (mem_read ^ mem_write) && access_valid && !misaligned;

    // Send a request only once
    assign request_fire = !i_rst && !request_pending && legal_access;
    assign request_read = request_fire && mem_read;
    assign request_write = request_fire && mem_write;

    // Both Load and Store receive a completion response
    assign response_fire = !i_rst && legal_access && !i_dmem_busy && mem_read;

    // Release stall in the response cycle
    assign mem_stall = legal_access && !i_rst && i_dmem_busy;

    always @(posedge i_clk) begin
        if (i_rst) begin
            request_pending <= 1'b0;
        end else if (request_pending) begin
            if(!i_dmem_busy)
                request_pending <= 1'b0;
        end else if (request_read && i_dmem_busy) begin
            request_pending <= 1'b1;
        end
    end

endmodule
