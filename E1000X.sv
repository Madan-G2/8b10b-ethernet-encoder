
module E1000X (
    input  wire       Clk,
    input  wire       Reset,
    input  wire       TX_EN,
    input  wire [7:0] Din,
    output reg  [9:0] Dout
);

// ---- FIFO wires ----
wire [8:0] fifo_dout;
wire       fifo_empty;
wire       fifo_full;
wire       fifo_rd_en;
wire [8:0] fifo_din = {TX_EN, Din};

tx_fifo #(.DEPTH(16), .WIDTH(9)) u_fifo (
    .clk   (Clk),
    .rst   (Reset),
    .wr_en (TX_EN),
    .din   (fifo_din),
    .rd_en (fifo_rd_en),
    .dout  (fifo_dout),
    .full  (fifo_full),
    .empty (fifo_empty)
);

// ---- FSM / Encoder wires ----
wire [7:0] enc_data;
wire       enc_k;
wire       rd_reg;
wire       in_tx_data;
wire [9:0] ordered_set_out;
wire       code_valid;
wire       rd_enc_out;

pcs_tx_fsm u_fsm (
    .clk             (Clk),
    .rst             (Reset),
    .fifo_data       (fifo_dout[7:0]),
    .fifo_tx_en      (fifo_dout[8]),
    .fifo_empty      (fifo_empty),
    .fifo_rd_en      (fifo_rd_en),
    .rd_enc_out      (rd_enc_out),
    .enc_data        (enc_data),
    .enc_k           (enc_k),
    .rd_reg_out      (rd_reg),
    .in_tx_data      (in_tx_data),
    .ordered_set_out (ordered_set_out),
    .code_valid      (code_valid)
);

wire [9:0] enc_out;

encoder_8b10b u_enc (
    .data_in  (enc_data),
    .k_in     (enc_k),
    .rd_in    (rd_reg),
    .code_out (enc_out),
    .rd_out   (rd_enc_out)
);

// ---- Output MUX (Combinational) and Bit Reversal ----
wire [9:0] raw_dout = in_tx_data ? enc_out : ordered_set_out;

always @(*) begin
    if (Reset) begin
        Dout = 10'b0;
    end else if (code_valid) begin
        // IEEE 802.3 Clause 36 bit ordering: 
        // LSB of 10-bit code (a) is mapped to Dout[0], MSB (j) to Dout[9].
        Dout = {raw_dout[0], raw_dout[1], raw_dout[2], raw_dout[3], raw_dout[4], 
                raw_dout[5], raw_dout[6], raw_dout[7], raw_dout[8], raw_dout[9]};
    end else begin
        Dout = 10'b0;
    end
end

`ifdef DEBUG_E1000X
always @(posedge Clk) begin
    if (!Reset && code_valid) begin
        $display("[DOUT ] t=%0t  code_valid=1  in_tx_data=%b  selected=%s  raw=10'b%010b  Dout=10'b%010b (0x%03h)  RD_reg=%b(%s)",
            $time,
            in_tx_data,
            in_tx_data ? "ENCODER" : "ORDERED_SET",
            raw_dout,
            Dout, Dout,
            rd_reg,
            rd_reg ? "POS" : "NEG");
    end
end
`endif

// synthesis translate_off
/* ---- FIFO overflow/underflow watchdog ----
always @(posedge Clk) begin
    if (!Reset) begin
        if (TX_EN && fifo_full)
            $display("[ERROR] t=%0t  FIFO OVERFLOW — TX_EN=1 but FIFO is FULL, byte 0x%02h DROPPED", $time, Din);
        if (fifo_rd_en && fifo_empty)
            $display("[ERROR] t=%0t  FIFO UNDERFLOW — rd_en=1 but FIFO is EMPTY", $time);
    end
end*/
// synthesis translate_on

endmodule



module tx_fifo #(
    parameter DEPTH = 16,
    parameter WIDTH = 9
)(
    input  wire             clk,
    input  wire             rst,
    input  wire             wr_en,
    input  wire [WIDTH-1:0] din,
    input  wire             rd_en,
    output reg  [WIDTH-1:0] dout,
    output wire             full,
    output wire             empty
);

localparam ADDR_W = $clog2(DEPTH);

reg [WIDTH-1:0] mem  [0:DEPTH-1];
reg [ADDR_W:0]  wr_ptr;
reg [ADDR_W:0]  rd_ptr;

wire [ADDR_W:0] count = wr_ptr - rd_ptr;

