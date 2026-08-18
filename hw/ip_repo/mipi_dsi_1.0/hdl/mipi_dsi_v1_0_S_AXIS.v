
`timescale 1 ns / 1 ps

module mipi_dsi_v1_0_S_AXIS #
(
    parameter integer C_S_AXIS_TDATA_WIDTH  = 24
)
(
    input             pixel_clk,      //像素时钟
    input             rgb_data_req,   //数据请求
    input   [10:0]    pixel_xpos,     //当前像素点水平方向坐标, 1~h_active
    input   [10:0]    pixel_ypos,     //当前像素点垂直方向坐标, 1~v_active
    input   [10:0]    v_active,       //垂直方向有效像素
    output  [23:0]    rgb_data,       //24位RGB数据
 
    // AXI4Stream sink: Clock
    input wire        S_AXIS_ACLK,
    // AXI4Stream sink: Reset
    input wire        S_AXIS_ARESETN,
    // Ready to accept data in
    output wire       S_AXIS_TREADY,
    // Data in
    input wire [C_S_AXIS_TDATA_WIDTH-1 : 0] S_AXIS_TDATA,
    // Byte qualifier
    input wire [(C_S_AXIS_TDATA_WIDTH/8)-1 : 0] S_AXIS_TSTRB,
    // Indicates boundary of last packet
    input wire        S_AXIS_TLAST,
    // Data is in valid
    input wire        S_AXIS_TVALID
);

reg           fifo_ready = 1'b0;    //FIFO读端口
wire          fifo_rd_en;           //FIFO读使能信号
wire  [23:0]  fifo_rd_data;         //FIFO读数据
wire          fifo_wr_en;           //FIFO写使能
wire  [23:0]  fifo_wr_data;         //FIFO读数据
wire          almost_full;          //FIFO将满信号
wire          empty;                //FIFO读空信号

assign  S_AXIS_TREADY = ~almost_full;                   //FIFO将空，AXI总线准本接收数据中 
assign  fifo_wr_en    = S_AXIS_TVALID & S_AXIS_TREADY;  //AXI总线主备完成并且数据有效,拉高FIFO写使能信号
assign  fifo_wr_data  = S_AXIS_TDATA;                   //将AXI总线接收的数据写入FIFO
assign  fifo_rd_en = rgb_data_req & fifo_ready;         //MIPI驱动模块发起读数据请求，并且打开FIFO读端口时，拉高FIFO读使能信号
assign  rgb_data = empty ? 24'd0 : fifo_rd_data;        //FIFO读空时，输出的RGB数据为0，没有读空时，输出的RGB数据为从FIFO读出的数据

always @(posedge pixel_clk or negedge S_AXIS_ARESETN) begin
    if(!S_AXIS_ARESETN)           //AXIStream接收器复位时
        fifo_ready <= 1'b0;       //关闭FIFO读端口
    else if(pixel_xpos == 0 && pixel_ypos == v_active && empty == 1'b0) begin
        fifo_ready <= 1'b1;       //像素数据有效并且FIFO不为空时，打开FIFO读端口
    end
end

// Add user logic here
async_fifo_2048x24b u_async_fifo_2048x24b (
    .rst(~S_AXIS_ARESETN),        // input wire rst
    .wr_clk(S_AXIS_ACLK),         // input wire wr_clk
    .rd_clk(pixel_clk),           // input wire rd_clk
    .din(fifo_wr_data),           // input wire [23 : 0] din
    .wr_en(fifo_wr_en),           // input wire wr_en
    .rd_en(fifo_rd_en),           // input wire rd_en
    .dout(fifo_rd_data),          // output wire [23 : 0] dout
    .full(),                      // output wire full
    .almost_full(almost_full),    // output wire almost_full
    .empty(empty),                // output wire empty
    .almost_empty(),              // output wire almost_empty
    .wr_rst_busy(),               // output wire wr_rst_busy
    .rd_rst_busy()                // output wire rd_rst_busy
);

// User logic ends
endmodule
