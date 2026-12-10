// ALU with one shared adder/subtractor.
//   sum  = op1 + op2          (sub = 0)
//   sum  = op1 - op2          (sub = 1), also used for slt/sltu/branches
// The result select is one-hot (decoded in ID). The late adder output only
// passes through the final 2:1 mux; every other result is AND-OR combined
// in parallel with the carry chain.
module alu(
    input  wire [31:0] op1,
    input  wire [31:0] op2,
    input  wire [31:0] pc4,        // link value for JAL / JALR

    input  wire        sub,
    input  wire        res_sum,
    input  wire        res_slt,
    input  wire        res_sltu,
    input  wire        res_and,
    input  wire        res_or,
    input  wire        res_xor,
    input  wire        res_sll,
    input  wire        res_sr,
    input  wire        res_lui,
    input  wire        res_link,
    input  wire        sh_arith,

    output wire [31:0] sum,
    output wire [31:0] ALU_result,
    output wire        eq,
    output wire        lt,
    output wire        ltu
);
    wire [32:0] add_res;
    wire [31:0] op2_x;
    wire        fill;
    wire [31:0] l1, l2, l4, l8, l16;
    wire [31:0] r1, r2, r4, r8, r16;
    wire [31:0] other;

    // Adder / subtractor
    assign op2_x   = op2 ^ {32{sub}};
    assign add_res = {1'b0, op1} + {1'b0, op2_x} + {32'd0, sub};
    assign sum     = add_res[31:0];

    // Comparisons (valid when sub = 1)
    assign ltu = ~add_res[32];
    assign lt  = (op1[31] != op2[31]) ? op1[31] : add_res[31];
    assign eq  = (op1 == op2);

    // Shifters (constant-amount stages)
    assign fill = sh_arith & op1[31];

    assign l1  = op2[0] ? {op1[30:0], 1'b0}  : op1;
    assign l2  = op2[1] ? {l1[29:0], 2'b0}   : l1;
    assign l4  = op2[2] ? {l2[27:0], 4'b0}   : l2;
    assign l8  = op2[3] ? {l4[23:0], 8'b0}   : l4;
    assign l16 = op2[4] ? {l8[15:0], 16'b0}  : l8;

    assign r1  = op2[0] ? {fill, op1[31:1]}       : op1;
    assign r2  = op2[1] ? {{2{fill}},  r1[31:2]}  : r1;
    assign r4  = op2[2] ? {{4{fill}},  r2[31:4]}  : r2;
    assign r8  = op2[3] ? {{8{fill}},  r4[31:8]}  : r4;
    assign r16 = op2[4] ? {{16{fill}}, r8[31:16]} : r8;

    assign other = ({32{res_and}}  & (op1 & op2)) |
                   ({32{res_or}}   & (op1 | op2)) |
                   ({32{res_xor}}  & (op1 ^ op2)) |
                   ({32{res_sll}}  & l16)         |
                   ({32{res_sr}}   & r16)         |
                   ({32{res_lui}}  & op2)         |
                   ({32{res_link}} & pc4)         |
                   {31'd0, (res_slt & lt) | (res_sltu & ltu)};

    assign ALU_result = res_sum ? sum : other;

endmodule
