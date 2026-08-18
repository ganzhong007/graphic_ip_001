
`timescale 1 ns / 1 ps

    module mipi_dsi_v1_0 #
    (
        // Users to add parameters here
        parameter LANE_WIDTH = 4    ,     //数据通道个数
        // User parameters ends
        // Do not modify the parameters beyond this line


        // Parameters of Axi Slave Bus Interface S_AXIS
        parameter integer C_S_AXIS_TDATA_WIDTH  = 24
    )
    (
        // Users to add ports here
        input             clk_hs,         //HS Clock Lane时钟
        input             clk_hs_90deg,   //HS Data Lane时钟
        input             pixel_clk,      //像素时钟
        input             tx_byte_clk,    //字节时钟
        input             lp_cfg_clk,     //LP配置时钟
        input             dsi_rst_n,      //复位信号，低电平有效
        
        //XADC接口
        input             vp,
        input             vn,
        
        output    [1:0]   mipi_dsi_id,    //MIPI DSI ID
        
        //MIPI DSI显示接口
        output            mipi_dsi_rst_n, //MIPI DSI复位信号
        output            mipi_dsi_bl ,   //MIPI DSI背光亮度控制信号
        output    [3:0]   mipi_dsi_data_p,//四对差分数据线P
        output    [3:0]   mipi_dsi_data_n,//四对差分数据线N
        output            mipi_dsi_clk_p, //一对差分时钟线P
        output            mipi_dsi_clk_n, //一对差分时钟线N
        
        // User ports ends
        // Do not modify the ports beyond this line


        // Ports of Axi Slave Bus Interface S_AXIS
        input wire  s_axis_aclk,
        input wire  s_axis_aresetn,
        output wire  s_axis_tready,
        input wire [C_S_AXIS_TDATA_WIDTH-1 : 0] s_axis_tdata,
        input wire [(C_S_AXIS_TDATA_WIDTH/8)-1 : 0] s_axis_tstrb,
        input wire  s_axis_tlast,
        input wire  s_axis_tvalid
    );
    
wire    [23:0]   rgb_data     ;//24位RGB数据
wire             rgb_data_req ;//数据请求
wire    [10:0]   pixel_xpos   ;//当前像素点水平方向坐标, 1~h_active
wire    [10:0]   pixel_ypos   ;//当前像素点垂直方向坐标, 1~v_active
wire    [10:0]   v_active     ;//垂直方向有效像素
    
// Instantiation of Axi Bus Interface S_AXIS
    mipi_dsi_v1_0_S_AXIS # ( 
        .C_S_AXIS_TDATA_WIDTH(C_S_AXIS_TDATA_WIDTH)
    ) mipi_dsi_v1_0_S_AXIS_inst (
        .pixel_clk    (pixel_clk   ),
        .rgb_data_req (rgb_data_req),
        .pixel_xpos   (pixel_xpos  ),
        .pixel_ypos   (pixel_ypos  ),
        .v_active     (v_active),
        .rgb_data     (rgb_data    ),
        .S_AXIS_ACLK(s_axis_aclk),
        .S_AXIS_ARESETN(s_axis_aresetn),
        .S_AXIS_TREADY(s_axis_tready),
        .S_AXIS_TDATA(s_axis_tdata),
        .S_AXIS_TSTRB(s_axis_tstrb),
        .S_AXIS_TLAST(s_axis_tlast),
        .S_AXIS_TVALID(s_axis_tvalid)
    );

    // Add user logic here
    localparam BUS_WIDTH = LANE_WIDTH * 8   ;     //数据总线宽度 LANE_WIDTH*8
    
    mipi_dsi_dri  #(
            .LANE_WIDTH(LANE_WIDTH),
            .BUS_WIDTH(BUS_WIDTH)
            )
        u_mipi_dsi_dri(
        .clk_hs            (clk_hs      ),
        .clk_hs_90deg      (clk_hs_90deg),
        .pixel_clk         (pixel_clk   ),
        .tx_byte_clk       (tx_byte_clk ),
        .lp_cfg_clk        (lp_cfg_clk  ),
        .rst_n             (dsi_rst_n),

        .vp                (vp),
        .vn                (vn),

        .rgb_data          (rgb_data       ),
        .rgb_data_req      (rgb_data_req   ),
        .pixel_xpos        (pixel_xpos     ),
        .pixel_ypos        (pixel_ypos     ),
        .h_active          (),
        .v_active          (v_active       ),
        
        .mipi_dsi_id       (mipi_dsi_id    ),
                            
        .mipi_dsi_rst_n    (mipi_dsi_rst_n ),
        .mipi_dsi_bl       (mipi_dsi_bl    ),
        .mipi_dsi_data_p   (mipi_dsi_data_p),
        .mipi_dsi_data_n   (mipi_dsi_data_n),
        .mipi_dsi_clk_p    (mipi_dsi_clk_p ),
        .mipi_dsi_clk_n    (mipi_dsi_clk_n )
        );
    // User logic ends

    endmodule
