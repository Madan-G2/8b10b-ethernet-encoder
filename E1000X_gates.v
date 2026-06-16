/////////////////////////////////////////////////////////////
// Created by: Synopsys DC Ultra(TM) in wire load mode
// Version   : V-2023.12-SP5
// Date      : Wed May  6 15:47:02 2026
/////////////////////////////////////////////////////////////


module E1000X ( Clk, Reset, TX_EN, Din, Dout );
  input [7:0] Din;
  output [9:0] Dout;
  input Clk, Reset, TX_EN;
  wire   Dout_9, rd_reg, \u_fsm/N40 , \u_fsm/N37 , \u_fsm/state[0] , n15, n16,
         \Dout[0] , n18, \Dout[2] , n20, n21, n22;
  assign Dout[9] = \Dout[0] ;
  assign Dout[7] = \Dout[0] ;
  assign Dout[0] = \Dout[0] ;
  assign Dout[6] = \Dout[2] ;
  assign Dout[4] = \Dout[2] ;
  assign Dout[8] = \Dout[2] ;
  assign Dout[5] = \Dout[2] ;
  assign Dout[2] = \Dout[2] ;

  DFFPOSX1 \u_fsm/rd_reg_reg  ( .D(\Dout[2] ), .CLK(Clk), .Q(rd_reg) );
  DFFPOSX1 \u_fsm/state_reg[0]  ( .D(n18), .CLK(Clk), .Q(\u_fsm/state[0] ) );
  BUFX2 U11 ( .A(n20), .Y(n15) );
  BUFX2 U12 ( .A(n22), .Y(n16) );
  OR2X1 U13 ( .A(Reset), .B(n21), .Y(Dout_9) );
  INVX1 U14 ( .A(Dout_9), .Y(\Dout[0] ) );
  OR2X1 U15 ( .A(\u_fsm/state[0] ), .B(Reset), .Y(\u_fsm/N37 ) );
  INVX1 U16 ( .A(\u_fsm/N37 ), .Y(n18) );
  OR2X1 U17 ( .A(Reset), .B(rd_reg), .Y(\u_fsm/N40 ) );
  INVX1 U18 ( .A(\u_fsm/N40 ), .Y(\Dout[2] ) );
  AOI22X1 U19 ( .A(\u_fsm/state[0] ), .B(\Dout[2] ), .C(rd_reg), .D(n18), .Y(
        n20) );
  INVX1 U20 ( .A(n15), .Y(Dout[1]) );
  INVX1 U21 ( .A(rd_reg), .Y(n21) );
  AOI22X1 U22 ( .A(\u_fsm/state[0] ), .B(\Dout[0] ), .C(n18), .D(n21), .Y(n22)
         );
  INVX1 U23 ( .A(n16), .Y(Dout[3]) );
endmodule

