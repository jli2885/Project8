module mem_control (
    input  wire i_clk,
    input  wire i_rst,

    input  wire i_dmem_busy,

    input  wire mem_read,
    input  wire mem_write,
    input  wire acc_ok,           // valid, legal, aligned access (registered)

    output wire request_read,
    output wire request_write,
    output wire mem_stall
);

    reg  request_pending;
    wire request_fire;

    // Memory access legality signal
    // Send a read request only once
    assign request_fire  = !i_rst && !request_pending && acc_ok;
    assign request_read  = request_fire && mem_read;
    assign request_write = request_fire && mem_write;

    // Release stall in the response cycle
    assign mem_stall = acc_ok && !i_rst && i_dmem_busy;

    always @(posedge i_clk) begin
        if (i_rst) begin
            request_pending <= 1'b0;
        end else if (request_pending) begin
            if (!i_dmem_busy)
                request_pending <= 1'b0;
        end else if (request_read && i_dmem_busy) begin
            request_pending <= 1'b1;
        end
    end

endmodule
