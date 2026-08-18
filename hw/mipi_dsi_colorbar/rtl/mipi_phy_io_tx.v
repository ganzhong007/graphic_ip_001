//****************************************Copyright (c)***********************************//
//原子哥在线教学平台：www.yuanzige.com
//技术支持：http://www.openedv.com/forum.php
//淘宝店铺：https://zhengdianyuanzi.tmall.com
//关注微信公众平台微信号："正点原子"，免费获取ZYNQ & FPGA & STM32 & LINUX资料。
//版权所有，盗版必究。
//Copyright(C) 正点原子 2022-2032
//All rights reserved                                  
//----------------------------------------------------------------------------------------
// File name:           mipi_phy_io_tx
// Created by:          正点原子
// Created date:        2023年9月23日15:38:10
// Version:             V1.0
// Descriptions:        MIPI时钟和数据转差分输出
//
//----------------------------------------------------------------------------------------
//****************************************************************************************//

module mipi_phy_io_tx #(
    parameter LANE_WIDTH     = 4,
    parameter BUS_WIDTH      = 32) 
    (
    input                      clk_hs_c       , //Clock lane clock(195mhz)
    input                      clk_hs_d       , //Data lane clock(195mhz,90phase)  
    input                      tx_byte_clk    , //字节时钟
    input                      rst_n          , 
                                              
    input                      tx_hs_c_flag   , //tx_hs_c_flag : =1, HS mode; =0, LP mode
    input                      tx_lp_clk_p    , //Clock lane lp data p    
    input                      tx_lp_clk_n    , //Clock lane lp data n
                                              
    input    [LANE_WIDTH-1:0]  tx_lp_data_p   , //lp data
    input    [LANE_WIDTH-1:0]  tx_lp_data_n   , //lp data
    input    [LANE_WIDTH-1:0]  tx_hs_d_flag   , //tx_hs_d_flag : =1, HS mode; =0, LP mode
    input    [ BUS_WIDTH-1:0]  tx_hs_data     , //32位高速并行数据

    //MIPI差分时钟和数据
    output  [LANE_WIDTH-1:0]   mipi_dsi_data_p, //四对差分数据线P
    output  [LANE_WIDTH-1:0]   mipi_dsi_data_n, //四对差分数据线N
    output                     mipi_dsi_clk_p , //一对差分时钟线P
    output                     mipi_dsi_clk_n   //一对差分时钟线N
);

//*****************************************************
//**                    main code
//*****************************************************

//wire define
wire                    hs_ser_clk;
wire                    hs_ser_clk_t;
wire  [LANE_WIDTH-1:0]  hs_ser_data;
wire  [LANE_WIDTH-1:0]  hs_ser_data_t;
wire  [7:0]             hs_parallel_clk;

assign hs_parallel_clk = {1'b1,1'b0,1'b1,1'b0,1'b1,1'b0,1'b1,1'b0}; //HS时钟