assign full  = (count == DEPTH[ADDR_W:0]);
assign empty = (count == 0);

// Removed the un-synthesizable mem[i] <= 0 loop!
always @(posedge clk) begin
    if (rst) begin
        wr_ptr <= 0;
    end else if (wr_en && !full) begin
        mem[wr_ptr[ADDR_W-1:0]] <= din;
        wr_ptr <= wr_ptr + 1;
    end
end

always @(posedge clk) begin
    if (rst) begin
        rd_ptr <= 0;
        dout   <= 0;
    end else if (rd_en && !empty) begin
        dout   <= mem[rd_ptr[ADDR_W-1:0]];
        rd_ptr <= rd_ptr + 1;
    end
end
endmodule


module pcs_tx_fsm (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] fifo_data,
    input  wire       fifo_tx_en,
    input  wire       fifo_empty,
    output reg        fifo_rd_en,
    input  wire       rd_enc_out,
    output reg  [7:0] enc_data,
    output reg        enc_k,
    output wire       rd_reg_out,
    output reg        in_tx_data,
    output reg [9:0]  ordered_set_out,
    output reg        code_valid
);

localparam [2:0]
    IDLE   = 3'd0,
    IDLE_B = 3'd1,
    START  = 3'd2,
    TXDATA = 3'd3,
    EOP_T  = 3'd4,
    EOP_R  = 3'd5,
    EOP_R2 = 3'd6;

reg [2:0] state, next_state;
reg       tx_even;
reg       rd_reg;

assign rd_reg_out = rd_reg;

wire [9:0] K28_5 = rd_reg ? 10'b1100000101 : 10'b0011111010;
wire [9:0] D16_2 = rd_reg ? 10'b1001000101 : 10'b0110111010;
wire [9:0] K27_7 = rd_reg ? 10'b0010010111 : 10'b1101101000;
wire [9:0] K29_7 = rd_reg ? 10'b0100010111 : 10'b1011101000;
wire [9:0] K23_7 = rd_reg ? 10'b0001010111 : 10'b1110101000;

always @(posedge clk) begin
    if (rst) begin
        state   <= IDLE;
        rd_reg  <= 1'b0;
        tx_even <= 1'b1;
    end else begin
        state   <= next_state;
        tx_even <= ~tx_even;

        case (state)
            IDLE, IDLE_B: rd_reg <= ~rd_reg;
            START, EOP_T, EOP_R, EOP_R2: rd_reg <= rd_reg;
            TXDATA: rd_reg <= rd_enc_out;
            default: rd_reg <= rd_reg;
        endcase
    end
end

always @(*) begin
    next_state = state;
    case (state)
        IDLE:   next_state = IDLE_B;
        IDLE_B: next_state = (fifo_tx_en && !fifo_empty) ? START : IDLE;
        START:  next_state = TXDATA;
        TXDATA: next_state = (!fifo_tx_en && !fifo_empty) ? EOP_T : TXDATA;
        EOP_T:  next_state = EOP_R;
        EOP_R:  next_state = tx_even ? EOP_R2 : IDLE;
        EOP_R2: next_state = IDLE;
        default: next_state = IDLE;
    endcase
end

always @(*) begin
    ordered_set_out = K28_5;
    code_valid      = 1'b1;
    fifo_rd_en      = 1'b0;
    enc_data        = 8'h00;
    enc_k           = 1'b1;
    in_tx_data      = 1'b0;

    case (state)
        IDLE:   ordered_set_out = K28_5;
        IDLE_B: ordered_set_out = D16_2;
        START:  ordered_set_out = K27_7;
        TXDATA: begin
            in_tx_data      = 1'b1;
            fifo_rd_en      = !fifo_empty;
            enc_data        = fifo_data;
            enc_k           = 1'b0;
            ordered_set_out = 10'b0;
        end
        EOP_T:  ordered_set_out = K29_7;
        EOP_R, EOP_R2: ordered_set_out = K23_7;
        default: ordered_set_out = K28_5;
    endcase
end
endmodule



module encoder_8b10b (
    input  wire [7:0] data_in,
    input  wire       k_in,
    input  wire       rd_in,
    output wire [9:0] code_out,
    output wire       rd_out
);

wire [5:0] code_6b;
wire [3:0] code_4b;
wire       rd_mid;
wire       rd_out_std;

