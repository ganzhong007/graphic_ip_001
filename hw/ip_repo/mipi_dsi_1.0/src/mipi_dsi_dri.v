//****************************************Copyright (c)***********************************//
//ԭ�Ӹ����߽�ѧƽ̨��www.yuanzige.com
//����֧�֣�http://www.openedv.com/forum.php
//�Ա����̣�https://zhengdianyuanzi.tmall.com
//��ע΢�Ź���ƽ̨΢�źţ�"����ԭ��"����ѻ�ȡZYNQ & FPGA & STM32 & LINUX���ϡ�
//��Ȩ���У�����ؾ���
//Copyright(C) ����ԭ�� 2022-2032
//All rights reserved                                  
//----------------------------------------------------------------------------------------
// File name:           mipi_dsi_dri
// Created by:          ����ԭ��
// Created date:        2023��9��23��15:38:10
// Version:             V1.0
// Descriptions:        MIPI DSI��������ģ��
//
//----------------------------------------------------------------------------------------
//****************************************************************************************//
`include "param_define.h" 

module mipi_dsi_dri(
    input             clk_hs,         //HS Clock Laneʱ��
    input             clk_hs_90deg,   //HS Data Laneʱ��
    input             pixel_clk,      //����ʱ��
    input             tx_byte_clk,    //�ֽ�ʱ��
    input             lp_cfg_clk,     //LP����ʱ��
    input             rst_n,          //��λ�źţ��͵�ƽ��Ч
                                      
    //XADC�ӿ�
    input             vp,
    input             vn,

    input    [23:0]   rgb_data,       //24λRGB����
    output            rgb_data_req,   //��������
    output   [10:0]   pixel_xpos,     //��ǰ���ص�ˮƽ��������, 1~h_active
    output   [10:0]   pixel_ypos,     //��ǰ���ص㴹ֱ��������, 1~v_active
    output    [10:0]  h_active,       //ˮƽ������Ч����
    output    [10:0]  v_active,       //��ֱ������Ч����
    
    output    [1:0]   mipi_dsi_id,    //MIPI DSI ID
    //MIPI DSI��ʾ�ӿ�
    output            mipi_dsi_rst_n, //MIPI DSI��λ�ź�
    output            mipi_dsi_bl ,   //MIPI DSI�������ȿ����ź�
    output    [3:0]   mipi_dsi_data_p,//�ĶԲ��������P
    output    [3:0]   mipi_dsi_data_n,//�ĶԲ��������N
    output            mipi_dsi_clk_p, //һ�Բ��ʱ����P
    output            mipi_dsi_clk_n  //һ�Բ��ʱ����N
); 

//parameter define
parameter LANE_WIDTH= 3'd4   ;     //����ͨ������
parameter BUS_WIDTH = 6'd32  ;     //�������߿�� LANE_WIDTH*8
parameter EOTP_EN = 1'b1     ;     //EoTp���ݰ���־ 1:����EoTp���ݰ�

//wire define
wire  [1:0]             dsi_id       ;
                        
wire                    lp_d0_p      ;
wire                    lp_d0_n      ;
wire                    lp_clk_p     ;
wire                    lp_clk_n     ;
wire                    lcm_init_done;
                        
wire  [10:0]            h_active     ;
wire  [10:0]            v_active     ;
wire                    hs_en        ;
wire  [31:0]            hs_data      ;
wire                    hs_out_en    ;
wire  [1:0]             lp_data_hs   ;
wire  [31:0]            hs_data_out  ;

wire  [LANE_WIDTH-1:0]  tx_hs_d_flag ;
wire                    tx_hs_c_flag ;
wire  [BUS_WIDTH-1:0 ]  tx_hs_data   ;
wire  [LANE_WIDTH-1:0]  tx_lp_data_p ;
wire  [LANE_WIDTH-1:0]  tx_lp_data_n ;

//MIPI DSI���������
assign mipi_dsi_bl = 1'b1;                                   

//assign rst_n = sys_rst_n & locked;

//MIPI����ʼ�����ǰ�����͵����������ݣ���ʼ����ɺ󣬷��͸�������
assign tx_hs_c_flag = lcm_init_done; 
assign tx_lp_data_p = lcm_init_done ? {4{lp_data_hs[1]}} : {3'b000,{lp_d0_p}} ;
assign tx_lp_data_n = lcm_init_done ? {4{lp_data_hs[0]}} : {3'b000,{lp_d0_n}} ;
assign tx_hs_d_flag = lcm_init_done ? {4{hs_out_en}} : 4'h0;
assign tx_hs_data   = hs_data_out;

//����para_define.h�ļ�����Ĳ������ж��Ƿ����ڷ���
assign mipi_dsi_id = 2'd1;

//MIPI LCD����ʼ��
lcm_init u_lcm_init(
    .clk            (lp_cfg_clk),
    .rst_n          (rst_n),
    .mipi_dsi_id    (mipi_dsi_id),

    .lp_d0_p        (lp_d0_p ),
    .lp_d0_n        (lp_d0_n ),
    .lp_clk_p       (lp_clk_p),
    .lp_clk_n       (lp_clk_n),
    .dsi_rst_n      (mipi_dsi_rst_n),
    .lcm_init_done  (lcm_init_done)
    );   
    
//MIPI DSI HSģʽ�����ݷ�װ
mipi_dsi_hs_pkt  u_mipi_dsi_hs_pkt(
    .pixel_clk        (pixel_clk),
    .tx_byte_clk      (tx_byte_clk),
    .rst_n            (rst_n),
    
    .mipi_dsi_id      (mipi_dsi_id ),
    .eotp_en          (EOTP_EN     ),
    .rgb_data         (rgb_data), 
    .pixel_xpos       (pixel_xpos  ),
    .pixel_ypos       (pixel_ypos  ),
    .rgb_data_req     (rgb_data_req),    
    .h_active         (h_active),
    .v_active         (v_active),

    .hs_en            (hs_en  ),
    .hs_data          (hs_data)
    );

//LPģʽ�л���HSģʽ��ʱ����    
lp_hs_delay_ctrl  u_lp_hs_delay_ctrl(
    .clk                  (tx_byte_clk),
    .rst_n                (rst_n),

    .hs_en                (hs_en),
    .hs_data_in           (hs_data),

    .lp_data_hs           (lp_data_hs),
    .hs_out_en            (hs_out_en),
    .hs_data_out          (hs_data_out)
    );  

//MIPIʱ�Ӻ�����ת������   
mipi_phy_io_tx #(
    .LANE_WIDTH    (LANE_WIDTH),
    .BUS_WIDTH     (BUS_WIDTH )
    )
    u_mipi_phy_io_tx(
    .clk_hs_c         (clk_hs   ),
    .clk_hs_d         (clk_hs_90deg),
    .tx_byte_clk      (tx_byte_clk),    
    .rst_n            (rst_n      ),

    .tx_hs_c_flag     (tx_hs_c_flag),
    .tx_lp_clk_p      (lp_clk_p),  
    .tx_lp_clk_n      (lp_clk_n),  

    .tx_lp_data_p     (tx_lp_data_p),
    .tx_lp_data_n     (tx_lp_data_n),
    .tx_hs_d_flag     (tx_hs_d_flag),
    .tx_hs_data       (tx_hs_data  ),

    .mipi_dsi_data_p  (mipi_dsi_data_p),
    .mipi_dsi_data_n  (mipi_dsi_data_n),
    .mipi_dsi_clk_p   (mipi_dsi_clk_p ),
    .mipi_dsi_clk_n   (mipi_dsi_clk_n )
);

endmodule
