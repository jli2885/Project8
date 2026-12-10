`default_nettype none

module cache #(
    // Set to 1 for an instruction cache: the write path (write merging,
    // write buffer, write-through) is removed at elaboration time.
    parameter READ_ONLY = 0,
    // Set to 1 when the CPU can say one cycle ahead which address it will
    // present (i_next_addr / i_next_load, see below). The tag / valid read
    // is then done in that earlier cycle and registered, so the request ->
    // hit -> o_busy path no longer contains the tag RAM read. With 0
    // the two extra inputs are ignored and the lookup is purely combinational
    // (the Project 7 behaviour tested by cache_tb).
    parameter EARLY_LOOKUP = 0
) (
    // Global clock.
    input  wire        i_clk,
    // Synchronous active-high reset.
    input  wire        i_rst,
    // External memory interface. See hart interface for details. This
    // interface is nearly identical to the phase 5 memory interface, with the
    // exception that the byte mask (`o_mem_mask`) has been removed. This is
    // no longer needed as the cache will only access the memory at word
    // granularity, and implement masking internally.
    input  wire        i_mem_ready,
    output wire [31:0] o_mem_addr,
    output wire        o_mem_ren,
    output wire        o_mem_wen,
    output wire [31:0] o_mem_wdata,
    input  wire [31:0] i_mem_rdata,
    input  wire        i_mem_valid,
    // Interface to CPU hart. This is nearly identical to the phase 5 hart memory
    // interface, but includes a stall signal (`o_busy`), and the input/output
    // polarities are swapped for obvious reasons.
    //
    // The CPU should use this as a stall signal for both instruction fetch
    // (IF) and memory (MEM) stages, from the instruction or data cache
    // respectively. If a memory request is made (`i_req_ren` for instruction
    // cache, or either `i_req_ren` or `i_req_wen` for data cache), this
    // should be asserted *combinationally* if the request results in a cache
    // miss.
    //
    // In case of a cache miss, the CPU must stall the respective pipeline
    // stage and deassert ren/wen on subsequent cycles, until the cache
    // deasserts `o_busy` to indicate it has serviced the cache miss. However,
    // the CPU must keep the other request lines constant. For example, the
    // CPU should not change the request address while stalling.
    output wire        o_busy,
    // 32-bit read/write address to access from the cache. This should be
    // 32-bit aligned (i.e. the two LSBs should be zero). See `i_req_mask` for
    // how to perform half-word and byte accesses to unaligned addresses.
    input  wire [31:0] i_req_addr,
    // When asserted, the cache should perform a read at the aligned address
    // specified by `i_req_addr` and return the 32-bit word at that address,
    // either immediately (i.e. combinationally) on a cache hit, or
    // synchronously on a cache miss. It is illegal to assert this and
    // `i_dmem_wen` on the same cycle.
    input  wire        i_req_ren,
    // When asserted, the cache should perform a write at the aligned address
    // specified by `i_req_addr` with the 32-bit word provided in
    // `o_req_wdata` (specified by the mask). This is necessarily synchronous,
    // but may either happen on the next clock edge (on a cache hit) or after
    // multiple cycles of latency (cache miss). As the cache is write-through
    // and write-allocate, writes must be applied to both the cache and
    // underlying memory.
    // It is illegal to assert this and `i_dmem_ren` on the same cycle.
    input  wire        i_req_wen,
    // The memory interface expects word (32 bit) aligned addresses. However,
    // the processor supports byte and half-word loads and stores at unaligned and
    // 16-bit aligned addresses, respectively. To support this, the access
    // mask specifies which bytes within the 32-bit word are actually read
    // from or written to memory.
    input  wire [ 3:0] i_req_mask,
    // The 32-bit word to write to memory, if the request is a write
    // (i_req_wen is asserted). Only the bytes corresponding to set bits in
    // the mask should be written into the cache (and to backing memory).
    input  wire [31:0] i_req_wdata,
    // THe 32-bit data word read from memory on a read request.
    output wire [31:0] o_res_rdata,
    // EARLY_LOOKUP = 1 only: i_req_addr takes the value i_next_addr at the
    // next clock edge iff i_next_load is set (i.e. i_next_load is the CPU's
    // enable for the register that drives i_req_addr). Unused otherwise.
    input  wire [31:0] i_next_addr,
    input  wire        i_next_load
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
    localparam  IDLE = 3'd0, 
                LOOKUP = 3'd1, 
                FETCH = 3'd2,
                UPDATE_CACHE = 3'd3, 
                WRITE_MEM = 3'd4;
    
    // Info and data of cache
    //
    // While o_busy is asserted the CPU must hold i_req_addr / i_req_wdata /
    // i_req_mask constant (see the port description above), so the request
    // lines are used directly during LOOKUP / FETCH / WRITE_MEM instead of
    // keeping private copies. Only whether the request was a write has to be
    // remembered, because the CPU may drop i_req_wen after the first cycle.
    reg [2:0] state, next_state;
    reg saved_write, saved_way;
    reg [2:0] fetch_count;
    reg [1:0] fill_word;
    reg [31:0] wb_addr [0:1];
    reg [31:0] wb_data [0:1];
    reg wb_head, wb_tail;
    reg [1:0] wb_count;
    wire wb_valid, wb_full;


    wire [31:0] lookup_addr;
    wire [T-1:0] tag;
    wire [S-1:0] idx;
    wire [1:0] word_idx;
    wire hit0;
    wire hit1;
    wire [S-1:0] rd_idx;
    wire cmp0;
    wire cmp1;
    reg  [T-1:0] snap_tag0;
    reg  [T-1:0] snap_tag1;
    reg          snap_v0;
    reg          snap_v1;
    wire lru_cur;

    // LRU updates are registered and applied one cycle later (only a miss
    // reads the LRU bit, through the bypass in lru_cur), which keeps the
    // hit -> "used" decision off the enables of the per-set LRU flops.
    reg          lru_pend_valid;
    reg  [S-1:0] lru_pend_idx;
    reg          lru_pend_way;
    wire hit;
    wire read_hit;
    wire write_hit;
    wire write_hit_done;
    wire victim;
    wire [31:0] hit_data;
    wire [31:0] saved_data;
    wire request;
    wire capture;
    wire miss;
    wire lookup_miss;
    wire word_received;
    wire fetch_done;
    wire mem_write_done;
    wire write_done;
    wire write_way;
    wire wb_pop;
    wire wb_push;
    wire direct_write;
    wire commit_line;
    wire used;
    wire used_way;
    wire [31:0] old_data;
    wire [31:0] new_data;
    wire [3:0] write_mask;
    wire [31:0] merged_data;
    wire        req_wen;
    wire        data_we;
    wire        data_way;
    wire [S-1:0] data_idx;
    wire [1:0]  data_word;
    wire [31:0] data_wdata;
    wire        pend_hit;
    wire [31:0] rd0;
    wire [31:0] rd1;

    // Registered store-hit write. A write that completes in cycle t
    // (write_done) is written into the data array in cycle t+1, which keeps
    // the tag-compare -> write-enable path out of a single cycle. Reads in
    // cycle t+1 to the same set / word / way are bypassed from this register.
    reg          pend_valid;
    wire         pend_on;      // pend_valid, constant 0 in a read-only cache
    reg          pend_way;
    reg  [S-1:0] pend_idx;
    reg  [1:0]   pend_word;
    reg  [31:0]  pend_data;

    assign req_wen = (READ_ONLY != 0) ? 1'b0 : i_req_wen;
    assign pend_on = (READ_ONLY != 0) ? 1'b0 : pend_valid;

    assign lookup_addr = i_req_addr;
    assign tag = lookup_addr[31:9];
    assign idx = lookup_addr[8:4];
    assign word_idx = lookup_addr[3:2];
    // Tag lookup. With EARLY_LOOKUP the set of the next request is read one
    // cycle early into snap_*: tags / valid only change when a refill
    // commits, and the CPU holds its request (i_next_load = 0) for the whole
    // refill, so the snapshot only has to follow that commit.
    assign rd_idx = (EARLY_LOOKUP != 0) ? i_next_addr[8:4] : idx;
    assign cmp0 = valid[idx][0] && (tags0[rd_idx] == tag);
    assign cmp1 = valid[idx][1] && (tags1[rd_idx] == tag);
    assign hit0 = (EARLY_LOOKUP != 0) ? (snap_v0 && (snap_tag0 == tag)) : cmp0;
    assign hit1 = (EARLY_LOOKUP != 0) ? (snap_v1 && (snap_tag1 == tag)) : cmp1;
    assign hit = hit0 || hit1;
    assign read_hit = (state == IDLE) && i_req_ren && hit;
    assign write_hit = (state == IDLE) && req_wen && hit;
    assign write_hit_done = write_hit && (!wb_full || wb_pop);
    assign lru_cur = (lru_pend_valid && (lru_pend_idx == idx)) ? lru_pend_way : lru[idx];
    assign victim = !valid[idx][0] ? 1'b0 : !valid[idx][1] ? 1'b1 : ~lru_cur;
    assign pend_hit = pend_on && (pend_idx == idx) && (pend_word == word_idx);
    assign rd0 = (pend_hit && !pend_way) ? pend_data : datas0[idx][word_idx];
    assign rd1 = (pend_hit &&  pend_way) ? pend_data : datas1[idx][word_idx];
    assign hit_data = hit0 ? rd0 : rd1;
    assign saved_data = saved_way ? rd1 : rd0;
    assign request = i_req_ren || req_wen;
    assign capture = miss || (write_hit && !write_hit_done);
    assign miss = (state == IDLE) && request && !hit;
    assign lookup_miss = state == LOOKUP && !hit;
    assign word_received = (state == FETCH) && i_mem_valid &&
                           (fetch_count > {1'b0, fill_word});
    assign fetch_done = word_received && fill_word == 2'd3;
    assign mem_write_done = (READ_ONLY == 0) && !i_rst && (state == WRITE_MEM) && !wb_valid && i_mem_ready;
    assign write_done = write_hit_done || mem_write_done;
    assign write_way = (state == IDLE) ? hit1 : saved_way;
    assign wb_valid = (READ_ONLY != 0) ? 1'b0 : (wb_count != 2'd0);
    assign wb_full = (wb_count == 2'd2);
    assign wb_pop = wb_valid && i_mem_ready && !i_rst;
    assign direct_write = write_hit && !wb_valid && i_mem_ready;
    assign wb_push =write_hit_done && !direct_write;
    assign commit_line = fetch_done;
    assign used = read_hit || write_hit_done || ((state == LOOKUP) && hit && !saved_write) || commit_line || mem_write_done;
    assign used_way = (commit_line || mem_write_done) ? saved_way : hit1;
    assign old_data = (state == IDLE) ? hit_data : saved_data;
    assign new_data = i_req_wdata;
    assign write_mask = i_req_mask;
    assign merged_data = {
        write_mask[3] ? new_data[31:24] : old_data[31:24],
        write_mask[2] ? new_data[23:16] : old_data[23:16],
        write_mask[1] ? new_data[15:8]  : old_data[15:8],
        write_mask[0] ? new_data[7:0]   : old_data[7:0]
    };

    assign o_busy = !i_rst && ((state != IDLE) || capture);
    // Only meaningful on a hit (the CPU ignores it otherwise).
    assign o_res_rdata = hit_data;
    assign o_mem_ren = !i_rst && i_mem_ready && (state == FETCH) && (fetch_count != 3'd4) && !wb_valid;
    assign o_mem_wen = !i_rst && i_mem_ready && (wb_valid || (state == WRITE_MEM) || (write_hit && !wb_valid));
    assign o_mem_addr = wb_valid ? wb_addr[wb_head] : (state == FETCH) ? {i_req_addr[31:4], fetch_count[1:0], 2'b00} :
                                                      i_req_addr;
    assign o_mem_wdata = wb_valid ? wb_data[wb_head] : merged_data;

    // Single data-array write port shared by refill words and the registered
    // store write. They never collide: pend_valid is only set in the cycle
    // after IDLE / WRITE_MEM completed a write, and the cache is then in IDLE,
    // while refill words only arrive in FETCH.
    assign data_we    = word_received || pend_on;
    assign data_way   = word_received ? saved_way : pend_way;
    assign data_idx   = word_received ? idx       : pend_idx;
    assign data_word  = word_received ? fill_word : pend_word;
    assign data_wdata = word_received ? i_mem_rdata : pend_data;

    always @(posedge i_clk) begin
        if (i_rst)
            pend_valid <= 1'b0;
        else
            pend_valid <= write_done;
    end

    // The payload is captured every cycle; only pend_valid says whether the
    // previous cycle actually completed a write.
    always @(posedge i_clk) begin
        pend_way  <= write_way;
        pend_idx  <= idx;
        pend_word <= word_idx;
        pend_data <= merged_data;
    end

    always @(posedge i_clk) begin
        lru_pend_valid <= !i_rst && used;
        lru_pend_idx   <= idx;
        lru_pend_way   <= used_way;
    end

    always @(posedge i_clk) begin
        if (i_rst) begin
            snap_v0 <= 1'b0;
            snap_v1 <= 1'b0;
        end else if (i_next_load) begin
            snap_v0 <= valid[rd_idx][0];
            snap_v1 <= valid[rd_idx][1];
        end else if (commit_line) begin
            // The refilled line belongs to the (held) current request.
            snap_v0 <= snap_v0 || !saved_way;
            snap_v1 <= snap_v1 ||  saved_way;
        end
    end

    always @(posedge i_clk) begin
        if (i_next_load) begin
            snap_tag0 <= tags0[rd_idx];
            snap_tag1 <= tags1[rd_idx];
        end else if (commit_line) begin
            if (!saved_way)
                snap_tag0 <= tag;
            if (saved_way)
                snap_tag1 <= tag;
        end
    end

    // FSM
    always @(*) begin
        case (state)
            IDLE: 
                next_state = miss ? FETCH : (capture ? LOOKUP : IDLE);
            LOOKUP: 
                next_state = hit ? (saved_write ? WRITE_MEM : IDLE) : FETCH;
            FETCH: 
                next_state = fetch_done ? (saved_write ? WRITE_MEM : IDLE) : FETCH;
            UPDATE_CACHE: 
                next_state = saved_write ? WRITE_MEM : IDLE;
            WRITE_MEM: 
                next_state = mem_write_done ? IDLE : WRITE_MEM;
            default: 
                next_state = IDLE;
        endcase
    end

    // generate the part of cache table: valid, lru
    genvar g;
    generate
        for (g = 0; g < DEPTH; g = g + 1) begin : metadata_ctrl
            localparam [S-1:0] SET_INDEX = g;
            wire selected = (idx == SET_INDEX);
            always @(posedge i_clk) begin
                // The victim is not invalidated when its refill starts: the
                // cache stays busy in FETCH until commit_line, and nothing
                // reads valid[] for this set in between.
                valid[g][0] <= i_rst ? 1'b0 : (commit_line && selected && !saved_way) ? 1'b1 : valid[g][0];
                valid[g][1] <= i_rst ? 1'b0 : (commit_line && selected &&  saved_way) ? 1'b1 : valid[g][1];
                lru[g] <= i_rst ? 1'b0 :
                          (lru_pend_valid && (lru_pend_idx == SET_INDEX)) ? lru_pend_way : lru[g];
            end
        end
    endgenerate

    // Data initialization and updates
    always @(posedge i_clk) begin
        if (i_rst) begin
            state <= IDLE;
            saved_write <= 1'b0;
            saved_way <= 1'b0;
            fetch_count <= 3'd0;
            fill_word <= 2'b0;
            wb_head <= 1'b0;
            wb_tail <= 1'b0;
            wb_count <= 2'd0;
        end else begin
            state <= next_state;
            // saved_write / saved_way are only used outside IDLE, and IDLE is
            // only left through capture / miss, so in IDLE they can simply be
            // loaded every cycle (no dependence on the tag compare).
            saved_write <= (state == IDLE) ? req_wen : saved_write;
            saved_way <= (state == IDLE) ? victim : (state == LOOKUP) ? (hit ? hit1 : victim) : saved_way;
            // The refill counters are only used in FETCH, which is always
            // entered from IDLE / LOOKUP: clear them in every other state.
            fill_word <= (state != FETCH) ? 2'd0 : (word_received && !fetch_done) ? fill_word + 2'd1 : fill_word;
            wb_head <= wb_pop ? ~wb_head : wb_head;
            wb_tail <= wb_push ? ~wb_tail : wb_tail;
            wb_count <= (wb_push && !wb_pop) ? wb_count + 2'd1 :
                        (wb_pop && !wb_push) ? wb_count - 2'd1 : wb_count;
            // The tail slot is free unless the buffer is full (and not
            // draining), so it can be written every such cycle; only the
            // pointers and the count depend on the push itself.
            if (!wb_full || wb_pop) begin
                wb_addr[wb_tail] <= i_req_addr;
                wb_data[wb_tail] <= merged_data;
            end
            fetch_count <= (state != FETCH) ? 3'd0 : o_mem_ren ? fetch_count + 3'd1 : fetch_count;
            if (data_we && !data_way)
                datas0[data_idx][data_word] <= data_wdata;
            if (data_we && data_way)
                datas1[data_idx][data_word] <= data_wdata;
            if (commit_line && !saved_way)
                tags0[idx] <= tag;
            if (commit_line && saved_way)
                tags1[idx] <= tag;
        end
    end
endmodule

`default_nettype wire
