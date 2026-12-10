// ALU control, evaluated in the ID stage so that EX receives one-hot result
// selects straight from the ID/EX register.
module ALU_Control(
	input  wire       alu_op,     // OP / OP-IMM
	input  wire       rtype,      // OP
	input  wire       branch,
	input  wire       jump,       // JAL / JALR
	input  wire       lui,
	input  wire [2:0] funct3,
	input  wire       funct7b5,

	output wire       alu_sub,    // adder computes op1 - op2
	output wire       res_sum,    // result = adder output
	output wire       res_slt,
	output wire       res_sltu,
	output wire       res_and,
	output wire       res_or,
	output wire       res_xor,
	output wire       res_sll,
	output wire       res_sr,
	output wire       res_lui,
	output wire       res_link,   // result = pc + 4
	output wire       sh_arith    // arithmetic right shift
);
	wire f_add  = (funct3 == 3'b000);
	wire f_sll  = (funct3 == 3'b001);
	wire f_slt  = (funct3 == 3'b010);
	wire f_sltu = (funct3 == 3'b011);
	wire f_xor  = (funct3 == 3'b100);
	wire f_sr   = (funct3 == 3'b101);
	wire f_or   = (funct3 == 3'b110);
	wire f_and  = (funct3 == 3'b111);

	// Loads, stores, AUIPC, branches (and undefined opcodes) use the adder.
	assign res_sum  = alu_op ? f_add : ~(lui | jump);
	assign alu_sub  = branch | (alu_op & ((f_add & funct7b5 & rtype) | f_slt | f_sltu));
	assign res_slt  = alu_op & f_slt;
	assign res_sltu = alu_op & f_sltu;
	assign res_and  = alu_op & f_and;
	assign res_or   = alu_op & f_or;
	assign res_xor  = alu_op & f_xor;
	assign res_sll  = alu_op & f_sll;
	assign res_sr   = alu_op & f_sr;
	assign res_lui  = lui;
	assign res_link = jump;
	assign sh_arith = funct7b5;

endmodule
