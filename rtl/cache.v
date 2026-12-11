`default_nettype none

module cache (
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
    output wire [31:0] o_res_rdata
);
    // 16 sets * 4 ways * 16 bytes = 1 KB cache.
    localparam O = 4;
    localparam S = 4;
    localparam DEPTH = 1 << S;
    localparam W = 4;
    localparam T = 32 - O - S;
    localparam D = (1 << O) >> 2;

    reg [31:0] datas0 [DEPTH - 1:0][D - 1:0];
    reg [31:0] datas1 [DEPTH - 1:0][D - 1:0];
    reg [31:0] datas2 [DEPTH - 1:0][D - 1:0];
    reg [31:0] datas3 [DEPTH - 1:0][D - 1:0];
    reg [T-1:0] tags0 [DEPTH - 1:0];
    reg [T-1:0] tags1 [DEPTH - 1:0];
    reg [T-1:0] tags2 [DEPTH - 1:0];
    reg [T-1:0] tags3 [DEPTH - 1:0];
    reg [W-1:0] valid [DEPTH - 1:0];
    reg [5:0] lru [DEPTH - 1:0];

    // enum states
    localparam  IDLE = 2'd0, 
                LOOKUP = 2'd1, 
                FETCH = 2'd2,
                WRITE_MEM = 2'd3;
    
    // Info and data of cache
    reg [1:0] state, next_state;
    reg [31:0] saved_addr, saved_wdata;
    reg [3:0] saved_mask;
    reg saved_write;
    reg [1:0] saved_way;
    reg [2:0] fetch_count;
    reg [1:0] fill_word;
    reg released;
    reg pend_ren;
    reg pend_wen;
    reg [31:0] wb_addr [0:1];
    reg [31:0] wb_data [0:1];
    reg wb_head, wb_tail;
    reg [1:0] wb_count;
    wire wb_valid, wb_full;


    wire [31:0] lookup_addr;
    wire [T-1:0] tag;
    wire [S-1:0] idx;
    wire [1:0] word_idx;
    wire [S-1:0] refill_idx;
    wire [T-1:0] refill_tag;
    wire [31:0] way_data0, way_data1, way_data2, way_data3;
    wire other_read_ready, other_read_hit, background_read_hit;
    wire [S-1:0] lru_idx;
    wire [S-1:0] data_write_idx;
    wire [1:0] data_write_word, data_write_way;
    wire [31:0] data_write_value;
    wire data_write_enable;
    wire hit0;
    wire hit1;
    wire hit2;
    wire hit3;
    wire [1:0] hit_way;
    wire hit;
    wire read_hit;
    wire write_hit;
    wire write_hit_done;
    wire [1:0] victim;
    wire [31:0] hit_data;
    wire [31:0] saved_data;
    wire request;
    wire capture;
    wire miss;
    wire lookup_miss;
    wire start_refill;
    wire word_received;
    wire fetch_done;
    wire req_ren;
    wire req_wen;
    wire early_restart;
    wire [1:0] req_word;
    wire fill_same_line;
    wire fill_word_ready;
    wire fill_released;
    wire fill_ready;
    wire fill_hit;
    wire [31:0] fill_array_data;
    wire [31:0] fill_data;
    wire mem_write_done;
    wire write_done;
    wire [1:0] write_way;
    wire wb_pop;
    wire wb_push;
    wire direct_write;
    wire commit_line;
    wire used;
    wire [1:0] used_way;
    wire [31:0] old_data;
    wire [31:0] new_data;
    wire [3:0] write_mask;
    wire [31:0] merged_data;
    

    assign lookup_addr = ((state == IDLE) || fill_released) ? i_req_addr : saved_addr;
    assign refill_idx = saved_addr[7:4];
    assign refill_tag = saved_addr[31:8];
    assign tag = lookup_addr[31:8];
    assign idx = lookup_addr[7:4];
    assign word_idx = lookup_addr[3:2];
    assign hit0 = valid[idx][0] && (tags0[idx] == tag);
    assign hit1 = valid[idx][1] && (tags1[idx] == tag);
    assign hit2 = valid[idx][2] && (tags2[idx] == tag);
    assign hit3 = valid[idx][3] && (tags3[idx] == tag);
    assign hit = hit0 || hit1 || hit2 || hit3;
    assign hit_way = hit0 ? 2'd0 : hit1 ? 2'd1 : hit2 ? 2'd2 : 2'd3;
    assign req_ren = i_req_ren || pend_ren;
    assign req_wen = i_req_wen || pend_wen;
    assign read_hit = (state == IDLE) && req_ren && hit;
    assign write_hit = (state == IDLE) && req_wen && hit;
    assign write_hit_done = write_hit && (!wb_full || wb_pop);
    assign victim = !valid[idx][0] ? 2'd0 :
                    !valid[idx][1] ? 2'd1 :
                    !valid[idx][2] ? 2'd2 :
                    !valid[idx][3] ? 2'd3 :
                    (!lru[idx][0] && !lru[idx][1] && !lru[idx][2]) ? 2'd0 :
                    ( lru[idx][0] && !lru[idx][3] && !lru[idx][4]) ? 2'd1 :
                    ( lru[idx][1] &&  lru[idx][3] && !lru[idx][5]) ? 2'd2 :
                    2'd3;
    assign way_data0 = datas0[idx][word_idx];
    assign way_data1 = datas1[idx][word_idx];
    assign way_data2 = datas2[idx][word_idx];
    assign way_data3 = datas3[idx][word_idx];
    assign hit_data = hit0 ? way_data0 : hit1 ? way_data1 :
                      hit2 ? way_data2 : way_data3;
    assign saved_data = saved_way[1] ?
                       (saved_way[0] ? way_data3 : way_data2) :
                       (saved_way[0] ? way_data1 : way_data0);
    assign request = req_ren || req_wen;
    assign capture = miss || (write_hit && !write_hit_done);
    assign miss = (state == IDLE) && request && !hit;
    assign lookup_miss = state == LOOKUP && !hit;
    assign start_refill = miss || lookup_miss;
    assign word_received = (state == FETCH) && i_mem_valid &&
                           (fetch_count > {1'b0, fill_word});
    assign fetch_done = word_received && fill_word == 2'd3;
    assign early_restart = word_received && !saved_write && !released && (fill_word == saved_addr[3:2]);

    assign req_word = i_req_addr[3:2];
    assign fill_same_line = (i_req_addr[31:4] == saved_addr[31:4]);
    assign fill_word_ready = (req_word < fill_word) || (word_received && (req_word == fill_word));
    assign fill_released = (state == FETCH) && released;
    assign fill_ready = fill_released && fill_same_line && fill_word_ready;
    assign fill_hit = fill_ready && req_ren && !req_wen;
    assign fill_array_data = saved_data;
    assign other_read_ready = fill_released && !fill_same_line && hit;
    assign other_read_hit = other_read_ready && req_ren && !req_wen;
    assign background_read_hit = fill_hit || other_read_hit;
    assign fill_data = (word_received && (req_word == fill_word)) ? i_mem_rdata : fill_array_data;
    assign mem_write_done = !i_rst && (state == WRITE_MEM) && !wb_valid && i_mem_ready;
    assign write_done = write_hit_done || mem_write_done;
    assign write_way = (state == IDLE) ? hit_way : saved_way;
    assign wb_valid = (wb_count != 2'd0);
    assign wb_full = (wb_count == 2'd2);
    assign wb_pop = wb_valid && i_mem_ready && !i_rst;
    assign direct_write = write_hit && !wb_valid && i_mem_ready;
    assign wb_push =write_hit_done && !direct_write;
    assign commit_line = fetch_done;
    assign used = read_hit || write_hit_done || ((state == LOOKUP) && hit && !saved_write) ||
                  start_refill || mem_write_done || other_read_hit || fill_hit;
    assign used_way = start_refill ? victim :
                      (mem_write_done || fill_hit) ? saved_way : hit_way;
    assign lru_idx = idx;
    assign data_write_enable = word_received || write_done;
    assign data_write_idx = word_received ? refill_idx : idx;
    assign data_write_word = word_received ? fill_word : word_idx;
    assign data_write_way = word_received ? saved_way : write_way;
    assign data_write_value = word_received ? i_mem_rdata : merged_data;
    assign old_data = (state == IDLE) ? hit_data : saved_data;
    assign new_data = (state == IDLE) ? i_req_wdata : saved_wdata;
    assign write_mask = (state == IDLE) ? i_req_mask : saved_mask;
    assign merged_data = {
        write_mask[3] ? new_data[31:24] : old_data[31:24],
        write_mask[2] ? new_data[23:16] : old_data[23:16],
        write_mask[1] ? new_data[15:8]  : old_data[15:8],
        write_mask[0] ? new_data[7:0]   : old_data[7:0]
    };

    assign o_busy = !i_rst && (((state != IDLE) && !early_restart && !fill_released) ||
                              (fill_released && request && !background_read_hit) || capture);
    assign o_res_rdata = early_restart ? i_mem_rdata : fill_ready ? fill_data : hit ? hit_data : 32'b0;
    assign o_mem_ren = !i_rst && i_mem_ready && (state == FETCH) && (fetch_count != 3'd4) && !wb_valid;
    assign o_mem_wen = !i_rst && i_mem_ready && (wb_valid || (state == WRITE_MEM) || (write_hit && !wb_valid));
    assign o_mem_addr = wb_valid ? wb_addr[wb_head] : (state == FETCH) ? {saved_addr[31:4], fetch_count[1:0], 2'b00} :
                                                      (state == WRITE_MEM) ? saved_addr : i_req_addr;
    assign o_mem_wdata = wb_valid ? wb_data[wb_head] : merged_data;

    // FSM
    always @(*) begin
        case (state)
            IDLE: 
                next_state = miss ? FETCH : (capture ? LOOKUP : IDLE);
            LOOKUP: 
                next_state = hit ? (saved_write ? WRITE_MEM : IDLE) : FETCH;
            FETCH: 
                next_state = fetch_done ? (saved_write ? WRITE_MEM : IDLE) : FETCH;
            WRITE_MEM: 
                next_state = mem_write_done ? IDLE : WRITE_MEM;
            default: 
                next_state = IDLE;
        endcase
    end

    genvar g, w;
    generate
        for (g = 0; g < DEPTH; g = g + 1) begin : metadata_ctrl
            localparam [S-1:0] SET_INDEX = g;
            wire selected = (idx == SET_INDEX);
            wire refill_selected = (refill_idx == SET_INDEX);
            for (w = 0; w < W; w = w + 1) begin : valid_ctrl
                localparam [1:0] WAY_INDEX = w;
                always @(posedge i_clk) begin
                    if (i_rst)
                        valid[g][w] <= 1'b0;
                    else if (start_refill && selected && victim == WAY_INDEX)
                        valid[g][w] <= 1'b0;
                    else if (commit_line && refill_selected && saved_way == WAY_INDEX)
                        valid[g][w] <= 1'b1;
                end
            end
            always @(posedge i_clk) begin
                if (i_rst)
                    lru[g] <= 6'b111111;
                else if (used && (lru_idx == SET_INDEX)) begin
                    case (used_way)
                        2'd0: begin
                            lru[g][0] <= 1'b1;
                            lru[g][1] <= 1'b1;
                            lru[g][2] <= 1'b1;
                        end
                        2'd1: begin
                            lru[g][0] <= 1'b0;
                            lru[g][3] <= 1'b1;
                            lru[g][4] <= 1'b1;
                        end
                        2'd2: begin
                            lru[g][1] <= 1'b0;
                            lru[g][3] <= 1'b0;
                            lru[g][5] <= 1'b1;
                        end
                        2'd3: begin
                            lru[g][2] <= 1'b0;
                            lru[g][4] <= 1'b0;
                            lru[g][5] <= 1'b0;
                        end
                        default: lru[g] <= lru[g];
                    endcase
                end
            end
        end
    endgenerate

    // Data initialization and updates
    always @(posedge i_clk) begin
        if (i_rst) begin
            state <= IDLE;
            saved_addr <= 32'b0;
            saved_wdata <= 32'b0;
            saved_mask <= 4'b0;
            saved_write <= 1'b0;
            saved_way <= 2'd0;
            fetch_count <= 3'd0;
            fill_word <= 2'b0;
            released <= 1'b0;
            pend_ren <= 1'b0;
            pend_wen <= 1'b0;
            wb_head <= 1'b0;
            wb_tail <= 1'b0;
            wb_count <= 2'd0;
        end else begin
            state <= next_state;
            saved_addr <= capture ? i_req_addr : saved_addr;
            saved_wdata <= capture ? i_req_wdata : saved_wdata;
            saved_mask <= capture ? i_req_mask : saved_mask;
            saved_write <= capture ? req_wen : saved_write;
            saved_way <= miss ? victim : (state == LOOKUP) ? (hit ? hit_way : victim) : saved_way;
            fill_word <= start_refill ? 2'd0 : (word_received && !fetch_done) ? fill_word + 2'd1 : fill_word;
            released <= start_refill ? 1'b0 : early_restart ? 1'b1 : released;
            pend_ren <= ((state == IDLE) || background_read_hit) ? 1'b0 :
                        (fill_released && i_req_ren) ? 1'b1 : pend_ren;
            pend_wen <= (state == IDLE) ? 1'b0 :
                        (fill_released && i_req_wen) ? 1'b1 : pend_wen;
            wb_head <= wb_pop ? ~wb_head : wb_head;
            wb_tail <= wb_push ? ~wb_tail : wb_tail;
            wb_count <= (wb_push && !wb_pop) ? wb_count + 2'd1 :
                        (wb_pop && !wb_push) ? wb_count - 2'd1 : wb_count;
            if (wb_push) begin
                wb_addr[wb_tail] <= i_req_addr;
                wb_data[wb_tail] <= merged_data;
            end
            fetch_count <= start_refill ? 3'd0 : o_mem_ren ? fetch_count + 3'd1 : fetch_count;
            if (data_write_enable && data_write_way == 2'd0)
                datas0[data_write_idx][data_write_word] <= data_write_value;
            if (data_write_enable && data_write_way == 2'd1)
                datas1[data_write_idx][data_write_word] <= data_write_value;
            if (data_write_enable && data_write_way == 2'd2)
                datas2[data_write_idx][data_write_word] <= data_write_value;
            if (data_write_enable && data_write_way == 2'd3)
                datas3[data_write_idx][data_write_word] <= data_write_value;
            if (commit_line && saved_way == 2'd0)
                tags0[refill_idx] <= refill_tag;
            if (commit_line && saved_way == 2'd1)
                tags1[refill_idx] <= refill_tag;
            if (commit_line && saved_way == 2'd2)
                tags2[refill_idx] <= refill_tag;
            if (commit_line && saved_way == 2'd3)
                tags3[refill_idx] <= refill_tag;
        end
    end
endmodule

`default_nettype wire
