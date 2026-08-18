//****************************************Copyright (c)***********************************//
//原子哥在线教学平台：www.yuanzige.com
//技术支持：http://www.openedv.com/forum.php
//淘宝店铺：https://zhengdianyuanzi.tmall.com
//关注微信公众平台微信号："正点原子"，免费获取ZYNQ & FPGA & STM32 & LINUX资料。
//版权所有，盗版必究。
//Copyright(C) 正点原子 2023-2033
//All rights reserved                                  
//----------------------------------------------------------------------------------------
// File name:           mipi_rd_id
// Created by:          正点原子
// Created date:        2023年9月26日10:17:45
// Version:             V1.0
// Descriptions:        获取MIPI屏ID
//
//----------------------------------------------------------------------------------------
//****************************************************************************************//

module mipi_rd_id(
    input               clk        ,  //时钟
    input               rst_n      ,  //复位，低电平有效
    
    input               vp         ,  //ADC_P
    input               vn         ,  //ADC_N
    
    output  reg  [1:0]  mipi_dsi_id   //MIPI屏ID 1:720P  2:1080P
);

//parameter define
parameter VOLT_HIGH_720P = 16'd655;  //10mv以内认为是720P; 655 * 1 / 65536 ≈ 0.01v

//reg define
(* KEEP="TRUE"*)reg           rd_flag ;  //读ADC数据的标志

//wire define
(* KEEP="TRUE"*)wire          eoc_out ;  //ADC转换结束信号
(* KEEP="TRUE"*)wire  [15:0]  adc_data;  //ADC数据

//*****************************************************
//**                    main code
//*****************************************************

//读ADC数据的标志，只获取一次ADC数据
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) 
        rd_flag <= 1'b0;
    else if(eoc_out)
        rd_flag <= 1'b1;
end

//根据ADC数据判断连接的哪款屏幕 
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) 
        mipi_dsi_id <= 2'b0;
    else if(rd_flag == 1'b0 && eoc_out) begin
        if(adc_data <= VOLT_HIGH_720P)
            mipi_dsi_id <= 2'd1;        //720P
        else
            mipi_dsi_id <= 2'd2;        //1080P
    end 
end

//例化system management IP核
system_management_wiz_0 u_system_management_wiz_0 (
    .dclk_in           (clk),               
    .reset_in          (~rst_n),   //复位信号,高电平有效           
    .vp                (vp),                            
    .vn                (vn),                            
    .channel_out       (),          
    .eoc_out           (eoc_out),                  
    .alarm_out         (),              
    .eos_out           (),                  
    .busy_out          (),                
    .adc_data_master   (adc_data)   
);

endmodule