wire alt_y7 = (!k_in) &&
              (data_in[7:5] == 3'b111) &&
              (data_in[4:0] >= 5'd17) && (data_in[4:0] <= 5'd20);

wire [3:0] alt_4b = rd_mid ? 4'b1000 : 4'b0111;
wire       alt_rd = rd_mid ? 1'b0    : 1'b1;

encode_5b6b u_5b6b (
    .data_in (data_in[4:0]),
    .k_in    (k_in),
    .rd_in   (rd_in),
    .code_6b (code_6b),
    .rd_mid  (rd_mid)
);

encode_3b4b u_3b4b (
    .data_in (data_in[7:5]),
    .k_in    (k_in),
    .rd_in   (rd_mid),
    .code_4b (code_4b),
    .rd_out  (rd_out_std)
);

assign code_out = {code_6b, alt_y7 ? alt_4b : code_4b};
assign rd_out   = alt_y7 ? alt_rd : rd_out_std;

endmodule


module encode_5b6b (
    input  wire [4:0] data_in,
    input  wire       k_in,
    input  wire       rd_in,
    output reg  [5:0] code_6b,
    output reg        rd_mid
);

always @(*) begin
    if (k_in) begin
        case (data_in)
            5'd28: begin if (!rd_in) begin code_6b=6'b001111; rd_mid=1'b1; end else begin code_6b=6'b110000; rd_mid=1'b0; end end
            5'd23: begin if (!rd_in) begin code_6b=6'b111010; rd_mid=1'b1; end else begin code_6b=6'b000101; rd_mid=1'b0; end end
            5'd27: begin if (!rd_in) begin code_6b=6'b110110; rd_mid=1'b1; end else begin code_6b=6'b001001; rd_mid=1'b0; end end
            5'd29: begin if (!rd_in) begin code_6b=6'b101110; rd_mid=1'b1; end else begin code_6b=6'b010001; rd_mid=1'b0; end end
            5'd30: begin if (!rd_in) begin code_6b=6'b011110; rd_mid=1'b1; end else begin code_6b=6'b100001; rd_mid=1'b0; end end
            default: begin code_6b=6'b001111; rd_mid=1'b1; end
        endcase
    end else begin
        case (data_in)
            5'd0:  begin if (!rd_in) begin code_6b=6'b100111; rd_mid=1'b1; end else begin code_6b=6'b011000; rd_mid=1'b0; end end
            5'd1:  begin if (!rd_in) begin code_6b=6'b011101; rd_mid=1'b1; end else begin code_6b=6'b100010; rd_mid=1'b0; end end
            5'd2:  begin if (!rd_in) begin code_6b=6'b101101; rd_mid=1'b1; end else begin code_6b=6'b010010; rd_mid=1'b0; end end
            5'd3:  begin code_6b=6'b110001; rd_mid=rd_in; end
            5'd4:  begin if (!rd_in) begin code_6b=6'b110101; rd_mid=1'b1; end else begin code_6b=6'b001010; rd_mid=1'b0; end end
            5'd5:  begin code_6b=6'b101001; rd_mid=rd_in; end
            5'd6:  begin code_6b=6'b011001; rd_mid=rd_in; end
            5'd7:  begin if (!rd_in) begin code_6b=6'b111000; rd_mid=1'b0; end else begin code_6b=6'b000111; rd_mid=1'b1; end end
            5'd8:  begin if (!rd_in) begin code_6b=6'b111001; rd_mid=1'b1; end else begin code_6b=6'b000110; rd_mid=1'b0; end end
            5'd9:  begin code_6b=6'b100101; rd_mid=rd_in; end
            5'd10: begin code_6b=6'b010101; rd_mid=rd_in; end
            5'd11: begin code_6b=6'b110100; rd_mid=rd_in; end
            5'd12: begin code_6b=6'b001101; rd_mid=rd_in; end
            5'd13: begin code_6b=6'b101100; rd_mid=rd_in; end
            5'd14: begin code_6b=6'b011100; rd_mid=rd_in; end
            5'd15: begin if (!rd_in) begin code_6b=6'b010111; rd_mid=1'b1; end else begin code_6b=6'b101000; rd_mid=1'b0; end end
            5'd16: begin if (!rd_in) begin code_6b=6'b011011; rd_mid=1'b1; end else begin code_6b=6'b100100; rd_mid=1'b0; end end
            5'd17: begin code_6b=6'b100011; rd_mid=rd_in; end
            5'd18: begin code_6b=6'b010011; rd_mid=rd_in; end
            5'd19: begin code_6b=6'b110010; rd_mid=rd_in; end
            5'd20: begin code_6b=6'b001011; rd_mid=rd_in; end
            5'd21: begin code_6b=6'b101010; rd_mid=rd_in; end
            5'd22: begin code_6b=6'b011010; rd_mid=rd_in; end
            5'd23: begin if (!rd_in) begin code_6b=6'b111010; rd_mid=1'b1; end else begin code_6b=6'b000101; rd_mid=1'b0; end end
            5'd24: begin if (!rd_in) begin code_6b=6'b110011; rd_mid=1'b1; end else begin code_6b=6'b001100; rd_mid=1'b0; end end
            5'd25: begin code_6b=6'b100110; rd_mid=rd_in; end
            5'd26: begin code_6b=6'b010110; rd_mid=rd_in; end
            5'd27: begin if (!rd_in) begin code_6b=6'b110110; rd_mid=1'b1; end else begin code_6b=6'b001001; rd_mid=1'b0; end end
            5'd28: begin code_6b=6'b001110; rd_mid=rd_in; end
            5'd29: begin if (!rd_in) begin code_6b=6'b101110; rd_mid=1'b1; end else begin code_6b=6'b010001; rd_mid=1'b0; end end
            5'd30: begin if (!rd_in) begin code_6b=6'b011110; rd_mid=1'b1; end else begin code_6b=6'b100001; rd_mid=1'b0; end end
            5'd31: begin if (!rd_in) begin code_6b=6'b101011; rd_mid=1'b1; end else begin code_6b=6'b010100; rd_mid=1'b0; end end
            default: begin code_6b=6'b100111; rd_mid=1'b1; end
        endcase
    end
end
endmodule



module encode_3b4b (
    input  wire [2:0] data_in,
    input  wire       k_in,
    input  wire       rd_in,
    output reg  [3:0] code_4b,
    output reg        rd_out
);

always @(*) begin
    if (k_in) begin
        case (data_in)
            3'd0: begin if (!rd_in) begin code_4b=4'b1011; rd_out=1'b1; end else begin code_4b=4'b0100; rd_out=1'b0; end end
            3'd1: begin if (!rd_in) begin code_4b=4'b0110; rd_out=rd_in; end else begin code_4b=4'b1001; rd_out=rd_in; end end 
            3'd2: begin if (!rd_in) begin code_4b=4'b1010; rd_out=rd_in; end else begin code_4b=4'b0101; rd_out=rd_in; end end
            3'd3: begin if (!rd_in) begin code_4b=4'b1100; rd_out=1'b0; end else begin code_4b=4'b0011; rd_out=1'b1; end end 
            3'd4: begin if (!rd_in) begin code_4b=4'b1101; rd_out=1'b1; end else begin code_4b=4'b0010; rd_out=1'b0; end end
            3'd5: begin if (!rd_in) begin code_4b=4'b0101; rd_out=rd_in; end else begin code_4b=4'b1010; rd_out=rd_in; end end 
            3'd6: begin if (!rd_in) begin code_4b=4'b1001; rd_out=rd_in; end else begin code_4b=4'b0110; rd_out=rd_in; end end 
            3'd7: begin if (!rd_in) begin code_4b=4'b0111; rd_out=1'b1; end else begin code_4b=4'b1000; rd_out=1'b0; end end
            default: begin code_4b=4'b0100; rd_out=1'b0; end
        endcase
    end else begin
        case (data_in)
            3'd0: begin if (!rd_in) begin code_4b=4'b1011; rd_out=1'b1; end else begin code_4b=4'b0100; rd_out=1'b0; end end
            3'd1: begin code_4b=4'b1001; rd_out=rd_in; end 
            3'd2: begin code_4b=4'b0101; rd_out=rd_in; end 
            3'd3: begin if (!rd_in) begin code_4b=4'b1100; rd_out=1'b0; end else begin code_4b=4'b0011; rd_out=1'b1; end end
            3'd4: begin if (!rd_in) begin code_4b=4'b1101; rd_out=1'b1; end else begin code_4b=4'b0010; rd_out=1'b0; end end
            3'd5: begin code_4b=4'b1010; rd_out=rd_in; end 
            3'd6: begin code_4b=4'b0110; rd_out=rd_in; end 
            3'd7: begin if (!rd_in) begin code_4b=4'b1110; rd_out=1'b1; end else begin code_4b=4'b0001; rd_out=1'b0; end end
            default: begin code_4b=4'b0100; rd_out=1'b0; end
        endcase
    end
end
endmodule