//输出MIPI-D-PHY时钟
//OSERDESE3原语: 8:1 DDR模式下的并串转换
OSERDESE3 #(
    .DATA_WIDTH         (8),                // 并行数据宽度 (4-8)
    .INIT               (1'b0),             // OSERDES触发器的初始化值
    .IS_CLKDIV_INVERTED (1'b0),             //（可选）翻转 CLKDIV
    .IS_CLK_INVERTED    (1'b0),             //（可选）翻转 CLK
    .IS_RST_INVERTED    (1'b0),             //（可选）翻转 RST
    .SIM_DEVICE         ("ULTRASCALE_PLUS") // 设置设备版本                        
)                                           
OSERDESE3_TX_CLK (
    .OQ        (hs_ser_clk),                // 1-bit输出: 串行数据输出
    .T_OUT     (hs_ser_clk_t),              // 1-bit输出: 到IOB的三态控制输出
    .CLK       (clk_hs_c),                  // 1-bit输入: 高速时钟
    .CLKDIV    (tx_byte_clk),               // 1-bit输入: 分频时钟
    .D         (hs_parallel_clk),           // 8-bit输入: 并行数据输入
    .RST       (~rst_n),                    // 1-bit输入: 异步复位
    .T         (~tx_hs_c_flag)              // 1-bit输入: 来自内部逻辑的三态输入
);

//OBUFDS_DPHY原语:LP和HS转MIPI-DPHY输出
OBUFDS_DPHY #(
   .IOSTANDARD("MIPI_DPHY_DCI")  // I/O standard
)
OBUFDS_DPHY_TX_CLK (
    .O        (mipi_dsi_clk_p),  // 1-bit输出: MIPI差分时钟P
    .OB       (mipi_dsi_clk_n),  // 1-bit输出: MIPI差分时钟N
    .HSTX_I   (hs_ser_clk),      // 1-bit输入: HS时钟输入
    .HSTX_T   (hs_ser_clk_t),    // 1-bit输入: HS三态控制输入
    .LPTX_I_N (tx_lp_clk_n),     // 1-bit输入: LP时钟输入N
    .LPTX_I_P (tx_lp_clk_p),     // 1-bit输入: LP时钟输入P
    .LPTX_T   (tx_hs_c_flag)     // 1-bit输入: LP三态控制输入
);

//输出MIPI-D-PHY数据
genvar i;

generate for(i=0;i<LANE_WIDTH;i=i+1) begin :data_lane
    //OSERDESE3原语: 8:1 DDR模式下的并串转换
    OSERDESE3 #(
        .DATA_WIDTH            (8),               // 并行数据宽度 (4-8)
        .INIT                  (1'b0),            // OSERDES触发器的初始化值
        .IS_CLKDIV_INVERTED    (1'b0),            //（可选）翻转 CLKDIV
        .IS_CLK_INVERTED       (1'b0),            //（可选）翻转 CLK
        .IS_RST_INVERTED       (1'b0),            //（可选）翻转 RST
        .SIM_DEVICE            ("ULTRASCALE_PLUS")// 设置设备版本                                             
    )                                             
    OSERDESE3_TX_DATA (                           
        .OQ        (hs_ser_data[i]),              // 1-bit输出: 串行数据输出
        .T_OUT     (hs_ser_data_t[i]),            // 1-bit输出: 到IOB的三态控制输出
        .CLK       (clk_hs_d),                    // 1-bit输入: 高速时钟
        .CLKDIV    (tx_byte_clk),                 // 1-bit输入: 分频时钟
        .D         (tx_hs_data[i*8+7:i*8]),       // 8-bit输入: 并行数据输入
        .RST       (~rst_n),                      // 1-bit输入: 异步复位
        .T         (~tx_hs_d_flag[i])             // 1-bit输入: 来自内部逻辑的三态输入
    );
    
    //OBUFDS_DPHY原语:LP和HS转MIPI-DPHY输出
    OBUFDS_DPHY #(
       .IOSTANDARD("MIPI_DPHY_DCI")     // I/O standard
    )                                   
    OBUFDS_DPHY_TX_DATA (               
        .O        (mipi_dsi_data_p[i]), // 1-bit输出: MIPI差分数据输出P
        .OB       (mipi_dsi_data_n[i]), // 1-bit输出: MIPI差分数据输出N
        .HSTX_I   (hs_ser_data[i]),     // 1-bit输入: HS数据输入
        .HSTX_T   (hs_ser_data_t[i]),   // 1-bit输入: HS三态控制输入
        .LPTX_I_N (tx_lp_data_n[i]),    // 1-bit输入: LP数据输入N
        .LPTX_I_P (tx_lp_data_p[i]),    // 1-bit输入: LP数据输入P
        .LPTX_T   (tx_hs_d_flag[i])     // 1-bit输入: LP三态控制输入
    );
    end
endgenerate

endmodule 
