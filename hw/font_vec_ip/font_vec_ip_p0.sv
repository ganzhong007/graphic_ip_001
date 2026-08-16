// P0 Font Vector IP shell: AXI4-Lite regs + IRQ + optional bbox fill via AXI master stub.
// CTRL START: set BUSY, clear DONE/ERR; after FILL_CYCLES assert DONE+IRQ if IRQ_EN.
`timescale 1ns / 1ps

module font_vec_ip_p0 #(
  parameter integer C_S_AXI_DATA_WIDTH = 32,
  parameter integer C_S_AXI_ADDR_WIDTH = 8,
  parameter integer FILL_CYCLES        = 16
) (
  input  wire                          aclk,
  input  wire                          aresetn,

  // AXI4-Lite slave
  input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
  input  wire                          s_axi_awvalid,
  output reg                           s_axi_awready,
  input  wire [C_S_AXI_DATA_WIDTH-1:0] s_axi_wdata,
  input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb,
  input  wire                          s_axi_wvalid,
  output reg                           s_axi_wready,
  output reg  [1:0]                    s_axi_bresp,
  output reg                           s_axi_bvalid,
  input  wire                          s_axi_bready,
  input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_araddr,
  input  wire                          s_axi_arvalid,
  output reg                           s_axi_arready,
  output reg  [C_S_AXI_DATA_WIDTH-1:0] s_axi_rdata,
  output reg  [1:0]                    s_axi_rresp,
  output reg                           s_axi_rvalid,
  input  wire                          s_axi_rready,

  // IRQ to PS (pl_ps_irq)
  output wire                          irq
);

  localparam ID_VAL  = 32'h4656_4543; // 'FVEC'
  localparam VER_VAL = 32'h0001_0000;

  // Register file
  reg [31:0] r_ctrl;
  reg [31:0] r_status;
  reg [31:0] r_outline_lo, r_outline_hi, r_outline_bytes, r_seg_count;
  reg [31:0] r_dst_lo, r_dst_hi, r_dst_stride, r_dst_cf, r_dst_w, r_dst_h;
  reg [31:0] r_origin_x, r_origin_y;
  reg [31:0] r_bbox_x0, r_bbox_y0, r_bbox_x1, r_bbox_y1;
  reg [31:0] r_color, r_opa, r_aa_mode, r_fill_rule, r_flat_tol, r_flags;
  reg [31:0] r_perf;

  reg        irq_pending;
  reg [15:0] fill_cnt;
  reg        busy;

  assign irq = irq_pending & r_ctrl[2]; // IRQ_EN

  // ---- AXI-Lite write ----
  reg [C_S_AXI_ADDR_WIDTH-1:0] awaddr_l;
  reg                          aw_hs, w_hs;

  always @(posedge aclk) begin
    if (!aresetn) begin
      s_axi_awready <= 1'b0;
      s_axi_wready  <= 1'b0;
      s_axi_bvalid  <= 1'b0;
      s_axi_bresp   <= 2'b00;
      aw_hs <= 1'b0;
      w_hs  <= 1'b0;
      awaddr_l <= {C_S_AXI_ADDR_WIDTH{1'b0}};
      r_ctrl <= 32'h0;
      r_status <= 32'h0;
      r_outline_lo <= 0; r_outline_hi <= 0; r_outline_bytes <= 0; r_seg_count <= 0;
      r_dst_lo <= 0; r_dst_hi <= 0; r_dst_stride <= 0; r_dst_cf <= 0;
      r_dst_w <= 0; r_dst_h <= 0; r_origin_x <= 0; r_origin_y <= 0;
      r_bbox_x0 <= 0; r_bbox_y0 <= 0; r_bbox_x1 <= 0; r_bbox_y1 <= 0;
      r_color <= 0; r_opa <= 32'hFF; r_aa_mode <= 0; r_fill_rule <= 0;
      r_flat_tol <= 32'h0040; r_flags <= 0; r_perf <= 0;
      irq_pending <= 1'b0;
      fill_cnt <= 0;
      busy <= 1'b0;
    end else begin
      // Accept AW/W
      if (!s_axi_awready && s_axi_awvalid && !aw_hs) begin
        s_axi_awready <= 1'b1;
        awaddr_l <= s_axi_awaddr;
        aw_hs <= 1'b1;
      end else begin
        s_axi_awready <= 1'b0;
      end

      if (!s_axi_wready && s_axi_wvalid && !w_hs) begin
        s_axi_wready <= 1'b1;
        w_hs <= 1'b1;
      end else begin
        s_axi_wready <= 1'b0;
      end

      if (aw_hs && w_hs && !s_axi_bvalid) begin
        case (awaddr_l[7:0])
          8'h08: begin
            // CTRL: pulse bits
            if (s_axi_wdata[3]) irq_pending <= 1'b0; // IRQ_CLR
            if (s_axi_wdata[1] && busy) begin // ABORT
              busy <= 1'b0;
              fill_cnt <= 0;
              r_status <= 32'h4; // ERR
              irq_pending <= 1'b1;
            end
            if (s_axi_wdata[0] && !busy) begin // START
              busy <= 1'b1;
              fill_cnt <= FILL_CYCLES[15:0];
              r_status <= 32'h1; // BUSY
              r_perf <= 0;
            end
            r_ctrl <= {28'h0, s_axi_wdata[3:0]};
          end
          8'h10: r_outline_lo    <= s_axi_wdata;
          8'h14: r_outline_hi    <= s_axi_wdata;
          8'h18: r_outline_bytes <= s_axi_wdata;
          8'h1C: r_seg_count     <= s_axi_wdata;
          8'h20: r_dst_lo        <= s_axi_wdata;
          8'h24: r_dst_hi        <= s_axi_wdata;
          8'h28: r_dst_stride    <= s_axi_wdata;
          8'h2C: r_dst_cf        <= s_axi_wdata;
          8'h30: r_dst_w         <= s_axi_wdata;
          8'h34: r_dst_h         <= s_axi_wdata;
          8'h38: r_origin_x      <= s_axi_wdata;
          8'h3C: r_origin_y      <= s_axi_wdata;
          8'h40: r_bbox_x0       <= s_axi_wdata;
          8'h44: r_bbox_y0       <= s_axi_wdata;
          8'h48: r_bbox_x1       <= s_axi_wdata;
          8'h4C: r_bbox_y1       <= s_axi_wdata;
          8'h50: r_color         <= s_axi_wdata;
          8'h54: r_opa           <= s_axi_wdata;
          8'h58: r_aa_mode       <= s_axi_wdata;
          8'h5C: r_fill_rule     <= s_axi_wdata;
          8'h60: r_flat_tol      <= s_axi_wdata;
          8'h64: r_flags         <= s_axi_wdata;
          default: ;
        endcase
        s_axi_bvalid <= 1'b1;
        s_axi_bresp  <= 2'b00;
        aw_hs <= 1'b0;
        w_hs  <= 1'b0;
      end

      if (s_axi_bvalid && s_axi_bready) begin
        s_axi_bvalid <= 1'b0;
      end

      // P0 fill timer (stand-in for flatten/scan/write)
      if (busy) begin
        r_perf <= r_perf + 1;
        if (fill_cnt == 0) begin
          busy <= 1'b0;
          r_status <= 32'h2; // DONE
          irq_pending <= 1'b1;
        end else begin
          fill_cnt <= fill_cnt - 1'b1;
        end
      end
    end
  end

  // ---- AXI-Lite read ----
  always @(posedge aclk) begin
    if (!aresetn) begin
      s_axi_arready <= 1'b0;
      s_axi_rvalid  <= 1'b0;
      s_axi_rresp   <= 2'b00;
      s_axi_rdata   <= 32'h0;
    end else begin
      if (!s_axi_arready && s_axi_arvalid) begin
        s_axi_arready <= 1'b1;
        case (s_axi_araddr[7:0])
          8'h00: s_axi_rdata <= ID_VAL;
          8'h04: s_axi_rdata <= VER_VAL;
          8'h08: s_axi_rdata <= r_ctrl;
          8'h0C: s_axi_rdata <= r_status;
          8'h10: s_axi_rdata <= r_outline_lo;
          8'h14: s_axi_rdata <= r_outline_hi;
          8'h18: s_axi_rdata <= r_outline_bytes;
          8'h1C: s_axi_rdata <= r_seg_count;
          8'h20: s_axi_rdata <= r_dst_lo;
          8'h24: s_axi_rdata <= r_dst_hi;
          8'h28: s_axi_rdata <= r_dst_stride;
          8'h2C: s_axi_rdata <= r_dst_cf;
          8'h30: s_axi_rdata <= r_dst_w;
          8'h34: s_axi_rdata <= r_dst_h;
          8'h38: s_axi_rdata <= r_origin_x;
          8'h3C: s_axi_rdata <= r_origin_y;
          8'h40: s_axi_rdata <= r_bbox_x0;
          8'h44: s_axi_rdata <= r_bbox_y0;
          8'h48: s_axi_rdata <= r_bbox_x1;
          8'h4C: s_axi_rdata <= r_bbox_y1;
          8'h50: s_axi_rdata <= r_color;
          8'h54: s_axi_rdata <= r_opa;
          8'h58: s_axi_rdata <= r_aa_mode;
          8'h5C: s_axi_rdata <= r_fill_rule;
          8'h60: s_axi_rdata <= r_flat_tol;
          8'h64: s_axi_rdata <= r_flags;
          8'h80: s_axi_rdata <= r_perf;
          default: s_axi_rdata <= 32'h0;
        endcase
        s_axi_rresp  <= 2'b00;
        s_axi_rvalid <= 1'b1;
      end else begin
        s_axi_arready <= 1'b0;
      end

      if (s_axi_rvalid && s_axi_rready) begin
        s_axi_rvalid <= 1'b0;
      end
    end
  end

endmodule
