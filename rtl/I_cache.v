`default_nettype none

module I_cache (
    // Global clock.
    input  wire        i_clk,
    // Synchronous active-high reset.
    input  wire        i_rst,
    input  wire        i_mem_ready,
    output wire [31:0] o_mem_addr,
    output wire        o_mem_ren,
    input  wire [31:0] i_mem_rdata,
    input  wire        i_mem_valid,

    output wire        o_busy,
    input  wire [31:0] i_req_addr,
    input  wire        i_req_ren,
    output wire [31:0] o_res_rdata
);
    // These parameters are equivalent to those provided in the project
    // 6 specification. Feel free to use them, but hardcoding these numbers
    // rather than using the localparams is also permitted, as long as the
    // same values are used (and consistent with the project specification).
    //
    // 32 sets * 2 ways per set * 16 bytes per way = 1K cache
    localparam O = 4;            // 4 bit offset => 16 byte cache line
    localparam S = 5;            // 5 bit set index => 32 sets
    // ** and / are course-rules-banned (real hardware power/divide
    // operators synthesize poorly); O and S are fixed per the note above,
    // so these are equivalent shift-based constant expressions, not a
    // behavior change.
    localparam DEPTH = 1 << S;   // 32 sets
    localparam W = 2;            // 2 way set associative, NMRU
    localparam T = 32 - O - S;   // 23 bit tag
    localparam D = (1 << O) >> 2; // 16 bytes per line / 4 bytes per word = 4 words per line

    // The following memory arrays model the cache structure. As this is
    // an internal implementation detail, you are *free* to modify these
    // arrays as you please.

    // Backing memory, modeled as two separate ways.
    reg [   31:0] datas0 [DEPTH - 1:0][D - 1:0];
    reg [   31:0] datas1 [DEPTH - 1:0][D - 1:0];
    reg [T - 1:0] tags0  [DEPTH - 1:0];
    reg [T - 1:0] tags1  [DEPTH - 1:0];
    reg [1:0] valid [DEPTH - 1:0];
    reg       lru   [DEPTH - 1:0];

    // enum states
    localparam  IDLE = 2'd0, 
                FETCH = 2'd1,
                PREFETCH = 2'd2;
    
    // Info and data of cache
    reg [1:0] state, next_state;
    reg [31:0] saved_addr;
    reg saved_way;
    reg [2:0] fetch_count;
    reg [1:0] fill_word;

    reg pending;
    reg [31:0] pending_addr;

    wire [31:0] lookup_addr;
    wire [T-1:0] tag;
    wire [S-1:0] idx;
    wire [1:0] word_idx;

    wire hit0;
    wire hit1;
    wire hit;
    wire read_hit;
    wire victim;

    wire [31:0] hit_data;
    wire request;
    wire capture;
    wire miss;

    wire start_refill;
    wire word_received;
    wire fetch_done;
    wire commit_line;

    wire [S-1:0] refill_idx;
    wire [T-1:0] refill_tag;

    wire [31:0] start_addr;
    wire [S-1:0] start_idx;
    wire start_way;

    wire [31:0] prefetch_addr;
    wire [S-1:0] prefetch_idx;
    wire [T-1:0] prefetch_tag;

    wire prefetch_hit0;
    wire prefetch_hit1;
    wire prefetch_hit;
    wire prefetch_victim;
    wire prefetch_miss;
    wire prefetch_start;

    assign lookup_addr = (state == FETCH) ? saved_addr : pending ? pending_addr : i_req_addr;
    assign tag = lookup_addr[31:9];
    assign idx = lookup_addr[8:4];
    assign word_idx = lookup_addr[3:2];
    assign hit0 = valid[idx][0] && (tags0[idx] == tag);
    assign hit1 = valid[idx][1] && (tags1[idx] == tag);
    assign hit = hit0 || hit1;
    assign request = i_req_ren || pending;
    assign read_hit = ((state == IDLE) || ((state == PREFETCH) && !pending)) && request && hit;
    assign victim = !valid[idx][0] ? 1'b0 : !valid[idx][1] ? 1'b1 : ~lru[idx];
    assign hit_data = hit0 ? datas0[idx][word_idx] : datas1[idx][word_idx];
    assign miss = (state == IDLE) && request && !hit;
    assign capture = miss;
    
    assign prefetch_addr = {lookup_addr[31:4], 4'b0000} + 32'd16;
    assign prefetch_tag = prefetch_addr[31:9];
    assign prefetch_idx = prefetch_addr[8:4];

    assign prefetch_hit0 = valid[prefetch_idx][0] && (tags0[prefetch_idx] == prefetch_tag);
    assign prefetch_hit1 = valid[prefetch_idx][1] && (tags1[prefetch_idx] == prefetch_tag);
    assign prefetch_hit = prefetch_hit0 || prefetch_hit1;
    assign prefetch_victim = !valid[prefetch_idx][0] ? 1'b0 : !valid[prefetch_idx][1] ? 1'b1 : ~lru[prefetch_idx];

    assign prefetch_start = (state == IDLE) && read_hit && !pending && !prefetch_hit;
    assign prefetch_miss = (state == PREFETCH) && i_req_ren && !pending && !hit;

    assign start_refill = miss || prefetch_start;
    assign start_idx = start_addr[8:4];
    assign start_addr = prefetch_start ? prefetch_addr : lookup_addr;
    assign start_way = prefetch_start ? prefetch_victim : victim;
    assign refill_idx = saved_addr[8:4];
    assign refill_tag = saved_addr[31:9];

    assign word_received = ((state == FETCH) || (state == PREFETCH)) && i_mem_valid &&
                           (fetch_count > {1'b0, fill_word});
    assign fetch_done = word_received && fill_word == 2'd3;
    
    assign commit_line = fetch_done;

    assign o_busy = !i_rst && ((state == FETCH) || capture || prefetch_miss || ((state == PREFETCH) && pending));
    assign o_res_rdata = hit ? hit_data : 32'b0;
    assign o_mem_ren = !i_rst && i_mem_ready && ((state == FETCH) || (state == PREFETCH)) && (fetch_count != 3'd4);
    assign o_mem_addr = ((state == FETCH) || (state == PREFETCH)) ? {saved_addr[31:4], fetch_count[1:0], 2'b00} : i_req_addr;
    
    // FSM
    always @(*) begin
        case (state)
            IDLE: 
                next_state = miss ? FETCH : prefetch_start ? PREFETCH : IDLE;
            FETCH: 
                next_state = fetch_done ? IDLE : FETCH;
            PREFETCH:
                next_state = fetch_done ? IDLE : PREFETCH;
            default: 
                next_state = IDLE;
        endcase
    end

    // generate the part of cache table: valid, lru
    genvar g;
    generate
        for (g = 0; g < DEPTH; g = g + 1) begin : metadata_ctrl
            localparam [S-1:0] SET_INDEX = g;
            wire selected;
            wire start_selected;
            wire refill_selected;
            
            assign selected = (idx == SET_INDEX);
            assign start_selected = (start_idx == SET_INDEX);
            assign refill_selected = (refill_idx == SET_INDEX);

            always @(posedge i_clk) begin
                valid[g][0] <= i_rst ? 1'b0 : (start_refill && start_selected && !start_way) ? 1'b0 :
                                              (commit_line && refill_selected && !saved_way) ? 1'b1 : valid[g][0];
                valid[g][1] <= i_rst ? 1'b0 : (start_refill && start_selected && start_way) ? 1'b0 : 
                                              (commit_line && refill_selected && saved_way) ? 1'b1 : valid[g][1];
                lru[g] <= i_rst ? 1'b0 : (read_hit && selected) ? hit1 : (commit_line && refill_selected) ? saved_way : lru[g];
            end
        end
    endgenerate

    // Data initialization and updates
    always @(posedge i_clk) begin
        if (i_rst) begin
            state <= IDLE;
            saved_addr <= 32'b0;
            saved_way <= 1'b0;
            fetch_count <= 3'd0;
            fill_word <= 2'b0;
            pending <= 1'b0;
            pending_addr <= 32'b0;
        end else begin
            state <= next_state;
            if(prefetch_miss)begin
                pending <= 1'b1;
                pending_addr <= i_req_addr;
            end else if((state == IDLE) && pending)begin
                pending <= 1'b0;
            end
            saved_addr <= start_refill ? start_addr : saved_addr;
            saved_way <= start_refill ? start_way : saved_way;
            fill_word <= start_refill ? 2'd0 : (word_received && !fetch_done) ? fill_word + 2'd1 : fill_word;
            fetch_count <= start_refill ? 3'd0 : o_mem_ren ? fetch_count + 3'd1 : fetch_count;
            if (word_received && !saved_way) 
                datas0[refill_idx][fill_word] <= i_mem_rdata;
            if (word_received && saved_way) 
                datas1[refill_idx][fill_word] <= i_mem_rdata;
            if (commit_line && !saved_way)
                tags0[refill_idx] <= refill_tag;
            if (commit_line && saved_way)
                tags1[refill_idx] <= refill_tag;
        end
    end
endmodule

`default_nettype wire
