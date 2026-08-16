// P1e Font Vector IP: AXI4-Lite control + AXI4 Master
// P0 path: SEG_COUNT==0 or OUTLINE_BYTES==0 ? solid A8 rectangle (COLOR[7:0])
// P1a/b: READ outline, MOVE/LINE/CLOSE/QUAD/CUBIC edges (Q8.8), Odd/Even scan
// P1c: Coverage AA via r_aa_mode (1x/4x/8x) subsample Y + cover[] accumulate
// P1e: Adaptive flatten via FLAT_TOL (L-inf mid-chord; no multiply)
`timescale 1ns / 1ps

module font_vec_ip_p0 #(
  parameter integer C_S_AXI_DATA_WIDTH = 32,
  parameter integer C_S_AXI_ADDR_WIDTH = 16,
  parameter integer C_M_AXI_ADDR_WIDTH = 32,
  parameter integer C_M_AXI_DATA_WIDTH = 32,
  parameter integer MAX_DIM            = 64,
  parameter integer MAX_EDGES          = 64,
  parameter integer MAX_XINGS          = 16,
  parameter integer MAX_SEGS           = 256
) (
  input  wire                          aclk,
  input  wire                          aresetn,

  /* AXI4-Lite slave */
  input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_awaddr,
  input  wire                          s_axi_awvalid,
  output wire                          s_axi_awready,
  input  wire [C_S_AXI_DATA_WIDTH-1:0] s_axi_wdata,
  input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb,
  input  wire                          s_axi_wvalid,
  output wire                          s_axi_wready,
  output wire [1:0]                    s_axi_bresp,
  output wire                          s_axi_bvalid,
  input  wire                          s_axi_bready,
  input  wire [C_S_AXI_ADDR_WIDTH-1:0] s_axi_araddr,
  input  wire                          s_axi_arvalid,
  output wire                          s_axi_arready,
  output wire [C_S_AXI_DATA_WIDTH-1:0] s_axi_rdata,
  output wire [1:0]                    s_axi_rresp,
  output wire                          s_axi_rvalid,
  input  wire                          s_axi_rready,

  /* AXI4 master (read + write) */
  output wire [C_M_AXI_ADDR_WIDTH-1:0] m_axi_awaddr,
  output wire [7:0]                    m_axi_awlen,
  output wire [2:0]                    m_axi_awsize,
  output wire [1:0]                    m_axi_awburst,
  output wire                          m_axi_awlock,
  output wire [3:0]                    m_axi_awcache,
  output wire [2:0]                    m_axi_awprot,
  output wire [3:0]                    m_axi_awqos,
  output wire                          m_axi_awvalid,
  input  wire                          m_axi_awready,
  output wire [C_M_AXI_DATA_WIDTH-1:0] m_axi_wdata,
  output wire [(C_M_AXI_DATA_WIDTH/8)-1:0] m_axi_wstrb,
  output wire                          m_axi_wlast,
  output wire                          m_axi_wvalid,
  input  wire                          m_axi_wready,
  input  wire [1:0]                    m_axi_bresp,
  input  wire                          m_axi_bvalid,
  output wire                          m_axi_bready,
  output wire [C_M_AXI_ADDR_WIDTH-1:0] m_axi_araddr,
  output wire [7:0]                    m_axi_arlen,
  output wire [2:0]                    m_axi_arsize,
  output wire [1:0]                    m_axi_arburst,
  output wire                          m_axi_arlock,
  output wire [3:0]                    m_axi_arcache,
  output wire [2:0]                    m_axi_arprot,
  output wire [3:0]                    m_axi_arqos,
  output wire                          m_axi_arvalid,
  input  wire                          m_axi_arready,
  input  wire [C_M_AXI_DATA_WIDTH-1:0] m_axi_rdata,
  input  wire [1:0]                    m_axi_rresp,
  input  wire                          m_axi_rlast,
  input  wire                          m_axi_rvalid,
  output wire                          m_axi_rready,

  output wire                          irq
);

  localparam ID_VAL  = 32'h4656_4543; // 'FVEC'
  localparam VER_VAL = 32'h0001_0007; /* P1e adaptive FLAT_TOL */
  localparam integer ADDR_LSB = 2;
  localparam integer OPT_MEM_ADDR_BITS = 5;
  localparam integer MAX_FLAT_STACK = 12;
  localparam integer MAX_FLAT_DEPTH = 5; /* hard cap; adaptive may emit earlier */

  localparam [4:0] ST_IDLE      = 5'd0;
  localparam [4:0] ST_P0_ISSUE  = 5'd1;
  localparam [4:0] ST_P0_WAIT_B = 5'd2;
  localparam [4:0] ST_DONE      = 5'd3;
  localparam [4:0] ST_ERR       = 5'd4;
  localparam [4:0] ST_AR        = 5'd5;
  localparam [4:0] ST_RDATA     = 5'd6;
  localparam [4:0] ST_DECODE    = 5'd7;
  localparam [4:0] ST_SCAN_COL  = 5'd8;
  localparam [4:0] ST_SCAN_SORT = 5'd9;
  localparam [4:0] ST_SCAN_PAIR = 5'd10;
  localparam [4:0] ST_WR_ISSUE  = 5'd11;
  localparam [4:0] ST_WR_WAIT_B = 5'd12;
  localparam [4:0] ST_SCAN_DIV  = 5'd13;
  localparam [4:0] ST_FLAT      = 5'd14;
  localparam [4:0] ST_AA_CLR    = 5'd15;
  localparam [4:0] ST_AA_ACC    = 5'd16;

  localparam [7:0] OP_MOVE  = 8'd0;
  localparam [7:0] OP_LINE  = 8'd1;
  localparam [7:0] OP_QUAD  = 8'd2;
  localparam [7:0] OP_CUBIC = 8'd3;
  localparam [7:0] OP_CLOSE = 8'd4;
  localparam [7:0] OP_END   = 8'd5;

  localparam [7:0] ERR_AXI_R    = 8'd1;
  localparam [7:0] ERR_AXI_W    = 8'd2;
  localparam [7:0] ERR_SEG_FMT  = 8'd3;
  localparam [7:0] ERR_EDGE_OVF = 8'd4;

  reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr, axi_araddr;
  reg axi_awready, axi_wready, axi_bvalid, axi_arready, axi_rvalid;
  reg [1:0] axi_bresp, axi_rresp;
  reg [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;
  reg aw_en;

  reg [31:0] r_ctrl, r_status;
  reg [31:0] r_outline_lo, r_outline_hi, r_outline_bytes, r_seg_count;
  reg [31:0] r_dst_lo, r_dst_hi, r_dst_stride, r_dst_cf, r_dst_w, r_dst_h;
  reg [31:0] r_origin_x, r_origin_y;
  reg [31:0] r_bbox_x0, r_bbox_y0, r_bbox_x1, r_bbox_y1;
  reg [31:0] r_color, r_opa, r_aa_mode, r_fill_rule, r_flat_tol, r_flags;
  reg [31:0] r_perf;
  reg irq_pending;
  reg busy;
  reg abort_req;
  reg [7:0] err_code;

  reg [4:0]  m_state;
  reg        p1a_mode;
  reg [31:0] fill_base;
  reg [31:0] fill_stride;
  reg [7:0]  fill_w, fill_h;
  reg [7:0]  fill_pix;
  reg [7:0]  cur_x, cur_y;
  reg [2:0]  beat_n;
  reg [31:0] beat_addr;
  reg [31:0] beat_data;
  reg [3:0]  beat_strb;
  reg [2:0]  beat_size;
  reg        aw_done, w_done;
  reg        beat_loaded;

  reg [31:0] outline_base;
  reg [15:0] seg_total;
  reg [15:0] seg_idx;
  reg [31:0] ar_addr;
  reg [1:0]  rword_i;
  reg [31:0] seg_w0, seg_w1, seg_w2, seg_w3;
  reg        ar_issued;

  reg signed [15:0] cur_qx, cur_qy;
  reg signed [15:0] path_qx, path_qy;
  reg [6:0]  edge_n;
  reg signed [15:0] e_x0 [0:MAX_EDGES-1];
  reg signed [15:0] e_y0 [0:MAX_EDGES-1];
  reg signed [15:0] e_x1 [0:MAX_EDGES-1];
  reg signed [15:0] e_y1 [0:MAX_EDGES-1];

  reg [7:0]  scan_y;
  reg [6:0]  edge_i;
  reg [4:0]  xing_n;
  reg signed [15:0] xings [0:MAX_XINGS-1];
  reg [4:0]  sort_i;
  reg        sort_pass_swap;
  reg [4:0]  pair_i;
  reg [7:0]  span_x0, span_x1;

  /* P1c coverage AA */
  reg [3:0]  aa_n;
  reg [3:0]  aa_i;
  reg        aa_wr_mode;
  reg [3:0]  cover [0:MAX_DIM-1];

  /* Multicycle signed? (toward-zero) ? comb `/` blew timing at 100 MHz (~30 ns). */
  reg signed [15:0] div_x0;
  reg signed [31:0] div_num, div_den;
  reg        div_neg;
  reg [31:0] div_uN, div_uD, div_q, div_r;
  reg [5:0]  div_bit;
  reg        div_busy;

  /* P1b flatten stack (Q8.8). Cubic uses x3/y3; quad ignores. */
  reg        flat_cubic;
  reg [3:0]  flat_n;
  reg signed [15:0] flat_end_x, flat_end_y;
  reg signed [15:0] flat_tol;
  reg signed [15:0] fs_x0 [0:MAX_FLAT_STACK-1];
  reg signed [15:0] fs_y0 [0:MAX_FLAT_STACK-1];
  reg signed [15:0] fs_x1 [0:MAX_FLAT_STACK-1];
  reg signed [15:0] fs_y1 [0:MAX_FLAT_STACK-1];
  reg signed [15:0] fs_x2 [0:MAX_FLAT_STACK-1];
  reg signed [15:0] fs_y2 [0:MAX_FLAT_STACK-1];
  reg signed [15:0] fs_x3 [0:MAX_FLAT_STACK-1];
  reg signed [15:0] fs_y3 [0:MAX_FLAT_STACK-1];
  reg [2:0]  fs_dep [0:MAX_FLAT_STACK-1];

  reg [C_S_AXI_DATA_WIDTH-1:0] reg_data_out;
  wire slv_reg_wren;
  wire slv_reg_rden;

  wire [31:0] pix_addr = fill_base + ({24'b0, cur_y} * fill_stride) + {24'b0, cur_x};
  wire [7:0]  rem_limit = p1a_mode ? (span_x1 - cur_x) : (fill_w - cur_x);
  wire        do_word  = !aa_wr_mode &&
                         (pix_addr[1:0] == 2'b00) && (rem_limit >= 8'd4);

  wire start_pulse = slv_reg_wren &&
                     (axi_awaddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB] == 6'h02) &&
                     s_axi_wdata[0] && !busy && (m_state == ST_IDLE);
  wire abort_pulse = slv_reg_wren &&
                     (axi_awaddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB] == 6'h02) &&
                     s_axi_wdata[1] && busy;
  wire irq_clr_pulse = slv_reg_wren &&
                       (axi_awaddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB] == 6'h02) &&
                       s_axi_wdata[3];

  wire [7:0] start_w = (r_dst_w == 0) ? 8'd0 :
                       (r_dst_w > MAX_DIM) ? MAX_DIM[7:0] : r_dst_w[7:0];
  wire [7:0] start_h = (r_dst_h == 0) ? 8'd0 :
                       (r_dst_h > MAX_DIM) ? MAX_DIM[7:0] : r_dst_h[7:0];
  wire [31:0] start_stride = (r_dst_stride == 0) ? r_dst_w : r_dst_stride;

  wire        use_p1a = (r_seg_count != 0) && (r_outline_bytes != 0);
  wire [31:0] segs_from_bytes = r_outline_bytes >> 4;
  wire [31:0] segs_raw =
      (r_seg_count < segs_from_bytes) ? r_seg_count : segs_from_bytes;
  wire [15:0] start_segs =
      (segs_raw > MAX_SEGS) ? MAX_SEGS[15:0] : segs_raw[15:0];
  /* 16-bit product: 8b*8b>>8 truncates to 0 in Verilog */
  wire [15:0] alpha_prod  = 16'h00FF * {8'h00, r_opa[7:0]};
  wire [7:0]  start_alpha = alpha_prod[15:8];
  wire [3:0]  start_aa_n  =
      (r_aa_mode[1:0] == 2'd1) ? 4'd4 :
      (r_aa_mode[1:0] == 2'd2) ? 4'd8 : 4'd1;

  wire [7:0]  seg_op = seg_w0[7:0];
  wire signed [15:0] seg_x0 = seg_w0[31:16];
  wire signed [15:0] seg_y0 = seg_w1[15:0];
  wire signed [15:0] seg_x1 = seg_w1[31:16];
  wire signed [15:0] seg_y1 = seg_w2[15:0];
  wire signed [15:0] seg_x2 = seg_w2[31:16];
  wire signed [15:0] seg_y2 = seg_w3[15:0];

  /* Subsample Y in Q8.8 (scan_y stays integer row) */
  wire signed [15:0] sample_y_q88 =
      (aa_n == 4'd1) ? $signed({scan_y, 8'h80}) :
      (aa_n == 4'd4) ? $signed({scan_y, 8'h00}) +
                       ((aa_i == 4'd0) ? 16'sh0020 :
                        (aa_i == 4'd1) ? 16'sh0060 :
                        (aa_i == 4'd2) ? 16'sh00A0 : 16'sh00E0) :
      /* 8x: 0x10,0x30,...,0xF0 */
      $signed({scan_y, 8'h00}) + 16'sh0010 +
        $signed({1'b0, aa_i[2:0], 5'b0});

  wire signed [15:0] col_y0 = e_y0[edge_i];
  wire signed [15:0] col_y1 = e_y1[edge_i];
  wire signed [15:0] col_x0 = e_x0[edge_i];
  wire signed [15:0] col_x1 = e_x1[edge_i];
  wire        edge_hits =
      (edge_i < edge_n) &&
      ($signed(sample_y_q88) >= col_y0) &&
      ($signed(sample_y_q88) <  col_y1);
  wire signed [31:0] dx32 = $signed({{16{col_x1[15]}}, col_x1}) -
                            $signed({{16{col_x0[15]}}, col_x0});
  wire signed [31:0] dy32 = $signed({{16{col_y1[15]}}, col_y1}) -
                            $signed({{16{col_y0[15]}}, col_y0});
  wire signed [31:0] dy_scan = $signed({{16{sample_y_q88[15]}}, sample_y_q88}) -
                               $signed({{16{col_y0[15]}}, col_y0});

  /* Pair fill: floor Q8.8 xings to pixel ints, clip to [0,fill_w] */
  wire signed [15:0] pair_lo_s = xings[pair_i] >>> 8;
  wire signed [15:0] pair_hi_s = xings[pair_i + 5'd1] >>> 8;
  wire [7:0] pair_lo_u =
      (pair_lo_s < 0) ? 8'd0 :
      (pair_lo_s >= $signed({8'b0, fill_w})) ? fill_w : pair_lo_s[7:0];
  wire [7:0] pair_hi_u =
      (pair_hi_s < 0) ? 8'd0 :
      (pair_hi_s >= $signed({8'b0, fill_w})) ? fill_w : pair_hi_s[7:0];

  wire [11:0] cov_alpha_prod = {8'b0, cover[cur_x]} * {4'b0, fill_pix};
  wire [7:0]  cov_alpha =
      (aa_n == 4'd4) ? cov_alpha_prod[9:2] :
      (aa_n == 4'd8) ? cov_alpha_prod[10:3] :
      fill_pix;

  wire [15:0] seg_next = seg_idx + 16'd1;
  wire        segs_done = (seg_next >= seg_total);

  assign s_axi_awready = axi_awready;
  assign s_axi_wready  = axi_wready;
  assign s_axi_bresp   = axi_bresp;
  assign s_axi_bvalid  = axi_bvalid;
  assign s_axi_arready = axi_arready;
  assign s_axi_rdata   = axi_rdata;
  assign s_axi_rresp   = axi_rresp;
  assign s_axi_rvalid  = axi_rvalid;
  assign irq = irq_pending & r_ctrl[2];

  assign m_axi_awaddr  = beat_addr;
  assign m_axi_awlen   = 8'd0;
  assign m_axi_awsize  = beat_size;
  assign m_axi_awburst = 2'b01;
  assign m_axi_awlock  = 1'b0;
  assign m_axi_awcache = 4'b0011;
  assign m_axi_awprot  = 3'b000;
  assign m_axi_awqos   = 4'b0;
  assign m_axi_awvalid = ((m_state == ST_P0_ISSUE) || (m_state == ST_WR_ISSUE)) &&
                         beat_loaded && !aw_done;
  assign m_axi_wdata   = beat_data;
  assign m_axi_wstrb   = beat_strb;
  assign m_axi_wlast   = 1'b1;
  assign m_axi_wvalid  = ((m_state == ST_P0_ISSUE) || (m_state == ST_WR_ISSUE)) &&
                         beat_loaded && !w_done;
  assign m_axi_bready  = (m_state == ST_P0_WAIT_B) || (m_state == ST_WR_WAIT_B);

  assign m_axi_araddr  = ar_addr;
  assign m_axi_arlen   = 8'd3;
  assign m_axi_arsize  = 3'd2;
  assign m_axi_arburst = 2'b01;
  assign m_axi_arlock  = 1'b0;
  assign m_axi_arcache = 4'b0011;
  assign m_axi_arprot  = 3'b000;
  assign m_axi_arqos   = 4'b0;
  assign m_axi_arvalid = (m_state == ST_AR) && !ar_issued;
  assign m_axi_rready  = (m_state == ST_RDATA);

  always @(posedge aclk) begin
    if (!aresetn) begin
      axi_awready <= 1'b0;
      aw_en <= 1'b1;
    end else begin
      if (~axi_awready && s_axi_awvalid && s_axi_wvalid && aw_en) begin
        axi_awready <= 1'b1;
        aw_en <= 1'b0;
      end else if (s_axi_bready && axi_bvalid) begin
        aw_en <= 1'b1;
        axi_awready <= 1'b0;
      end else begin
        axi_awready <= 1'b0;
      end
    end
  end

  always @(posedge aclk) begin
    if (!aresetn)
      axi_awaddr <= {C_S_AXI_ADDR_WIDTH{1'b0}};
    else if (~axi_awready && s_axi_awvalid && s_axi_wvalid && aw_en)
      axi_awaddr <= s_axi_awaddr;
  end

  always @(posedge aclk) begin
    if (!aresetn)
      axi_wready <= 1'b0;
    else if (~axi_wready && s_axi_wvalid && s_axi_awvalid && aw_en)
      axi_wready <= 1'b1;
    else
      axi_wready <= 1'b0;
  end

  assign slv_reg_wren = axi_wready && s_axi_wvalid && axi_awready && s_axi_awvalid;

  always @(posedge aclk) begin
    if (!aresetn) begin
      axi_bvalid <= 1'b0;
      axi_bresp  <= 2'b00;
    end else if (axi_awready && s_axi_awvalid && ~axi_bvalid && axi_wready && s_axi_wvalid) begin
      axi_bvalid <= 1'b1;
      axi_bresp  <= 2'b00;
    end else if (s_axi_bready && axi_bvalid) begin
      axi_bvalid <= 1'b0;
    end
  end

  always @(posedge aclk) begin
    if (!aresetn) begin
      axi_arready <= 1'b0;
      axi_araddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
    end else if (~axi_arready && s_axi_arvalid) begin
      axi_arready <= 1'b1;
      axi_araddr  <= s_axi_araddr;
    end else begin
      axi_arready <= 1'b0;
    end
  end

  always @(posedge aclk) begin
    if (!aresetn) begin
      axi_rvalid <= 1'b0;
      axi_rresp  <= 2'b00;
    end else if (axi_arready && s_axi_arvalid && ~axi_rvalid) begin
      axi_rvalid <= 1'b1;
      axi_rresp  <= 2'b00;
    end else if (axi_rvalid && s_axi_rready) begin
      axi_rvalid <= 1'b0;
    end
  end

  assign slv_reg_rden = axi_arready & s_axi_arvalid & ~axi_rvalid;

  always @(*) begin
    case (axi_araddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB])
      6'h00: reg_data_out = ID_VAL;
      6'h01: reg_data_out = VER_VAL;
      6'h02: reg_data_out = r_ctrl;
      6'h03: reg_data_out = r_status;
      6'h04: reg_data_out = r_outline_lo;
      6'h05: reg_data_out = r_outline_hi;
      6'h06: reg_data_out = r_outline_bytes;
      6'h07: reg_data_out = r_seg_count;
      6'h08: reg_data_out = r_dst_lo;
      6'h09: reg_data_out = r_dst_hi;
      6'h0A: reg_data_out = r_dst_stride;
      6'h0B: reg_data_out = r_dst_cf;
      6'h0C: reg_data_out = r_dst_w;
      6'h0D: reg_data_out = r_dst_h;
      6'h0E: reg_data_out = r_origin_x;
      6'h0F: reg_data_out = r_origin_y;
      6'h10: reg_data_out = r_bbox_x0;
      6'h11: reg_data_out = r_bbox_y0;
      6'h12: reg_data_out = r_bbox_x1;
      6'h13: reg_data_out = r_bbox_y1;
      6'h14: reg_data_out = r_color;
      6'h15: reg_data_out = r_opa;
      6'h16: reg_data_out = r_aa_mode;
      6'h17: reg_data_out = r_fill_rule;
      6'h18: reg_data_out = r_flat_tol;
      6'h19: reg_data_out = r_flags;
      6'h20: reg_data_out = r_perf;
      default: reg_data_out = 32'h0;
    endcase
  end

  always @(posedge aclk) begin
    if (!aresetn)
      axi_rdata <= 32'h0;
    else if (slv_reg_rden)
      axi_rdata <= reg_data_out;
  end

  always @(posedge aclk) begin
    if (!aresetn) begin
      r_ctrl <= 0; r_status <= 0;
      r_outline_lo <= 0; r_outline_hi <= 0; r_outline_bytes <= 0; r_seg_count <= 0;
      r_dst_lo <= 0; r_dst_hi <= 0; r_dst_stride <= 0; r_dst_cf <= 0;
      r_dst_w <= 0; r_dst_h <= 0; r_origin_x <= 0; r_origin_y <= 0;
      r_bbox_x0 <= 0; r_bbox_y0 <= 0; r_bbox_x1 <= 0; r_bbox_y1 <= 0;
      r_color <= 0; r_opa <= 32'hFF; r_aa_mode <= 0; r_fill_rule <= 0;
      r_flat_tol <= 32'h0040; r_flags <= 0; r_perf <= 0;
      irq_pending <= 1'b0;
      busy <= 1'b0;
      abort_req <= 1'b0;
      err_code <= 8'd0;
      m_state <= ST_IDLE;
      p1a_mode <= 1'b0;
      fill_base <= 0; fill_stride <= 0; fill_w <= 0; fill_h <= 0; fill_pix <= 0;
      cur_x <= 0; cur_y <= 0;
      beat_n <= 0; beat_addr <= 0; beat_data <= 0; beat_strb <= 0; beat_size <= 0;
      aw_done <= 1'b0; w_done <= 1'b0; beat_loaded <= 1'b0;
      outline_base <= 0; seg_total <= 0; seg_idx <= 0;
      ar_addr <= 0; rword_i <= 0; seg_w0 <= 0; seg_w1 <= 0; seg_w2 <= 0; seg_w3 <= 0;
      ar_issued <= 1'b0;
      cur_qx <= 0; cur_qy <= 0; path_qx <= 0; path_qy <= 0;
      edge_n <= 0; edge_i <= 0;
      scan_y <= 0; xing_n <= 0; sort_i <= 0; sort_pass_swap <= 1'b0;
      pair_i <= 0; span_x0 <= 0; span_x1 <= 0;
      aa_n <= 4'd1; aa_i <= 4'd0; aa_wr_mode <= 1'b0;
      div_x0 <= 0; div_num <= 0; div_den <= 0; div_neg <= 1'b0;
      div_uN <= 0; div_uD <= 0; div_q <= 0; div_r <= 0;
      div_bit <= 0; div_busy <= 1'b0;
      flat_cubic <= 1'b0; flat_n <= 0;
      flat_end_x <= 0; flat_end_y <= 0; flat_tol <= 16'sh0040;
    end else begin
      if (slv_reg_wren) begin
        case (axi_awaddr[ADDR_LSB+OPT_MEM_ADDR_BITS:ADDR_LSB])
          6'h02: r_ctrl <= {28'h0, s_axi_wdata[3:0]};
          6'h04: r_outline_lo    <= s_axi_wdata;
          6'h05: r_outline_hi    <= s_axi_wdata;
          6'h06: r_outline_bytes <= s_axi_wdata;
          6'h07: r_seg_count     <= s_axi_wdata;
          6'h08: r_dst_lo        <= s_axi_wdata;
          6'h09: r_dst_hi        <= s_axi_wdata;
          6'h0A: r_dst_stride    <= s_axi_wdata;
          6'h0B: r_dst_cf        <= s_axi_wdata;
          6'h0C: r_dst_w         <= s_axi_wdata;
          6'h0D: r_dst_h         <= s_axi_wdata;
          6'h0E: r_origin_x      <= s_axi_wdata;
          6'h0F: r_origin_y      <= s_axi_wdata;
          6'h10: r_bbox_x0       <= s_axi_wdata;
          6'h11: r_bbox_y0       <= s_axi_wdata;
          6'h12: r_bbox_x1       <= s_axi_wdata;
          6'h13: r_bbox_y1       <= s_axi_wdata;
          6'h14: r_color         <= s_axi_wdata;
          6'h15: r_opa           <= s_axi_wdata;
          6'h16: r_aa_mode       <= s_axi_wdata;
          6'h17: r_fill_rule     <= s_axi_wdata;
          6'h18: r_flat_tol      <= s_axi_wdata;
          6'h19: r_flags         <= s_axi_wdata;
          default: ;
        endcase
      end

      if (irq_clr_pulse)
        irq_pending <= 1'b0;
      if (abort_pulse)
        abort_req <= 1'b1;

      case (m_state)
        ST_IDLE: begin
          aw_done <= 1'b0;
          w_done <= 1'b0;
          beat_loaded <= 1'b0;
          ar_issued <= 1'b0;
          if (start_pulse) begin
            fill_base   <= r_dst_lo;
            fill_stride <= start_stride;
            fill_w      <= start_w;
            fill_h      <= start_h;
            cur_x <= 0;
            cur_y <= 0;
            abort_req <= 1'b0;
            err_code <= 8'd0;
            r_perf <= 0;
            edge_n <= 0;
            seg_idx <= 0;
            aa_n <= start_aa_n;
            aa_i <= 4'd0;
            aa_wr_mode <= 1'b0;
            if (start_w == 0 || start_h == 0) begin
              busy <= 1'b0;
              r_status <= 32'h2;
              irq_pending <= 1'b1;
            end else if (!use_p1a) begin
              p1a_mode <= 1'b0;
              fill_pix <= r_color[7:0];
              busy <= 1'b1;
              r_status <= 32'h1;
              m_state <= ST_P0_ISSUE;
            end else if (start_segs == 0) begin
              p1a_mode <= 1'b1;
              fill_pix <= start_alpha;
              busy <= 1'b1;
              r_status <= 32'h1;
              scan_y <= 0;
              edge_i <= 0;
              xing_n <= 0;
              if (start_aa_n > 4'd1) begin
                cur_x <= 0;
                m_state <= ST_AA_CLR;
              end else
                m_state <= ST_SCAN_COL;
            end else begin
              p1a_mode <= 1'b1;
              fill_pix <= start_alpha;
              outline_base <= r_outline_lo;
              seg_total <= start_segs;
              cur_qx <= 0; cur_qy <= 0;
              path_qx <= 0; path_qy <= 0;
              busy <= 1'b1;
              r_status <= 32'h1;
              ar_addr <= r_outline_lo;
              ar_issued <= 1'b0;
              rword_i <= 2'd0;
              m_state <= ST_AR;
            end
          end
        end

        ST_P0_ISSUE: begin
          r_perf <= r_perf + 1;
          if (!beat_loaded) begin
            beat_addr <= pix_addr;
            beat_data <= {4{fill_pix}};
            if (do_word) begin
              beat_n    <= 3'd4;
              beat_size <= 3'd2;
              beat_strb <= 4'b1111;
            end else begin
              beat_n    <= 3'd1;
              beat_size <= 3'd0;
              beat_strb <= 4'b0001 << pix_addr[1:0];
            end
            beat_loaded <= 1'b1;
            aw_done <= 1'b0;
            w_done <= 1'b0;
          end else begin
            if (m_axi_awvalid && m_axi_awready)
              aw_done <= 1'b1;
            if (m_axi_wvalid && m_axi_wready)
              w_done <= 1'b1;
            if ((aw_done || (m_axi_awvalid && m_axi_awready)) &&
                (w_done  || (m_axi_wvalid  && m_axi_wready))) begin
              beat_loaded <= 1'b0;
              aw_done <= 1'b0;
              w_done <= 1'b0;
              m_state <= ST_P0_WAIT_B;
            end
          end
        end

        ST_P0_WAIT_B: begin
          r_perf <= r_perf + 1;
          if (m_axi_bvalid && m_axi_bready) begin
            if (m_axi_bresp[1]) begin
              err_code <= ERR_AXI_W;
              m_state <= ST_ERR;
            end else if (abort_req) begin
              err_code <= 8'd0;
              m_state <= ST_ERR;
            end else if ((cur_x + {5'b0, beat_n}) >= fill_w) begin
              cur_x <= 0;
              if ((cur_y + 8'd1) >= fill_h)
                m_state <= ST_DONE;
              else begin
                cur_y   <= cur_y + 8'd1;
                m_state <= ST_P0_ISSUE;
              end
            end else begin
              cur_x   <= cur_x + {5'b0, beat_n};
              m_state <= ST_P0_ISSUE;
            end
          end
        end

        ST_AR: begin
          r_perf <= r_perf + 1;
          if (abort_req && !ar_issued) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else if (m_axi_arvalid && m_axi_arready) begin
            ar_issued <= 1'b1;
            rword_i <= 2'd0;
            m_state <= ST_RDATA;
          end
        end

        ST_RDATA: begin
          r_perf <= r_perf + 1;
          if (m_axi_rvalid && m_axi_rready) begin
            if (m_axi_rresp[1]) begin
              err_code <= ERR_AXI_R;
              m_state <= ST_ERR;
            end else begin
              case (rword_i)
                2'd0: seg_w0 <= m_axi_rdata;
                2'd1: seg_w1 <= m_axi_rdata;
                2'd2: seg_w2 <= m_axi_rdata;
                default: seg_w3 <= m_axi_rdata;
              endcase
              if (m_axi_rlast || (rword_i == 2'd3)) begin
                ar_issued <= 1'b0;
                if (abort_req) begin
                  err_code <= 8'd0;
                  m_state <= ST_ERR;
                end else begin
                  m_state <= ST_DECODE;
                end
              end else begin
                rword_i <= rword_i + 2'd1;
              end
            end
          end
        end

        ST_DECODE: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else begin
            case (seg_op)
              OP_MOVE: begin
                cur_qx  <= seg_x0;
                cur_qy  <= seg_y0;
                path_qx <= seg_x0;
                path_qy <= seg_y0;
                seg_idx <= seg_next;
                if (segs_done) begin
                  scan_y <= 0;
                  aa_i <= 4'd0;
                  if (aa_n > 4'd1) begin
                    cur_x <= 0;
                    m_state <= ST_AA_CLR;
                  end else begin
                    edge_i <= 0;
                    xing_n <= 0;
                    m_state <= ST_SCAN_COL;
                  end
                end else begin
                  ar_addr <= outline_base + ({16'b0, seg_next} << 4);
                  ar_issued <= 1'b0;
                  m_state <= ST_AR;
                end
              end

              OP_LINE: begin
                if ((cur_qy != seg_y0) && (edge_n >= MAX_EDGES[6:0])) begin
                  err_code <= ERR_EDGE_OVF;
                  m_state <= ST_ERR;
                end else begin
                  if (cur_qy != seg_y0) begin
                    if (cur_qy < seg_y0) begin
                      e_x0[edge_n] <= cur_qx;
                      e_y0[edge_n] <= cur_qy;
                      e_x1[edge_n] <= seg_x0;
                      e_y1[edge_n] <= seg_y0;
                    end else begin
                      e_x0[edge_n] <= seg_x0;
                      e_y0[edge_n] <= seg_y0;
                      e_x1[edge_n] <= cur_qx;
                      e_y1[edge_n] <= cur_qy;
                    end
                    edge_n <= edge_n + 7'd1;
                  end
                  cur_qx <= seg_x0;
                  cur_qy <= seg_y0;
                  seg_idx <= seg_next;
                  if (segs_done) begin
                    scan_y <= 0;
                    aa_i <= 4'd0;
                    if (aa_n > 4'd1) begin
                      cur_x <= 0;
                      m_state <= ST_AA_CLR;
                    end else begin
                      edge_i <= 0;
                      xing_n <= 0;
                      m_state <= ST_SCAN_COL;
                    end
                  end else begin
                    ar_addr <= outline_base + ({16'b0, seg_next} << 4);
                    ar_issued <= 1'b0;
                    m_state <= ST_AR;
                  end
                end
              end

              OP_CLOSE: begin
                if ((cur_qy != path_qy) && (edge_n >= MAX_EDGES[6:0])) begin
                  err_code <= ERR_EDGE_OVF;
                  m_state <= ST_ERR;
                end else begin
                  if (cur_qy != path_qy) begin
                    if (cur_qy < path_qy) begin
                      e_x0[edge_n] <= cur_qx;
                      e_y0[edge_n] <= cur_qy;
                      e_x1[edge_n] <= path_qx;
                      e_y1[edge_n] <= path_qy;
                    end else begin
                      e_x0[edge_n] <= path_qx;
                      e_y0[edge_n] <= path_qy;
                      e_x1[edge_n] <= cur_qx;
                      e_y1[edge_n] <= cur_qy;
                    end
                    edge_n <= edge_n + 7'd1;
                  end
                  cur_qx <= path_qx;
                  cur_qy <= path_qy;
                  seg_idx <= seg_next;
                  if (segs_done) begin
                    scan_y <= 0;
                    aa_i <= 4'd0;
                    if (aa_n > 4'd1) begin
                      cur_x <= 0;
                      m_state <= ST_AA_CLR;
                    end else begin
                      edge_i <= 0;
                      xing_n <= 0;
                      m_state <= ST_SCAN_COL;
                    end
                  end else begin
                    ar_addr <= outline_base + ({16'b0, seg_next} << 4);
                    ar_issued <= 1'b0;
                    m_state <= ST_AR;
                  end
                end
              end

              OP_END: begin
                scan_y <= 0;
                aa_i <= 4'd0;
                if (aa_n > 4'd1) begin
                  cur_x <= 0;
                  m_state <= ST_AA_CLR;
                end else begin
                  edge_i <= 0;
                  xing_n <= 0;
                  m_state <= ST_SCAN_COL;
                end
              end

              OP_QUAD: begin
                flat_cubic <= 1'b0;
                flat_tol   <= r_flat_tol[15:0];
                flat_end_x <= seg_x0;
                flat_end_y <= seg_y0;
                fs_x0[0] <= cur_qx; fs_y0[0] <= cur_qy;
                fs_x1[0] <= seg_x1; fs_y1[0] <= seg_y1;
                fs_x2[0] <= seg_x0; fs_y2[0] <= seg_y0;
                fs_x3[0] <= 0;     fs_y3[0] <= 0;
                fs_dep[0] <= 3'd0;
                flat_n <= 4'd1;
                m_state <= ST_FLAT;
              end

              OP_CUBIC: begin
                flat_cubic <= 1'b1;
                flat_tol   <= r_flat_tol[15:0];
                flat_end_x <= seg_x0;
                flat_end_y <= seg_y0;
                fs_x0[0] <= cur_qx; fs_y0[0] <= cur_qy;
                fs_x1[0] <= seg_x1; fs_y1[0] <= seg_y1;
                fs_x2[0] <= seg_x2; fs_y2[0] <= seg_y2;
                fs_x3[0] <= seg_x0; fs_y3[0] <= seg_y0;
                fs_dep[0] <= 3'd0;
                flat_n <= 4'd1;
                m_state <= ST_FLAT;
              end

              default: begin
                err_code <= ERR_SEG_FMT;
                m_state <= ST_ERR;
              end
            endcase
          end
        end

        ST_FLAT: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else if (flat_n == 4'd0) begin
            cur_qx <= flat_end_x;
            cur_qy <= flat_end_y;
            seg_idx <= seg_next;
            if (segs_done) begin
              scan_y <= 0;
              aa_i <= 4'd0;
              if (aa_n > 4'd1) begin
                cur_x <= 0;
                m_state <= ST_AA_CLR;
              end else begin
                edge_i <= 0;
                xing_n <= 0;
                m_state <= ST_SCAN_COL;
              end
            end else begin
              ar_addr <= outline_base + ({16'b0, seg_next} << 4);
              ar_issued <= 1'b0;
              m_state <= ST_AR;
            end
          end else begin
            /* Adaptive flatten: L-inf mid-chord vs FLAT_TOL (add/abs only). */
            begin : do_flat
              reg signed [31:0] mx, my, adx, ady, adx2, ady2;
              reg flat_ok;
              integer ti;

              ti = flat_n - 1;
              flat_ok = 1'b0;
              if (!flat_cubic) begin
                mx = ($signed({{16{fs_x0[ti][15]}}, fs_x0[ti]}) +
                      $signed({{16{fs_x2[ti][15]}}, fs_x2[ti]})) >>> 1;
                my = ($signed({{16{fs_y0[ti][15]}}, fs_y0[ti]}) +
                      $signed({{16{fs_y2[ti][15]}}, fs_y2[ti]})) >>> 1;
                adx = $signed({{16{fs_x1[ti][15]}}, fs_x1[ti]}) - mx;
                if (adx < 0) adx = -adx;
                ady = $signed({{16{fs_y1[ti][15]}}, fs_y1[ti]}) - my;
                if (ady < 0) ady = -ady;
                flat_ok = (adx <= $signed({{16{flat_tol[15]}}, flat_tol})) &&
                          (ady <= $signed({{16{flat_tol[15]}}, flat_tol}));
              end else begin
                mx = ($signed({{16{fs_x0[ti][15]}}, fs_x0[ti]}) +
                      $signed({{16{fs_x3[ti][15]}}, fs_x3[ti]})) >>> 1;
                my = ($signed({{16{fs_y0[ti][15]}}, fs_y0[ti]}) +
                      $signed({{16{fs_y3[ti][15]}}, fs_y3[ti]})) >>> 1;
                adx = $signed({{16{fs_x1[ti][15]}}, fs_x1[ti]}) - mx;
                if (adx < 0) adx = -adx;
                ady = $signed({{16{fs_y1[ti][15]}}, fs_y1[ti]}) - my;
                if (ady < 0) ady = -ady;
                adx2 = $signed({{16{fs_x2[ti][15]}}, fs_x2[ti]}) - mx;
                if (adx2 < 0) adx2 = -adx2;
                ady2 = $signed({{16{fs_y2[ti][15]}}, fs_y2[ti]}) - my;
                if (ady2 < 0) ady2 = -ady2;
                flat_ok = (adx <= $signed({{16{flat_tol[15]}}, flat_tol})) &&
                          (ady <= $signed({{16{flat_tol[15]}}, flat_tol})) &&
                          (adx2 <= $signed({{16{flat_tol[15]}}, flat_tol})) &&
                          (ady2 <= $signed({{16{flat_tol[15]}}, flat_tol}));
              end

              if (flat_ok || (fs_dep[ti] >= MAX_FLAT_DEPTH[2:0])) begin
                if (!flat_cubic) begin
                  if (fs_y0[ti] != fs_y2[ti]) begin
                    if (edge_n >= MAX_EDGES[6:0]) begin
                      err_code <= ERR_EDGE_OVF;
                      m_state <= ST_ERR;
                    end else begin
                      if (fs_y0[ti] < fs_y2[ti]) begin
                        e_x0[edge_n] <= fs_x0[ti];
                        e_y0[edge_n] <= fs_y0[ti];
                        e_x1[edge_n] <= fs_x2[ti];
                        e_y1[edge_n] <= fs_y2[ti];
                      end else begin
                        e_x0[edge_n] <= fs_x2[ti];
                        e_y0[edge_n] <= fs_y2[ti];
                        e_x1[edge_n] <= fs_x0[ti];
                        e_y1[edge_n] <= fs_y0[ti];
                      end
                      edge_n <= edge_n + 7'd1;
                      flat_n <= flat_n - 4'd1;
                    end
                  end else begin
                    flat_n <= flat_n - 4'd1;
                  end
                end else begin
                  if (fs_y0[ti] != fs_y3[ti]) begin
                    if (edge_n >= MAX_EDGES[6:0]) begin
                      err_code <= ERR_EDGE_OVF;
                      m_state <= ST_ERR;
                    end else begin
                      if (fs_y0[ti] < fs_y3[ti]) begin
                        e_x0[edge_n] <= fs_x0[ti];
                        e_y0[edge_n] <= fs_y0[ti];
                        e_x1[edge_n] <= fs_x3[ti];
                        e_y1[edge_n] <= fs_y3[ti];
                      end else begin
                        e_x0[edge_n] <= fs_x3[ti];
                        e_y0[edge_n] <= fs_y3[ti];
                        e_x1[edge_n] <= fs_x0[ti];
                        e_y1[edge_n] <= fs_y0[ti];
                      end
                      edge_n <= edge_n + 7'd1;
                      flat_n <= flat_n - 4'd1;
                    end
                  end else begin
                    flat_n <= flat_n - 4'd1;
                  end
                end
              end else if (flat_n >= MAX_FLAT_STACK[3:0]) begin
                err_code <= ERR_EDGE_OVF;
                m_state <= ST_ERR;
              end else if (!flat_cubic) begin
                fs_x0[flat_n] <= fs_x0[ti];
                fs_y0[flat_n] <= fs_y0[ti];
                fs_x1[flat_n] <= (fs_x0[ti] + fs_x1[ti]) >>> 1;
                fs_y1[flat_n] <= (fs_y0[ti] + fs_y1[ti]) >>> 1;
                fs_x2[flat_n] <= (((fs_x0[ti] + fs_x1[ti]) >>> 1) +
                                  ((fs_x1[ti] + fs_x2[ti]) >>> 1)) >>> 1;
                fs_y2[flat_n] <= (((fs_y0[ti] + fs_y1[ti]) >>> 1) +
                                  ((fs_y1[ti] + fs_y2[ti]) >>> 1)) >>> 1;
                fs_dep[flat_n] <= fs_dep[ti] + 3'd1;

                fs_x0[ti] <= (((fs_x0[ti] + fs_x1[ti]) >>> 1) +
                              ((fs_x1[ti] + fs_x2[ti]) >>> 1)) >>> 1;
                fs_y0[ti] <= (((fs_y0[ti] + fs_y1[ti]) >>> 1) +
                              ((fs_y1[ti] + fs_y2[ti]) >>> 1)) >>> 1;
                fs_x1[ti] <= (fs_x1[ti] + fs_x2[ti]) >>> 1;
                fs_y1[ti] <= (fs_y1[ti] + fs_y2[ti]) >>> 1;
                fs_dep[ti] <= fs_dep[ti] + 3'd1;
                flat_n <= flat_n + 4'd1;
              end else begin
                fs_x0[flat_n] <= fs_x0[ti];
                fs_y0[flat_n] <= fs_y0[ti];
                fs_x1[flat_n] <= (fs_x0[ti] + fs_x1[ti]) >>> 1;
                fs_y1[flat_n] <= (fs_y0[ti] + fs_y1[ti]) >>> 1;
                fs_x2[flat_n] <= (((fs_x0[ti] + fs_x1[ti]) >>> 1) +
                                  ((fs_x1[ti] + fs_x2[ti]) >>> 1)) >>> 1;
                fs_y2[flat_n] <= (((fs_y0[ti] + fs_y1[ti]) >>> 1) +
                                  ((fs_y1[ti] + fs_y2[ti]) >>> 1)) >>> 1;
                fs_x3[flat_n] <= (((((fs_x0[ti] + fs_x1[ti]) >>> 1) +
                                    ((fs_x1[ti] + fs_x2[ti]) >>> 1)) >>> 1) +
                                  ((((fs_x1[ti] + fs_x2[ti]) >>> 1) +
                                    ((fs_x2[ti] + fs_x3[ti]) >>> 1)) >>> 1)) >>> 1;
                fs_y3[flat_n] <= (((((fs_y0[ti] + fs_y1[ti]) >>> 1) +
                                    ((fs_y1[ti] + fs_y2[ti]) >>> 1)) >>> 1) +
                                  ((((fs_y1[ti] + fs_y2[ti]) >>> 1) +
                                    ((fs_y2[ti] + fs_y3[ti]) >>> 1)) >>> 1)) >>> 1;
                fs_dep[flat_n] <= fs_dep[ti] + 3'd1;

                fs_x0[ti] <= (((((fs_x0[ti] + fs_x1[ti]) >>> 1) +
                                ((fs_x1[ti] + fs_x2[ti]) >>> 1)) >>> 1) +
                              ((((fs_x1[ti] + fs_x2[ti]) >>> 1) +
                                ((fs_x2[ti] + fs_x3[ti]) >>> 1)) >>> 1)) >>> 1;
                fs_y0[ti] <= (((((fs_y0[ti] + fs_y1[ti]) >>> 1) +
                                ((fs_y1[ti] + fs_y2[ti]) >>> 1)) >>> 1) +
                              ((((fs_y1[ti] + fs_y2[ti]) >>> 1) +
                                ((fs_y2[ti] + fs_y3[ti]) >>> 1)) >>> 1)) >>> 1;
                fs_x1[ti] <= (((fs_x1[ti] + fs_x2[ti]) >>> 1) +
                              ((fs_x2[ti] + fs_x3[ti]) >>> 1)) >>> 1;
                fs_y1[ti] <= (((fs_y1[ti] + fs_y2[ti]) >>> 1) +
                              ((fs_y2[ti] + fs_y3[ti]) >>> 1)) >>> 1;
                fs_x2[ti] <= (fs_x2[ti] + fs_x3[ti]) >>> 1;
                fs_y2[ti] <= (fs_y2[ti] + fs_y3[ti]) >>> 1;
                fs_dep[ti] <= fs_dep[ti] + 3'd1;
                flat_n <= flat_n + 4'd1;
              end
            end
          end
        end

        ST_AA_CLR: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else if (cur_x < fill_w) begin
            cover[cur_x] <= 4'd0;
            cur_x <= cur_x + 8'd1;
          end else begin
            aa_i <= 4'd0;
            edge_i <= 0;
            xing_n <= 0;
            cur_x <= 0;
            m_state <= ST_SCAN_COL;
          end
        end

        ST_AA_ACC: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else if (cur_x < span_x1) begin
            if (cover[cur_x] < aa_n)
              cover[cur_x] <= cover[cur_x] + 4'd1;
            cur_x <= cur_x + 8'd1;
          end else begin
            m_state <= ST_SCAN_PAIR;
          end
        end

        ST_SCAN_COL: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else if (edge_i >= edge_n) begin
            if (xing_n < 5'd2) begin
              if (aa_n > 4'd1) begin
                if ((aa_i + 4'd1) < aa_n) begin
                  aa_i <= aa_i + 4'd1;
                  edge_i <= 0;
                  xing_n <= 0;
                end else begin
                  cur_x <= 0;
                  cur_y <= scan_y;
                  aa_wr_mode <= 1'b1;
                  beat_loaded <= 1'b0;
                  m_state <= ST_WR_ISSUE;
                end
              end else if ((scan_y + 8'd1) >= fill_h)
                m_state <= ST_DONE;
              else begin
                scan_y <= scan_y + 8'd1;
                edge_i <= 0;
                xing_n <= 0;
              end
            end else begin
              sort_i <= 0;
              sort_pass_swap <= 1'b0;
              m_state <= ST_SCAN_SORT;
            end
          end else if (edge_hits && (xing_n < MAX_XINGS[4:0])) begin
            /* Vertical: register x0 only (no comb / on this path). */
            if (col_x0 == col_x1) begin
              xings[xing_n] <= col_x0;
              xing_n <= xing_n + 5'd1;
              edge_i <= edge_i + 7'd1;
            end else begin
              div_x0  <= col_x0;
              div_num <= dx32 * dy_scan;
              div_den <= dy32;
              div_busy <= 1'b0;
              m_state <= ST_SCAN_DIV;
            end
          end else begin
            edge_i <= edge_i + 7'd1;
          end
        end

        /* Restoring unsigned?, 32 bits, signed toward-zero quot. */
        ST_SCAN_DIV: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            div_busy <= 1'b0;
            m_state <= ST_ERR;
          end else if (!div_busy) begin
            if (div_den == 0) begin
              xings[xing_n] <= div_x0;
              xing_n <= xing_n + 5'd1;
              edge_i <= edge_i + 7'd1;
              m_state <= ST_SCAN_COL;
            end else begin
              div_neg <= div_num[31] ^ div_den[31];
              div_uN  <= div_num[31] ? (~div_num + 32'd1) : div_num;
              div_uD  <= div_den[31] ? (~div_den + 32'd1) : div_den;
              div_q   <= 32'd0;
              div_r   <= 32'd0;
              div_bit <= 6'd32;
              div_busy <= 1'b1;
            end
          end else if (div_bit != 6'd0) begin
            if ({div_r[30:0], div_uN[31]} >= div_uD) begin
              div_r <= {div_r[30:0], div_uN[31]} - div_uD;
              div_q <= {div_q[30:0], 1'b1};
            end else begin
              div_r <= {div_r[30:0], div_uN[31]};
              div_q <= {div_q[30:0], 1'b0};
            end
            div_uN  <= {div_uN[30:0], 1'b0};
            div_bit <= div_bit - 6'd1;
          end else begin
            xings[xing_n] <= div_x0 + (div_neg ? -$signed(div_q) : $signed(div_q));
            xing_n <= xing_n + 5'd1;
            edge_i <= edge_i + 7'd1;
            div_busy <= 1'b0;
            m_state <= ST_SCAN_COL;
          end
        end

        ST_SCAN_SORT: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else if ((sort_i + 5'd1) >= xing_n) begin
            if (!sort_pass_swap || (xing_n < 5'd2)) begin
              pair_i <= 0;
              m_state <= ST_SCAN_PAIR;
            end else begin
              sort_i <= 0;
              sort_pass_swap <= 1'b0;
            end
          end else begin
            if ($signed(xings[sort_i]) > $signed(xings[sort_i + 5'd1])) begin
              xings[sort_i]        <= xings[sort_i + 5'd1];
              xings[sort_i + 5'd1] <= xings[sort_i];
              sort_pass_swap <= 1'b1;
            end
            sort_i <= sort_i + 5'd1;
          end
        end

        ST_SCAN_PAIR: begin
          r_perf <= r_perf + 1;
          if (abort_req) begin
            err_code <= 8'd0;
            m_state <= ST_ERR;
          end else if ((pair_i + 5'd1) >= xing_n) begin
            if (aa_n > 4'd1) begin
              if ((aa_i + 4'd1) < aa_n) begin
                aa_i <= aa_i + 4'd1;
                edge_i <= 0;
                xing_n <= 0;
                m_state <= ST_SCAN_COL;
              end else begin
                cur_x <= 0;
                cur_y <= scan_y;
                aa_wr_mode <= 1'b1;
                beat_loaded <= 1'b0;
                m_state <= ST_WR_ISSUE;
              end
            end else if ((scan_y + 8'd1) >= fill_h)
              m_state <= ST_DONE;
            else begin
              scan_y <= scan_y + 8'd1;
              edge_i <= 0;
              xing_n <= 0;
              m_state <= ST_SCAN_COL;
            end
          end else begin
            pair_i <= pair_i + 5'd2;
            if (pair_lo_u < pair_hi_u) begin
              span_x0 <= pair_lo_u;
              span_x1 <= pair_hi_u;
              cur_x <= pair_lo_u;
              if (aa_n > 4'd1) begin
                m_state <= ST_AA_ACC;
              end else begin
                cur_y <= scan_y;
                beat_loaded <= 1'b0;
                m_state <= ST_WR_ISSUE;
              end
            end
          end
        end

        ST_WR_ISSUE: begin
          r_perf <= r_perf + 1;
          if (aa_wr_mode && !beat_loaded) begin
            if (cur_x >= fill_w) begin
              aa_wr_mode <= 1'b0;
              if ((scan_y + 8'd1) >= fill_h)
                m_state <= ST_DONE;
              else begin
                scan_y <= scan_y + 8'd1;
                cur_x <= 0;
                m_state <= ST_AA_CLR;
              end
            end else if (cover[cur_x] == 4'd0) begin
              cur_x <= cur_x + 8'd1;
            end else begin
              beat_addr <= pix_addr;
              beat_data <= {4{cov_alpha}};
              beat_n    <= 3'd1;
              beat_size <= 3'd0;
              beat_strb <= 4'b0001 << pix_addr[1:0];
              beat_loaded <= 1'b1;
              aw_done <= 1'b0;
              w_done <= 1'b0;
            end
          end else if (!beat_loaded) begin
            beat_addr <= pix_addr;
            beat_data <= {4{fill_pix}};
            if (do_word) begin
              beat_n    <= 3'd4;
              beat_size <= 3'd2;
              beat_strb <= 4'b1111;
            end else begin
              beat_n    <= 3'd1;
              beat_size <= 3'd0;
              beat_strb <= 4'b0001 << pix_addr[1:0];
            end
            beat_loaded <= 1'b1;
            aw_done <= 1'b0;
            w_done <= 1'b0;
          end else begin
            if (m_axi_awvalid && m_axi_awready)
              aw_done <= 1'b1;
            if (m_axi_wvalid && m_axi_wready)
              w_done <= 1'b1;
            if ((aw_done || (m_axi_awvalid && m_axi_awready)) &&
                (w_done  || (m_axi_wvalid  && m_axi_wready))) begin
              beat_loaded <= 1'b0;
              aw_done <= 1'b0;
              w_done <= 1'b0;
              m_state <= ST_WR_WAIT_B;
            end
          end
        end

        ST_WR_WAIT_B: begin
          r_perf <= r_perf + 1;
          if (m_axi_bvalid && m_axi_bready) begin
            if (m_axi_bresp[1]) begin
              err_code <= ERR_AXI_W;
              m_state <= ST_ERR;
            end else if (abort_req) begin
              err_code <= 8'd0;
              m_state <= ST_ERR;
            end else if (aa_wr_mode) begin
              if ((cur_x + 8'd1) >= fill_w) begin
                aa_wr_mode <= 1'b0;
                if ((scan_y + 8'd1) >= fill_h)
                  m_state <= ST_DONE;
                else begin
                  scan_y <= scan_y + 8'd1;
                  cur_x <= 0;
                  m_state <= ST_AA_CLR;
                end
              end else begin
                cur_x <= cur_x + 8'd1;
                m_state <= ST_WR_ISSUE;
              end
            end else if ((cur_x + {5'b0, beat_n}) >= span_x1) begin
              m_state <= ST_SCAN_PAIR;
            end else begin
              cur_x   <= cur_x + {5'b0, beat_n};
              m_state <= ST_WR_ISSUE;
            end
          end
        end

        ST_DONE: begin
          busy <= 1'b0;
          r_status <= 32'h2;
          irq_pending <= 1'b1;
          abort_req <= 1'b0;
          m_state <= ST_IDLE;
        end

        ST_ERR: begin
          busy <= 1'b0;
          abort_req <= 1'b0;
          r_status <= {16'h0, err_code, 8'h4};
          irq_pending <= 1'b1;
          m_state <= ST_IDLE;
        end

        default: m_state <= ST_IDLE;
      endcase
    end
  end

endmodule
