// Minimal TB: rect outline → font_vec_ip_p0 → dump A8
`timescale 1ns / 1ps

module tb_p1a_rect;
  localparam W = 32;
  localparam H = 32;
  localparam OUTLINE_BASE = 32'h0001_8000;
  localparam DST_BASE     = 32'h0001_8080;

  reg aclk = 0;
  always #5 aclk = ~aclk;
  reg aresetn = 0;

  reg  [15:0] s_awaddr = 0;
  reg         s_awvalid = 0;
  wire        s_awready;
  reg  [31:0] s_wdata = 0;
  reg  [3:0]  s_wstrb = 4'hF;
  reg         s_wvalid = 0;
  wire        s_wready;
  wire [1:0]  s_bresp;
  wire        s_bvalid;
  reg         s_bready = 1;
  reg  [15:0] s_araddr = 0;
  reg         s_arvalid = 0;
  wire        s_arready;
  wire [31:0] s_rdata;
  wire [1:0]  s_rresp;
  wire        s_rvalid;
  reg         s_rready = 1;
  wire        irq;

  wire [31:0] m_awaddr;
  wire [7:0]  m_awlen;
  wire [2:0]  m_awsize;
  wire [1:0]  m_awburst;
  wire        m_awlock;
  wire [3:0]  m_awcache;
  wire [2:0]  m_awprot;
  wire [3:0]  m_awqos;
  wire        m_awvalid;
  reg         m_awready;
  wire [31:0] m_wdata;
  wire [3:0]  m_wstrb;
  wire        m_wlast;
  wire        m_wvalid;
  reg         m_wready;
  reg  [1:0]  m_bresp;
  reg         m_bvalid;
  wire        m_bready;
  wire [31:0] m_araddr;
  wire [7:0]  m_arlen;
  wire [2:0]  m_arsize;
  wire [1:0]  m_arburst;
  wire        m_arlock;
  wire [3:0]  m_arcache;
  wire [2:0]  m_arprot;
  wire [3:0]  m_arqos;
  wire        m_arvalid;
  reg         m_arready;
  reg  [31:0] m_rdata;
  reg  [1:0]  m_rresp;
  reg         m_rlast;
  reg         m_rvalid;
  wire        m_rready;

  reg [7:0] mem [0:32'h1FFFF];
  integer i, y, x, fe, bad;

  font_vec_ip_p0 dut (
    .aclk(aclk), .aresetn(aresetn),
    .s_axi_awaddr(s_awaddr), .s_axi_awvalid(s_awvalid), .s_axi_awready(s_awready),
    .s_axi_wdata(s_wdata), .s_axi_wstrb(s_wstrb), .s_axi_wvalid(s_wvalid), .s_axi_wready(s_wready),
    .s_axi_bresp(s_bresp), .s_axi_bvalid(s_bvalid), .s_axi_bready(s_bready),
    .s_axi_araddr(s_araddr), .s_axi_arvalid(s_arvalid), .s_axi_arready(s_arready),
    .s_axi_rdata(s_rdata), .s_axi_rresp(s_rresp), .s_axi_rvalid(s_rvalid), .s_axi_rready(s_rready),
    .m_axi_awaddr(m_awaddr), .m_axi_awlen(m_awlen), .m_axi_awsize(m_awsize), .m_axi_awburst(m_awburst),
    .m_axi_awlock(m_awlock), .m_axi_awcache(m_awcache), .m_axi_awprot(m_awprot), .m_axi_awqos(m_awqos),
    .m_axi_awvalid(m_awvalid), .m_axi_awready(m_awready),
    .m_axi_wdata(m_wdata), .m_axi_wstrb(m_wstrb), .m_axi_wlast(m_wlast),
    .m_axi_wvalid(m_wvalid), .m_axi_wready(m_wready),
    .m_axi_bresp(m_bresp), .m_axi_bvalid(m_bvalid), .m_axi_bready(m_bready),
    .m_axi_araddr(m_araddr), .m_axi_arlen(m_arlen), .m_axi_arsize(m_arsize), .m_axi_arburst(m_arburst),
    .m_axi_arlock(m_arlock), .m_axi_arcache(m_arcache), .m_axi_arprot(m_arprot), .m_axi_arqos(m_arqos),
    .m_axi_arvalid(m_arvalid), .m_axi_arready(m_arready),
    .m_axi_rdata(m_rdata), .m_axi_rresp(m_rresp), .m_axi_rlast(m_rlast),
    .m_axi_rvalid(m_rvalid), .m_axi_rready(m_rready),
    .irq(irq)
  );

  /* -------- AXI write -------- */
  reg        have_aw, have_w;
  reg [31:0] lat_aw;
  reg [31:0] lat_wd;
  reg [3:0]  lat_ws;
  always @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      m_awready <= 1; m_wready <= 1; m_bvalid <= 0; m_bresp <= 0;
      have_aw <= 0; have_w <= 0;
    end else begin
      if (m_bvalid && m_bready) m_bvalid <= 0;

      if (m_awvalid && m_awready && !have_aw) begin
        have_aw <= 1;
        lat_aw  <= m_awaddr;
      end
      if (m_wvalid && m_wready && !have_w) begin
        have_w <= 1;
        lat_wd <= m_wdata;
        lat_ws <= m_wstrb;
      end

      if ((have_aw || (m_awvalid && m_awready)) &&
          (have_w  || (m_wvalid && m_wready)) && !m_bvalid) begin
        // resolve address/data for this transaction
        if (m_awvalid && m_awready && m_wvalid && m_wready) begin
          if (m_wstrb[0]) mem[m_awaddr + 0] <= m_wdata[7:0];
          if (m_wstrb[1]) mem[m_awaddr + 1] <= m_wdata[15:8];
          if (m_wstrb[2]) mem[m_awaddr + 2] <= m_wdata[23:16];
          if (m_wstrb[3]) mem[m_awaddr + 3] <= m_wdata[31:24];
        end else if (m_awvalid && m_awready && have_w) begin
          if (lat_ws[0]) mem[m_awaddr + 0] <= lat_wd[7:0];
          if (lat_ws[1]) mem[m_awaddr + 1] <= lat_wd[15:8];
          if (lat_ws[2]) mem[m_awaddr + 2] <= lat_wd[23:16];
          if (lat_ws[3]) mem[m_awaddr + 3] <= lat_wd[31:24];
        end else if (m_wvalid && m_wready && have_aw) begin
          if (m_wstrb[0]) mem[lat_aw + 0] <= m_wdata[7:0];
          if (m_wstrb[1]) mem[lat_aw + 1] <= m_wdata[15:8];
          if (m_wstrb[2]) mem[lat_aw + 2] <= m_wdata[23:16];
          if (m_wstrb[3]) mem[lat_aw + 3] <= m_wdata[31:24];
        end else begin
          if (lat_ws[0]) mem[lat_aw + 0] <= lat_wd[7:0];
          if (lat_ws[1]) mem[lat_aw + 1] <= lat_wd[15:8];
          if (lat_ws[2]) mem[lat_aw + 2] <= lat_wd[23:16];
          if (lat_ws[3]) mem[lat_aw + 3] <= lat_wd[31:24];
        end
        m_bvalid <= 1;
        m_bresp  <= 2'b00;
        have_aw  <= 0;
        have_w   <= 0;
      end
    end
  end

  /* -------- AXI read burst (awlen=3 => 4 beats) -------- */
  reg [7:0]  r_left;
  reg [31:0] r_addr;
  reg        r_active;
  always @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      m_arready <= 1;
      m_rvalid  <= 0;
      m_rlast   <= 0;
      m_rresp   <= 0;
      m_rdata   <= 0;
      r_active  <= 0;
      r_left    <= 0;
    end else begin
      if (m_arvalid && m_arready) begin
        r_active <= 1;
        r_addr   <= m_araddr;
        r_left   <= m_arlen + 8'd1;
        m_arready <= 0;
      end

      if (r_active && !m_rvalid) begin
        m_rvalid <= 1;
        m_rdata <= {mem[r_addr + 3], mem[r_addr + 2], mem[r_addr + 1], mem[r_addr + 0]};
        m_rlast <= (r_left == 8'd1);
        m_rresp <= 2'b00;
      end else if (m_rvalid && m_rready) begin
        if (r_left == 8'd1) begin
          m_rvalid  <= 0;
          m_rlast   <= 0;
          r_active  <= 0;
          m_arready <= 1;
        end else begin
          r_addr  <= r_addr + 32'd4;
          r_left  <= r_left - 8'd1;
          m_rdata <= {mem[r_addr + 4 + 3], mem[r_addr + 4 + 2],
                      mem[r_addr + 4 + 1], mem[r_addr + 4 + 0]};
          m_rlast <= (r_left == 8'd2);
        end
      end
    end
  end

  task automatic lite_write(input [15:0] addr, input [31:0] data);
    begin
      @(posedge aclk);
      s_awaddr  <= addr;
      s_awvalid <= 1;
      s_wdata   <= data;
      s_wvalid  <= 1;
      while (!(s_awready && s_wready)) @(posedge aclk);
      @(posedge aclk);
      s_awvalid <= 0;
      s_wvalid  <= 0;
      while (!s_bvalid) @(posedge aclk);
      @(posedge aclk);
    end
  endtask

  task automatic put_seg(input integer idx, input [7:0] op,
                         input [15:0] x0, input [15:0] y0);
    integer base;
    begin
      base = OUTLINE_BASE + idx * 16;
      mem[base + 0] = op;
      mem[base + 1] = 8'h01;
      mem[base + 2] = x0[7:0];
      mem[base + 3] = x0[15:8];
      mem[base + 4] = y0[7:0];
      mem[base + 5] = y0[15:8];
      for (i = 6; i < 16; i = i + 1) mem[base + i] = 0;
    end
  endtask

  initial begin
    for (i = 0; i < 32'h20000; i = i + 1) mem[i] = 8'hA5;
    put_seg(0, 0, 16'h0800, 16'h0800);
    put_seg(1, 1, 16'h1800, 16'h0800);
    put_seg(2, 1, 16'h1800, 16'h1800);
    put_seg(3, 1, 16'h0800, 16'h1800);
    put_seg(4, 4, 0, 0);
    put_seg(5, 5, 0, 0);

    repeat (4) @(posedge aclk);
    aresetn = 1;
    repeat (4) @(posedge aclk);

    lite_write(16'h010, OUTLINE_BASE);
    lite_write(16'h014, 0);
    lite_write(16'h018, 96);
    lite_write(16'h01C, 6);
    lite_write(16'h020, DST_BASE);
    lite_write(16'h024, 0);
    lite_write(16'h028, W);
    lite_write(16'h02C, 0);
    lite_write(16'h030, W);
    lite_write(16'h034, H);
    lite_write(16'h054, 32'h0000_00FF);
    lite_write(16'h008, 32'h0000_0005);

    begin : wait_done
      integer t;
      t = 0;
      while (!irq && t < 200000) begin
        @(posedge aclk);
        t = t + 1;
      end
      if (!irq) begin
        $display("TIMEOUT");
        $finish;
      end
    end

    repeat (10) @(posedge aclk);

    fe = 0; bad = 0;
    for (y = 0; y < H; y = y + 1) begin
      for (x = 0; x < W; x = x + 1) begin
        if (mem[DST_BASE + y * W + x] == 8'hFE) fe = fe + 1;
        if (mem[DST_BASE + y * W + x] !=
            ((y >= 8 && y < 24 && x >= 8 && x < 24) ? 8'hFE : 8'hA5))
          bad = bad + 1;
      end
      if (y >= 8 && y < 24) begin
        $write("y=%0d: ", y);
        for (x = 0; x < W; x = x + 1)
          $write("%02x", mem[DST_BASE + y * W + x]);
        $write("\n");
      end
    end
    $display("filled=%0d bad=%0d", fe, bad);
    if (bad == 0) $display("PASS sim P1a rect");
    else $display("FAIL sim P1a rect");
    $finish;
  end
endmodule
