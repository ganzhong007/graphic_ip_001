// Copyright 1986-2020 Xilinx, Inc. All Rights Reserved.
// --------------------------------------------------------------------------------
// Tool Version: Vivado v.2020.2 (win64) Build 3064766 Wed Nov 18 09:12:45 MST 2020
// Date        : Wed Oct 25 17:44:50 2023
// Host        : DESKTOP-HFJ50FN running 64-bit major release  (build 9200)
// Command     : write_verilog -mode synth_stub D:/Desktop/mipi_dsi_hs_pkt/mipi_dsi_hs_pkt.v
// Design      : mipi_dsi_hs_pkt
// Purpose     : Stub declaration of top-level module interface
// Device      : xczu5ev-sfvc784-2-i
// --------------------------------------------------------------------------------

// This empty module with port declaration file causes synthesis tools to infer a black box for IP.
// The synthesis directives are for Synopsys Synplify support to prevent IO buffer insertion.
// Please paste the declaration into a Verilog source file or add the file as an additional source.
module mipi_dsi_hs_pkt(pixel_clk, tx_byte_clk, rst_n, mipi_dsi_id, 
  eotp_en, rgb_data, pixel_xpos, pixel_ypos, rgb_data_req, h_active, v_active, hs_en, hs_data)
/* synthesis syn_black_box black_box_pad_pin="pixel_clk,tx_byte_clk,rst_n,mipi_dsi_id[1:0],eotp_en,rgb_data[23:0],pixel_xpos[10:0],pixel_ypos[10:0],rgb_data_req,h_active[10:0],v_active[10:0],hs_en,hs_data[31:0]" */;
  input pixel_clk;
  input tx_byte_clk;
  input rst_n;
  input [1:0]mipi_dsi_id;
  input eotp_en;
  input [23:0]rgb_data;
  output [10:0]pixel_xpos;
  output [10:0]pixel_ypos;
  output rgb_data_req;
  output [10:0]h_active;
  output [10:0]v_active;
  output hs_en;
  output [31:0]hs_data;
endmodule
