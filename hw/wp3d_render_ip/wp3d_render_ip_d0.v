`timescale 1ns / 1ps
// AuraCore WP3D Render IP D4a: token burst weights + ATW pixel shift
// Q8.8 x/y -> screen px; depth-colored ARGB8888 pixel writes via AXI master.
module wp3d_render_ip_d0 #(
  parameter integer C_S_AXI_DATA_WIDTH = 32,
  parameter integer C_S_AXI_ADDR_WIDTH = 16,
  parameter integer C_M_AXI_ADDR_WIDTH = 32,
  parameter integer C_M_AXI_DATA_WIDTH = 32,
  parameter integer MAX_V = 128,
  parameter integer MAX_E = 128,
  parameter integer MAX_P = 64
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

  localparam ID_VAL  = 32'h5750_3344; // 'WP3D'
  localparam VER_VAL = 32'h0001_000A; // D4c: 128/128/64 capacity, 8-bit idx
  localparam integer IDXW = 8;
  localparam integer CNTW = 9;

  localparam CTRL_EN_WIRE     = 32'h010;
  localparam CTRL_EN_PARTICLE = 32'h020;

  localparam [4:0] ST_IDLE       = 5'd0;
  localparam [4:0] ST_RD_VTX_AR  = 5'd1;
  localparam [4:0] ST_RD_VTX_R   = 5'd2;
  localparam [4:0] ST_RD_EDGE_AR = 5'd3;
  localparam [4:0] ST_RD_EDGE_R  = 5'd4;
  localparam [4:0] ST_RD_PRT_AR  = 5'd5;
  localparam [4:0] ST_RD_PRT_R   = 5'd6;
  localparam [4:0] ST_RENDER     = 5'd7;
  localparam [4:0] ST_WIRE_INIT  = 5'd8;
  localparam [4:0] ST_WIRE_STEP  = 5'd9;
  localparam [4:0] ST_PRT_PLOT   = 5'd10;
  localparam [4:0] ST_WR_ISSUE    = 5'd11;
  localparam [4:0] ST_WR_WAIT_B  = 5'd12;
  localparam [4:0] ST_DONE       = 5'd13;
  localparam [4:0] ST_ERR        = 5'd14;
  localparam [4:0] ST_GLOW_PLOT  = 5'd15;

  localparam [1:0] RET_WIRE = 2'd0;
  localparam [1:0] RET_PRT  = 2'd1;
  localparam [1:0] RET_GLOW = 2'd2;

  localparam [7:0] ERR_ABORT = 8'd1;
  localparam [7:0] ERR_AXI_R = 8'd2;
  localparam [7:0] ERR_AXI_W = 8'd3;

  reg axi_awready, axi_wready, axi_bvalid, axi_arready, axi_rvalid;
  reg [1:0] axi_bresp, axi_rresp;
  reg [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;
  reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr, axi_araddr;
  reg aw_en;

  reg [31:0] r_ctrl;
  reg [31:0] r_frame_hz;
  reg [31:0] r_dst_lo, r_dst_hi, r_dst_stride, r_dst_cf, r_dst_w, r_dst_h;
  reg [31:0] r_origin_x, r_origin_y;
  reg [31:0] r_disp_mode, r_depth_fog, r_glow, r_token, r_compose, r_flags;
  reg [31:0] r_m00, r_m01, r_m02, r_m03;
  reg [31:0] r_m10, r_m11, r_m12, r_m13;
  reg [31:0] r_m20, r_m21, r_m22, r_m23;
  reg [31:0] r_vtx_lo, r_vtx_hi, r_vtx_count;
  reg [31:0] r_edge_lo, r_edge_hi, r_edge_count, r_wire_quota, r_edge_dirty;
  reg [31:0] r_prt_lo, r_prt_hi, r_prt_cap, r_prt_quota;
  reg [31:0] r_slab0, r_slab1, r_emit_cap, r_step_dt;
  reg [31:0] r_atw_yaw, r_atw_pitch, r_atw_max, r_atw_ctrl;

  reg [31:0] r_stat_wf_done, r_stat_wf_drop, r_stat_pt_done, r_stat_pt_drop;
  reg [31:0] r_stat_tok_w, r_stat_tok_p, r_stat_pix_writes, r_stat_flags;

  reg        busy, done_lat, err_lat, irq_pending;
  reg        overrun_w, overrun_p;
  reg [7:0]  err_code;
  reg [31:0] perf;
  reg        abort_req;

  reg [4:0]  m_state;
  reg [1:0]  ret_kind;
  reg        ar_issued, aw_done, w_done, beat_loaded;
  reg [31:0] ar_addr;
  reg [1:0]  rbeat_i;
  reg [31:0] beat_addr, beat_data;
  reg [IDXW-1:0]  load_idx;
  reg [CNTW-1:0]  vtx_loaded, wire_total, prt_total;
  reg [IDXW-1:0]  wire_idx, prt_idx;
  reg        tok_phase; /* 0=wire burst, 1=particle burst */
  reg [15:0] tok_burst_left;
  reg [15:0] tok_w_cfg, tok_p_cfg;
  reg        run_wire, run_prt;
  reg        atw_active;

  reg signed [15:0] vtx_x [0:MAX_V-1];
  reg signed [15:0] vtx_y [0:MAX_V-1];
  reg signed [15:0] vtx_z [0:MAX_V-1];
  reg [15:0]        edge_i [0:MAX_E-1];
  reg [15:0]        edge_j [0:MAX_E-1];
  reg signed [15:0] prt_x [0:MAX_P-1];
  reg signed [15:0] prt_y [0:MAX_P-1];
  reg signed [15:0] prt_z [0:MAX_P-1];
  reg [7:0]         prt_life [0:MAX_P-1];
  reg [3:0]         prt_size [0:MAX_P-1];
  reg [7:0]         prt_seed [0:MAX_P-1];

  reg signed [15:0] pix_x, pix_y;
  reg signed [15:0] pix_z;
  reg [31:0]        pix_argb;

  /* Particle sprite iterators (size×size block, top-left at particle) */
  reg signed [15:0] spr_base_x, spr_base_y;
  reg [3:0]         spr_size, spr_dx, spr_dy;

  /* Glow-AA: 4-neighbor halo after center write when GLOW_RADIUS != 0 */
  reg [2:0]         glow_i;
  reg [1:0]         glow_ret; /* RET_WIRE / RET_PRT after halo */
  reg signed [15:0] glow_cx, glow_cy;
  reg [31:0]        glow_dim;

  reg signed [15:0] ln_x, ln_y;
  reg signed [15:0] ln_z, ln_z_step;
  reg signed [15:0] ln_dx_abs, ln_dy_abs;
  reg signed [15:0] ln_sx, ln_sy;
  reg signed [31:0] ln_err;
  reg [15:0]        ln_steps;
  reg [15:0]        ln_step_i;
  reg               ln_dom_x;

  wire slv_reg_wren = axi_wready && s_axi_wvalid && axi_awready && s_axi_awvalid;
  wire start_attempt = slv_reg_wren &&
                       (axi_awaddr[8:2] == 7'h02) &&
                       s_axi_wdata[0];
  wire start_pulse = start_attempt && !busy && (m_state == ST_IDLE);
  wire start_overrun = start_attempt && (busy || (m_state != ST_IDLE));
  wire abort_pulse = slv_reg_wren &&
                     (axi_awaddr[8:2] == 7'h02) &&
                     s_axi_wdata[1] && busy;
  wire irq_clr_pulse = slv_reg_wren &&
                       (axi_awaddr[8:2] == 7'h02) &&
                       s_axi_wdata[3];

  wire [31:0] eff_stride = (r_dst_stride == 0) ? r_dst_w : r_dst_stride;
  wire [15:0] dst_w_u = (r_dst_w > 32'd65535) ? 16'hFFFF : r_dst_w[15:0];
  wire [15:0] dst_h_u = (r_dst_h > 32'd65535) ? 16'hFFFF : r_dst_h[15:0];
  wire        mono_mode = (r_disp_mode[1:0] == 2'd0);

  /* ATW: signed pixel shift from YAW/PITCH, clamped by ATW_MAX_PX */
  wire        atw_req = r_ctrl[6] | r_atw_ctrl[0];
  wire signed [15:0] atw_yaw_s = r_atw_yaw[15:0];
  wire signed [15:0] atw_pit_s = r_atw_pitch[15:0];
  wire [15:0] atw_max_u = (r_atw_max[15:0] == 16'd0) ? 16'd32 : r_atw_max[15:0];
  wire signed [15:0] atw_max_s = $signed(atw_max_u);
  wire signed [15:0] atw_dx_raw = atw_req ? atw_yaw_s : 16'sd0;
  wire signed [15:0] atw_dy_raw = atw_req ? atw_pit_s : 16'sd0;
  wire signed [15:0] atw_dx =
      (atw_dx_raw > atw_max_s) ? atw_max_s :
      (atw_dx_raw < -atw_max_s) ? -atw_max_s : atw_dx_raw;
  wire signed [15:0] atw_dy =
      (atw_dy_raw > atw_max_s) ? atw_max_s :
      (atw_dy_raw < -atw_max_s) ? -atw_max_s : atw_dy_raw;
  wire signed [15:0] eff_ox = r_origin_x[15:0] + atw_dx;
  wire signed [15:0] eff_oy = r_origin_y[15:0] + atw_dy;

  wire signed [15:0] scr_x = pix_x >>> 8;
  wire signed [15:0] scr_y = pix_y >>> 8;
  wire signed [31:0] scr_x_o = $signed({{16{scr_x[15]}}, scr_x}) +
                               $signed({{16{eff_ox[15]}}, eff_ox});
  wire signed [31:0] scr_y_o = $signed({{16{scr_y[15]}}, scr_y}) +
                               $signed({{16{eff_oy[15]}}, eff_oy});
  wire [15:0] px_u = scr_x_o[15:0];
  wire [15:0] py_u = scr_y_o[15:0];
  wire        in_bounds = (scr_x_o >= 0) && (scr_y_o >= 0) &&
                          (px_u < dst_w_u) && (py_u < dst_h_u);
  wire [31:0] pix_addr = r_dst_lo + (py_u * eff_stride) + (px_u << 2);

  wire [15:0] token_w_w = (r_token[15:0] == 16'd0) ? 16'd1 : r_token[15:0];
  wire [15:0] token_w_p = (r_token[31:16] == 16'd0) ? 16'd1 : r_token[31:16];

  wire [CNTW-1:0] cap_vtx = (r_vtx_count > MAX_V) ? MAX_V[CNTW-1:0] : r_vtx_count[CNTW-1:0];
  wire [CNTW-1:0] cap_edge_raw = (r_edge_count > MAX_E) ? MAX_E[CNTW-1:0] : r_edge_count[CNTW-1:0];
  wire [CNTW-1:0] cap_edge = (r_wire_quota[CNTW-1:0] < cap_edge_raw) ?
                        r_wire_quota[CNTW-1:0] : cap_edge_raw;
  wire [31:0] prt_lim = (r_prt_cap < r_prt_quota) ? r_prt_cap : r_prt_quota;
  wire [CNTW-1:0] cap_prt = (prt_lim > MAX_P) ? MAX_P[CNTW-1:0] : prt_lim[CNTW-1:0];
  /* Combinational START decisions — must NOT use run_wire/run_prt regs
   * (those update one cycle later via NBA and would skip DDR loads). */
  wire start_run_wire = s_axi_wdata[4] && (cap_edge != 5'd0) && (cap_vtx != 5'd0);
  wire start_run_prt  = s_axi_wdata[5] && (cap_prt != 5'd0);

  function automatic [31:0] color_from_z;
    input signed [15:0] z;
    input               mono;
    reg [7:0] z8;
    reg [7:0] r8, g8, b8;
    reg [7:0] t;
    begin
      z8 = z[15:8];
      if (mono) begin
        g8 = 8'd255 - z8;
        color_from_z = {8'hFF, 8'h00, g8, 8'h00};
      end else begin
        if (z8 < 8'd85) begin
          r8 = 8'd0;
          g8 = {z8[6:0], 1'b0};
          b8 = 8'd255 - {z8[6:0], 1'b0};
        end else if (z8 < 8'd170) begin
          t = z8 - 8'd85;
          r8 = {1'b0, t[6:0], 1'b0};
          g8 = 8'd255;
          b8 = 8'd0;
        end else begin
          t = z8 - 8'd170;
          r8 = 8'd255;
          g8 = 8'd255 - {1'b0, t[6:0], 1'b0};
          b8 = 8'd0;
        end
        color_from_z = {8'hFF, r8, g8, b8};
      end
    end
  endfunction

  function automatic [31:0] dim_argb;
    input [31:0] c;
    begin
      dim_argb = {c[31:24], c[23:16] >> 1, c[15:8] >> 1, c[7:0] >> 1};
    end
  endfunction

  wire glow_en = (r_glow[7:0] != 8'd0);

  function automatic [31:0] status_word;
    input bsy, dn, er, ovw, ovp;
    input [7:0] ec;
    begin
      /* [17]=OVERRUN_P [16]=OVERRUN_W [15:8]=ERR_CODE [2]=ERR [1]=DONE [0]=BUSY */
      status_word = {14'h0, ovp, ovw, ec, 5'd0, er, dn, bsy};
    end
  endfunction

  assign s_axi_awready = axi_awready;
  assign s_axi_wready  = axi_wready;
  assign s_axi_bresp   = axi_bresp;
  assign s_axi_bvalid  = axi_bvalid;
  assign s_axi_arready = axi_arready;
  assign s_axi_rdata   = axi_rdata;
  assign s_axi_rresp   = axi_rresp;
  assign s_axi_rvalid  = axi_rvalid;
  assign irq           = irq_pending & r_ctrl[2];

  assign m_axi_awaddr  = beat_addr;
  assign m_axi_awlen   = 8'd0;
  assign m_axi_awsize  = 3'd2;
  assign m_axi_awburst = 2'b01;
  assign m_axi_awlock  = 1'b0;
  assign m_axi_awcache = 4'b0011;
  assign m_axi_awprot  = 3'b000;
  assign m_axi_awqos   = 4'b0;
  assign m_axi_awvalid = (m_state == ST_WR_ISSUE) && beat_loaded && !aw_done;
  assign m_axi_wdata   = beat_data;
  assign m_axi_wstrb   = 4'hF;
  assign m_axi_wlast   = 1'b1;
  assign m_axi_wvalid  = (m_state == ST_WR_ISSUE) && beat_loaded && !w_done;
  assign m_axi_bready  = (m_state == ST_WR_WAIT_B);

  assign m_axi_araddr  = ar_addr;
  /* VTX/PRT are 8B (2 beats); EDGE is 4B (1 beat) */
  assign m_axi_arlen   = (m_state == ST_RD_EDGE_AR) ? 8'd0 : 8'd1;
  assign m_axi_arsize  = 3'd2;
  assign m_axi_arburst = 2'b01;
  assign m_axi_arlock  = 1'b0;
  assign m_axi_arcache = 4'b0011;
  assign m_axi_arprot  = 3'b000;
  assign m_axi_arqos   = 4'b0;
  assign m_axi_arvalid = ((m_state == ST_RD_VTX_AR) ||
                          (m_state == ST_RD_EDGE_AR) ||
                          (m_state == ST_RD_PRT_AR)) && !ar_issued;
  assign m_axi_rready  = (m_state == ST_RD_VTX_R) ||
                         (m_state == ST_RD_EDGE_R) ||
                         (m_state == ST_RD_PRT_R);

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
      axi_rdata  <= 32'h0;
    end else if (axi_arready && s_axi_arvalid && ~axi_rvalid) begin
      axi_rvalid <= 1'b1;
      axi_rresp  <= 2'b00;
      case (axi_araddr[8:2])
        7'h00: axi_rdata <= ID_VAL;
        7'h01: axi_rdata <= VER_VAL;
        7'h02: axi_rdata <= r_ctrl;
        7'h03: axi_rdata <= status_word(busy, done_lat, err_lat,
                                        overrun_w, overrun_p, err_code);
        7'h04: axi_rdata <= {31'd0, irq_pending};
        7'h05: axi_rdata <= perf;
        7'h06: axi_rdata <= r_frame_hz;
        7'h10: axi_rdata <= r_dst_lo;
        7'h11: axi_rdata <= r_dst_hi;
        7'h12: axi_rdata <= r_dst_stride;
        7'h13: axi_rdata <= r_dst_cf;
        7'h14: axi_rdata <= r_dst_w;
        7'h15: axi_rdata <= r_dst_h;
        7'h16: axi_rdata <= r_origin_x;
        7'h17: axi_rdata <= r_origin_y;
        7'h20: axi_rdata <= r_disp_mode;
        7'h21: axi_rdata <= r_depth_fog;
        7'h22: axi_rdata <= r_glow;
        7'h23: axi_rdata <= r_token;
        7'h24: axi_rdata <= r_compose;
        7'h25: axi_rdata <= r_flags;
        7'h30: axi_rdata <= r_m00;
        7'h31: axi_rdata <= r_m01;
        7'h32: axi_rdata <= r_m02;
        7'h33: axi_rdata <= r_m03;
        7'h34: axi_rdata <= r_m10;
        7'h35: axi_rdata <= r_m11;
        7'h36: axi_rdata <= r_m12;
        7'h37: axi_rdata <= r_m13;
        7'h38: axi_rdata <= r_m20;
        7'h39: axi_rdata <= r_m21;
        7'h3A: axi_rdata <= r_m22;
        7'h3B: axi_rdata <= r_m23;
        7'h40: axi_rdata <= r_vtx_lo;
        7'h41: axi_rdata <= r_vtx_hi;
        7'h42: axi_rdata <= r_vtx_count;
        7'h43: axi_rdata <= r_edge_lo;
        7'h44: axi_rdata <= r_edge_hi;
        7'h45: axi_rdata <= r_edge_count;
        7'h46: axi_rdata <= r_wire_quota;
        7'h47: axi_rdata <= r_edge_dirty;
        7'h50: axi_rdata <= r_prt_lo;
        7'h51: axi_rdata <= r_prt_hi;
        7'h52: axi_rdata <= r_prt_cap;
        7'h53: axi_rdata <= r_prt_quota;
        7'h54: axi_rdata <= r_slab0;
        7'h55: axi_rdata <= r_slab1;
        7'h56: axi_rdata <= r_emit_cap;
        7'h57: axi_rdata <= r_step_dt;
        7'h60: axi_rdata <= r_stat_wf_done;
        7'h61: axi_rdata <= r_stat_wf_drop;
        7'h62: axi_rdata <= r_stat_pt_done;
        7'h63: axi_rdata <= r_stat_pt_drop;
        7'h64: axi_rdata <= r_stat_tok_w;
        7'h65: axi_rdata <= r_stat_tok_p;
        7'h66: axi_rdata <= r_stat_pix_writes;
        7'h67: axi_rdata <= r_stat_flags;
        7'h70: axi_rdata <= r_atw_yaw;
        7'h71: axi_rdata <= r_atw_pitch;
        7'h72: axi_rdata <= r_atw_max;
        7'h73: axi_rdata <= r_atw_ctrl;
        default: axi_rdata <= 32'h0;
      endcase
    end else if (axi_rvalid && s_axi_rready) begin
      axi_rvalid <= 1'b0;
    end
  end

  always @(posedge aclk) begin
    if (!aresetn) begin
      r_ctrl <= CTRL_EN_WIRE | CTRL_EN_PARTICLE;
      r_frame_hz <= 32'd120;
      r_dst_lo <= 0; r_dst_hi <= 0; r_dst_stride <= 0; r_dst_cf <= 2;
      r_dst_w <= 32'd64; r_dst_h <= 32'd64;
      r_origin_x <= 0; r_origin_y <= 0;
      r_disp_mode <= 1; r_depth_fog <= 0; r_glow <= 1;
      r_token <= {16'd1, 16'd1}; r_compose <= 0; r_flags <= 0;
      r_m00 <= 32'h0001_0000; r_m01 <= 0; r_m02 <= 0; r_m03 <= 0;
      r_m10 <= 0; r_m11 <= 32'h0001_0000; r_m12 <= 0; r_m13 <= 0;
      r_m20 <= 0; r_m21 <= 0; r_m22 <= 32'h0001_0000; r_m23 <= 0;
      r_vtx_lo <= 0; r_vtx_hi <= 0; r_vtx_count <= 0;
      r_edge_lo <= 0; r_edge_hi <= 0; r_edge_count <= 0; r_wire_quota <= 32'd128;
      r_edge_dirty <= 0;
      r_prt_lo <= 0; r_prt_hi <= 0; r_prt_cap <= 0; r_prt_quota <= 32'd64;
      r_slab0 <= 0; r_slab1 <= 0; r_emit_cap <= 32'd64; r_step_dt <= 1;
      r_atw_yaw <= 0; r_atw_pitch <= 0; r_atw_max <= 32'd32; r_atw_ctrl <= 0;
      r_stat_wf_done <= 0; r_stat_wf_drop <= 0; r_stat_pt_done <= 0; r_stat_pt_drop <= 0;
      r_stat_tok_w <= 0; r_stat_tok_p <= 0; r_stat_pix_writes <= 0; r_stat_flags <= 0;

      busy <= 1'b0; done_lat <= 1'b0; err_lat <= 1'b0; err_code <= 8'd0;
      overrun_w <= 1'b0; overrun_p <= 1'b0;
      irq_pending <= 1'b0; perf <= 32'd0; abort_req <= 1'b0;
      m_state <= ST_IDLE;
      ret_kind <= RET_WIRE;
      ar_issued <= 1'b0; aw_done <= 1'b0; w_done <= 1'b0; beat_loaded <= 1'b0;
      ar_addr <= 32'd0; beat_addr <= 32'd0; beat_data <= 32'd0;
      rbeat_i <= 2'd0;
      load_idx <= {IDXW{1'b0}}; vtx_loaded <= {CNTW{1'b0}};
      wire_total <= {CNTW{1'b0}}; prt_total <= {CNTW{1'b0}};
      wire_idx <= {IDXW{1'b0}}; prt_idx <= {IDXW{1'b0}};
      tok_phase <= 1'b0; tok_burst_left <= 16'd1;
      tok_w_cfg <= 16'd1; tok_p_cfg <= 16'd1;
      atw_active <= 1'b0;
      run_wire <= 1'b0; run_prt <= 1'b0;
      ln_steps <= 16'd0; ln_step_i <= 16'd0;
    end else begin
      if (slv_reg_wren) begin
        case (axi_awaddr[8:2])
          7'h02: r_ctrl <= s_axi_wdata;
          7'h06: r_frame_hz <= s_axi_wdata;
          7'h10: r_dst_lo <= s_axi_wdata;
          7'h11: r_dst_hi <= s_axi_wdata;
          7'h12: r_dst_stride <= s_axi_wdata;
          7'h13: r_dst_cf <= s_axi_wdata;
          7'h14: r_dst_w <= s_axi_wdata;
          7'h15: r_dst_h <= s_axi_wdata;
          7'h16: r_origin_x <= s_axi_wdata;
          7'h17: r_origin_y <= s_axi_wdata;
          7'h20: r_disp_mode <= s_axi_wdata;
          7'h21: r_depth_fog <= s_axi_wdata;
          7'h22: r_glow <= s_axi_wdata;
          7'h23: r_token <= s_axi_wdata;
          7'h24: r_compose <= s_axi_wdata;
          7'h25: r_flags <= s_axi_wdata;
          7'h30: r_m00 <= s_axi_wdata;
          7'h31: r_m01 <= s_axi_wdata;
          7'h32: r_m02 <= s_axi_wdata;
          7'h33: r_m03 <= s_axi_wdata;
          7'h34: r_m10 <= s_axi_wdata;
          7'h35: r_m11 <= s_axi_wdata;
          7'h36: r_m12 <= s_axi_wdata;
          7'h37: r_m13 <= s_axi_wdata;
          7'h38: r_m20 <= s_axi_wdata;
          7'h39: r_m21 <= s_axi_wdata;
          7'h3A: r_m22 <= s_axi_wdata;
          7'h3B: r_m23 <= s_axi_wdata;
          7'h40: r_vtx_lo <= s_axi_wdata;
          7'h41: r_vtx_hi <= s_axi_wdata;
          7'h42: r_vtx_count <= s_axi_wdata;
          7'h43: r_edge_lo <= s_axi_wdata;
          7'h44: r_edge_hi <= s_axi_wdata;
          7'h45: r_edge_count <= s_axi_wdata;
          7'h46: r_wire_quota <= s_axi_wdata;
          7'h47: r_edge_dirty <= s_axi_wdata;
          7'h50: r_prt_lo <= s_axi_wdata;
          7'h51: r_prt_hi <= s_axi_wdata;
          7'h52: r_prt_cap <= s_axi_wdata;
          7'h53: r_prt_quota <= s_axi_wdata;
          7'h54: r_slab0 <= s_axi_wdata;
          7'h55: r_slab1 <= s_axi_wdata;
          7'h56: r_emit_cap <= s_axi_wdata;
          7'h57: r_step_dt <= s_axi_wdata;
          7'h70: r_atw_yaw <= s_axi_wdata;
          7'h71: r_atw_pitch <= s_axi_wdata;
          7'h72: r_atw_max <= s_axi_wdata;
          7'h73: r_atw_ctrl <= s_axi_wdata;
          default: ;
        endcase
      end

      if (irq_clr_pulse)
        irq_pending <= 1'b0;
      if (abort_pulse)
        abort_req <= 1'b1;

      /* START while busy → sticky OVERRUN (per enabled channel) */
      if (start_overrun) begin
        if (s_axi_wdata[4])
          overrun_w <= 1'b1;
        if (s_axi_wdata[5])
          overrun_p <= 1'b1;
      end

      if (m_state != ST_IDLE)
        perf <= perf + 32'd1;

      case (m_state)
        ST_IDLE: begin
          ar_issued <= 1'b0;
          aw_done <= 1'b0;
          w_done <= 1'b0;
          beat_loaded <= 1'b0;
          if (start_pulse) begin
            busy <= 1'b1;
            done_lat <= 1'b0;
            err_lat <= 1'b0;
            err_code <= 8'd0;
            overrun_w <= 1'b0;
            overrun_p <= 1'b0;
            abort_req <= 1'b0;
            perf <= 32'd0;
            wire_idx <= {IDXW{1'b0}};
            prt_idx <= {IDXW{1'b0}};
            tok_phase <= 1'b0;
            tok_w_cfg <= token_w_w;
            tok_p_cfg <= token_w_p;
            tok_burst_left <= token_w_w;
            atw_active <= (s_axi_wdata[6] | r_atw_ctrl[0]) &&
                          ((r_atw_yaw[15:0] != 16'd0) || (r_atw_pitch[15:0] != 16'd0));
            vtx_loaded <= cap_vtx;
            wire_total <= cap_edge;
            prt_total <= cap_prt;
            run_wire <= start_run_wire;
            run_prt  <= start_run_prt;
            r_stat_wf_done <= 32'd0;
            r_stat_wf_drop <= 32'd0;
            r_stat_pt_done <= 32'd0;
            r_stat_pt_drop <= 32'd0;
            r_stat_pix_writes <= 32'd0;
            r_stat_tok_w <= 32'd0;
            r_stat_tok_p <= 32'd0;
            r_stat_flags <= {31'h0, (s_axi_wdata[6] | r_atw_ctrl[0])};

            /* D0b: skip CLEAR_FB — software clears framebuffer */
            if (start_run_wire && (cap_vtx != 5'd0)) begin
              load_idx <= {IDXW{1'b0}};
              ar_addr <= r_vtx_lo;
              ar_issued <= 1'b0;
              rbeat_i <= 2'd0;
              m_state <= ST_RD_VTX_AR;
            end else if (start_run_wire && (cap_edge != 5'd0)) begin
              load_idx <= {IDXW{1'b0}};
              ar_addr <= r_edge_lo;
              ar_issued <= 1'b0;
              m_state <= ST_RD_EDGE_AR;
            end else if (start_run_prt) begin
              load_idx <= {IDXW{1'b0}};
              ar_addr <= r_prt_lo;
              ar_issued <= 1'b0;
              rbeat_i <= 2'd0;
              m_state <= ST_RD_PRT_AR;
            end else begin
              m_state <= ST_RENDER;
            end
          end
        end

        ST_RD_VTX_AR: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (m_axi_arvalid && m_axi_arready) begin
            ar_issued <= 1'b1;
            rbeat_i <= 2'd0;
            m_state <= ST_RD_VTX_R;
          end
        end

        ST_RD_VTX_R: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (m_axi_rvalid && m_axi_rready) begin
            if (m_axi_rresp[1]) begin
              err_code <= ERR_AXI_R;
              m_state <= ST_ERR;
            end else begin
              if (rbeat_i == 2'd0) begin
                vtx_x[load_idx] <= m_axi_rdata[15:0];
                vtx_y[load_idx] <= m_axi_rdata[31:16];
              end else begin
                vtx_z[load_idx] <= m_axi_rdata[15:0];
              end
              if (m_axi_rlast || (rbeat_i == 2'd1)) begin
                ar_issued <= 1'b0;
                if (({1'b0, load_idx} + {{CNTW-1{1'b0}}, 1'b1}) >= vtx_loaded) begin
                  if (run_wire && (wire_total != 0)) begin
                    load_idx <= {IDXW{1'b0}};
                    ar_addr <= r_edge_lo;
                    m_state <= ST_RD_EDGE_AR;
                  end else if (run_prt) begin
                    load_idx <= {IDXW{1'b0}};
                    ar_addr <= r_prt_lo;
                    rbeat_i <= 2'd0;
                    m_state <= ST_RD_PRT_AR;
                  end else begin
                    m_state <= ST_RENDER;
                  end
                end else begin
                  load_idx <= load_idx + {{IDXW-1{1'b0}}, 1'b1};
                  ar_addr <= r_vtx_lo + (({24'd0, load_idx} + 32'd1) << 3);
                  rbeat_i <= 2'd0;
                  m_state <= ST_RD_VTX_AR;
                end
              end else begin
                rbeat_i <= rbeat_i + 2'd1;
              end
            end
          end
        end

        ST_RD_EDGE_AR: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (m_axi_arvalid && m_axi_arready) begin
            ar_issued <= 1'b1;
            m_state <= ST_RD_EDGE_R;
          end
        end

        ST_RD_EDGE_R: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (m_axi_rvalid && m_axi_rready) begin
            if (m_axi_rresp[1]) begin
              err_code <= ERR_AXI_R;
              m_state <= ST_ERR;
            end else begin
              edge_i[load_idx] <= m_axi_rdata[15:0];
              edge_j[load_idx] <= m_axi_rdata[31:16];
              ar_issued <= 1'b0;
              if (({1'b0, load_idx} + {{CNTW-1{1'b0}}, 1'b1}) >= wire_total) begin
                if (run_prt) begin
                  load_idx <= {IDXW{1'b0}};
                  ar_addr <= r_prt_lo;
                  rbeat_i <= 2'd0;
                  m_state <= ST_RD_PRT_AR;
                end else begin
                  m_state <= ST_RENDER;
                end
              end else begin
                load_idx <= load_idx + {{IDXW-1{1'b0}}, 1'b1};
                ar_addr <= r_edge_lo + (({24'd0, load_idx} + 32'd1) << 2);
                m_state <= ST_RD_EDGE_AR;
              end
            end
          end
        end

        ST_RD_PRT_AR: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (m_axi_arvalid && m_axi_arready) begin
            ar_issued <= 1'b1;
            rbeat_i <= 2'd0;
            m_state <= ST_RD_PRT_R;
          end
        end

        ST_RD_PRT_R: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (m_axi_rvalid && m_axi_rready) begin
            if (m_axi_rresp[1]) begin
              err_code <= ERR_AXI_R;
              m_state <= ST_ERR;
            end else begin
              if (rbeat_i == 2'd0) begin
                prt_x[load_idx] <= m_axi_rdata[15:0];
                prt_y[load_idx] <= m_axi_rdata[31:16];
              end else begin
                prt_z[load_idx] <= m_axi_rdata[15:0];
                prt_life[load_idx] <= m_axi_rdata[23:16];
                prt_seed[load_idx] <= m_axi_rdata[31:24];
                /* size_seed[3:0]: 0 → 1px, else clamp 1..8 */
                if (m_axi_rdata[27:24] == 4'd0)
                  prt_size[load_idx] <= 4'd1;
                else if (m_axi_rdata[27:24] > 4'd8)
                  prt_size[load_idx] <= 4'd8;
                else
                  prt_size[load_idx] <= m_axi_rdata[27:24];
              end
              if (m_axi_rlast || (rbeat_i == 2'd1)) begin
                ar_issued <= 1'b0;
                if (({1'b0, load_idx} + {{CNTW-1{1'b0}}, 1'b1}) >= prt_total)
                  m_state <= ST_RENDER;
                else begin
                  load_idx <= load_idx + {{IDXW-1{1'b0}}, 1'b1};
                  ar_addr <= r_prt_lo + (({24'd0, load_idx} + 32'd1) << 3);
                  rbeat_i <= 2'd0;
                  m_state <= ST_RD_PRT_AR;
                end
              end else begin
                rbeat_i <= rbeat_i + 2'd1;
              end
            end
          end
        end

        ST_RENDER: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else begin
            /* Switch phase if current side has no remaining work */
            if ((tok_phase == 1'b0) &&
                !(run_wire && (wire_idx < wire_total)) &&
                (run_prt && (prt_idx < prt_total))) begin
              tok_phase <= 1'b1;
              tok_burst_left <= tok_p_cfg;
            end else if ((tok_phase == 1'b1) &&
                         !(run_prt && (prt_idx < prt_total)) &&
                         (run_wire && (wire_idx < wire_total))) begin
              tok_phase <= 1'b0;
              tok_burst_left <= tok_w_cfg;
            end

            if (run_wire && (wire_idx < wire_total) &&
                ((tok_phase == 1'b0) || !(run_prt && (prt_idx < prt_total)))) begin
            begin : pick_edge
              reg [15:0] ei, ej;
              reg        dirty_ok, dup;
              ei = edge_i[wire_idx][15:0];
              ej = edge_j[wire_idx][15:0];
              /* Dirty-edge mask: 0 = all dirty (compat); else bitN must be 1 */
              dirty_ok = (r_edge_dirty == 32'd0) || (wire_idx[7:5] != 3'b000) ||
                         r_edge_dirty[wire_idx[4:0]];
              /* D4b demo: disable O(MAX_E^2) undirected dedup for 256-edge timing. */
              dup = 1'b0;
              if (!dirty_ok || dup) begin
                wire_idx <= wire_idx + {{IDXW-1{1'b0}}, 1'b1};
                r_stat_wf_done <= r_stat_wf_done + 32'd1;
                r_stat_tok_w <= r_stat_tok_w + 32'd1;
                if (tok_phase == 1'b0) begin
                  if (tok_burst_left <= 16'd1) begin
                    tok_phase <= 1'b1;
                    tok_burst_left <= tok_p_cfg;
                  end else
                    tok_burst_left <= tok_burst_left - 16'd1;
                end
              end else if ((ei < vtx_loaded) && (ej < vtx_loaded)) begin
                m_state <= ST_WIRE_INIT;
              end else begin
                wire_idx <= wire_idx + {{IDXW-1{1'b0}}, 1'b1};
                r_stat_wf_done <= r_stat_wf_done + 32'd1;
                r_stat_tok_w <= r_stat_tok_w + 32'd1;
                if (tok_phase == 1'b0) begin
                  if (tok_burst_left <= 16'd1) begin
                    tok_phase <= 1'b1;
                    tok_burst_left <= tok_p_cfg;
                  end else
                    tok_burst_left <= tok_burst_left - 16'd1;
                end
              end
            end
          end else if (run_prt && (prt_idx < prt_total) &&
                       ((tok_phase == 1'b1) || !(run_wire && (wire_idx < wire_total)))) begin
            /* Slab mask: 0 = all alive/dirty; else require bitN */
            if ((((r_slab0 != 32'd0) || (r_slab1 != 32'd0)) &&
                 !((prt_idx < 8'd32 && r_slab0[prt_idx[4:0]]) ||
                   (prt_idx >= 8'd32 && prt_idx < 8'd64 && r_slab1[prt_idx[4:0]])))) begin
              prt_idx <= prt_idx + {{IDXW-1{1'b0}}, 1'b1};
              r_stat_pt_done <= r_stat_pt_done + 32'd1;
              r_stat_tok_p <= r_stat_tok_p + 32'd1;
              if (tok_phase == 1'b1) begin
                if (tok_burst_left <= 16'd1) begin
                  tok_phase <= 1'b0;
                  tok_burst_left <= tok_w_cfg;
                end else
                  tok_burst_left <= tok_burst_left - 16'd1;
              end
            end else if (prt_life[prt_idx] != 8'd0) begin
              if (r_flags[2] && (r_depth_fog[7:0] != 8'd0) &&
                  (prt_z[prt_idx][15:8] >= r_depth_fog[7:0])) begin
                /* Point-Z kill */
                prt_idx <= prt_idx + {{IDXW-1{1'b0}}, 1'b1};
                r_stat_pt_done <= r_stat_pt_done + 32'd1;
                r_stat_tok_p <= r_stat_tok_p + 32'd1;
                if (tok_phase == 1'b1) begin
                  if (tok_burst_left <= 16'd1) begin
                    tok_phase <= 1'b0;
                    tok_burst_left <= tok_w_cfg;
                  end else
                    tok_burst_left <= tok_burst_left - 16'd1;
                end
              end else begin : prt_start
                reg signed [15:0] nx, ny;
                reg [7:0] nl;
                reg signed [4:0] vx, vy;
                nx = prt_x[prt_idx];
                ny = prt_y[prt_idx];
                nl = prt_life[prt_idx];
                if (r_flags[3] && (r_step_dt[7:0] != 8'd0)) begin
                  /* STEP_P: size_seed[7:4] → signed vel -8..7 (px per dt) */
                  vx = $signed({1'b0, prt_seed[prt_idx][7:4]}) - 5'sd8;
                  vy = 5'sd0;
                  nx = nx + ((vx * $signed({1'b0, r_step_dt[7:0]})) <<< 8);
                  ny = ny + ((vy * $signed({1'b0, r_step_dt[7:0]})) <<< 8);
                  if (nl > 8'd0)
                    nl = nl - 8'd1;
                  prt_x[prt_idx] <= nx;
                  prt_y[prt_idx] <= ny;
                  prt_life[prt_idx] <= nl;
                end
                if (nl == 8'd0) begin
                  prt_idx <= prt_idx + {{IDXW-1{1'b0}}, 1'b1};
                  r_stat_pt_done <= r_stat_pt_done + 32'd1;
                  r_stat_tok_p <= r_stat_tok_p + 32'd1;
                  if (tok_phase == 1'b1) begin
                    if (tok_burst_left <= 16'd1) begin
                      tok_phase <= 1'b0;
                      tok_burst_left <= tok_w_cfg;
                    end else
                      tok_burst_left <= tok_burst_left - 16'd1;
                  end
                end else begin
                  spr_base_x <= nx;
                  spr_base_y <= ny;
                  spr_size <= prt_size[prt_idx];
                  spr_dx <= 4'd0;
                  spr_dy <= 4'd0;
                  pix_x <= nx;
                  pix_y <= ny;
                  pix_z <= prt_z[prt_idx];
                  pix_argb <= color_from_z(prt_z[prt_idx], mono_mode);
                  m_state <= ST_PRT_PLOT;
                end
              end
            end else begin
              prt_idx <= prt_idx + {{IDXW-1{1'b0}}, 1'b1};
              r_stat_pt_done <= r_stat_pt_done + 32'd1;
              r_stat_tok_p <= r_stat_tok_p + 32'd1;
              if (tok_phase == 1'b1) begin
                if (tok_burst_left <= 16'd1) begin
                  tok_phase <= 1'b0;
                  tok_burst_left <= tok_w_cfg;
                end else
                  tok_burst_left <= tok_burst_left - 16'd1;
              end
            end
          end else begin
            m_state <= ST_DONE;
          end
          end
        end

        ST_WIRE_INIT: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else begin
            begin : bres_init
              reg [15:0] ei, ej;
              reg signed [15:0] x0, y0, z0, x1, y1, z1;
              reg signed [15:0] sx0, sy0, sx1, sy1;
              reg signed [31:0] ox0, oy0, ox1, oy1;
              reg               in0, in1;
              reg signed [15:0] dx, dy, adx, ady;
              reg signed [15:0] dsz;
              reg [15:0] steps;
              ei = edge_i[wire_idx];
              ej = edge_j[wire_idx];
              x0 = vtx_x[ei]; y0 = vtx_y[ei]; z0 = vtx_z[ei];
              x1 = vtx_x[ej]; y1 = vtx_y[ej]; z1 = vtx_z[ej];
              sx0 = x0 >>> 8;
              sy0 = y0 >>> 8;
              sx1 = x1 >>> 8;
              sy1 = y1 >>> 8;
              /* D1 frustum: drop if both endpoints outside screen AABB */
              ox0 = $signed({{16{sx0[15]}}, sx0}) +
                    $signed({{16{eff_ox[15]}}, eff_ox});
              oy0 = $signed({{16{sy0[15]}}, sy0}) +
                    $signed({{16{eff_oy[15]}}, eff_oy});
              ox1 = $signed({{16{sx1[15]}}, sx1}) +
                    $signed({{16{eff_ox[15]}}, eff_ox});
              oy1 = $signed({{16{sy1[15]}}, sy1}) +
                    $signed({{16{eff_oy[15]}}, eff_oy});
              in0 = (ox0 >= 0) && (oy0 >= 0) &&
                    (ox0 < $signed({16'd0, dst_w_u})) &&
                    (oy0 < $signed({16'd0, dst_h_u}));
              in1 = (ox1 >= 0) && (oy1 >= 0) &&
                    (ox1 < $signed({16'd0, dst_w_u})) &&
                    (oy1 < $signed({16'd0, dst_h_u}));
              if (!in0 && !in1) begin
                wire_idx <= wire_idx + {{IDXW-1{1'b0}}, 1'b1};
                r_stat_wf_done <= r_stat_wf_done + 32'd1;
                r_stat_tok_w <= r_stat_tok_w + 32'd1;
                if (tok_phase == 1'b0) begin
                  if (tok_burst_left <= 16'd1) begin
                    tok_phase <= 1'b1;
                    tok_burst_left <= tok_p_cfg;
                  end else
                    tok_burst_left <= tok_burst_left - 16'd1;
                end
                m_state <= ST_RENDER;
              end else if (r_flags[1] && (r_depth_fog[7:0] != 8'd0) &&
                           (z0[15:8] >= r_depth_fog[7:0]) &&
                           (z1[15:8] >= r_depth_fog[7:0])) begin
                /* Hollow-Z: both endpoints beyond fog far plane */
                wire_idx <= wire_idx + {{IDXW-1{1'b0}}, 1'b1};
                r_stat_wf_done <= r_stat_wf_done + 32'd1;
                r_stat_tok_w <= r_stat_tok_w + 32'd1;
                if (tok_phase == 1'b0) begin
                  if (tok_burst_left <= 16'd1) begin
                    tok_phase <= 1'b1;
                    tok_burst_left <= tok_p_cfg;
                  end else
                    tok_burst_left <= tok_burst_left - 16'd1;
                end
                m_state <= ST_RENDER;
              end else begin
              dx = sx1 - sx0;
              dy = sy1 - sy0;
              adx = dx;
              ady = dy;
              if (adx < 0) adx = -adx;
              if (ady < 0) ady = -ady;
              ln_x <= sx0;
              ln_y <= sy0;
              ln_z <= z0;
              ln_sx <= (dx >= 0) ? 16'sd1 : -16'sd1;
              ln_sy <= (dy >= 0) ? 16'sd1 : -16'sd1;
              ln_dx_abs <= adx;
              ln_dy_abs <= ady;
              ln_dom_x <= (adx >= ady);
              if (adx >= ady) begin
                ln_err <= $signed({16'd0, ady}) - ($signed({16'd0, adx}) >>> 1);
                steps = adx;
              end else begin
                ln_err <= $signed({16'd0, adx}) - ($signed({16'd0, ady}) >>> 1);
                steps = ady;
              end
              ln_steps <= steps;
              ln_step_i <= 16'd0;
              dsz = z1 - z0;
              if (steps == 16'd0)
                ln_z_step <= 16'sd0;
              else if (dsz >= 0)
                ln_z_step <= dsz / $signed({1'b0, steps});
              else
                ln_z_step <= -((-dsz) / $signed({1'b0, steps}));
              pix_x <= sx0 <<< 8;
              pix_y <= sy0 <<< 8;
              pix_z <= z0;
              pix_argb <= color_from_z(z0, mono_mode);
              m_state <= ST_WIRE_STEP;
              end
            end
          end
        end

        ST_WIRE_STEP: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (ln_step_i > ln_steps) begin
            wire_idx <= wire_idx + {{IDXW-1{1'b0}}, 1'b1};
            r_stat_wf_done <= r_stat_wf_done + 32'd1;
            r_stat_tok_w <= r_stat_tok_w + 32'd1;
            if (tok_phase == 1'b0) begin
              if (tok_burst_left <= 16'd1) begin
                tok_phase <= 1'b1;
                tok_burst_left <= tok_p_cfg;
              end else
                tok_burst_left <= tok_burst_left - 16'd1;
            end
            m_state <= ST_RENDER;
          end else if (in_bounds) begin
            glow_i <= 3'd0;
            glow_cx <= pix_x;
            glow_cy <= pix_y;
            glow_dim <= dim_argb(pix_argb);
            glow_ret <= RET_WIRE;
            beat_addr <= pix_addr;
            beat_data <= pix_argb;
            beat_loaded <= 1'b0;
            aw_done <= 1'b0;
            w_done <= 1'b0;
            ret_kind <= RET_WIRE;
            m_state <= ST_WR_ISSUE;
          end else begin
            begin : wire_skip
              reg signed [15:0] nx, ny, nz;
              reg signed [31:0] nerr;
              reg [15:0] nstep;
              nx = ln_x;
              ny = ln_y;
              nz = ln_z;
              nerr = ln_err;
              nstep = ln_step_i;
              if (nstep < ln_steps) begin
                if (ln_dom_x) begin
                  nerr = nerr + $signed({16'd0, ln_dy_abs});
                  if (nerr >= 0) begin
                    ny = ny + ln_sy;
                    nerr = nerr - $signed({16'd0, ln_dx_abs});
                  end
                  nx = nx + ln_sx;
                end else begin
                  nerr = nerr + $signed({16'd0, ln_dx_abs});
                  if (nerr >= 0) begin
                    nx = nx + ln_sx;
                    nerr = nerr - $signed({16'd0, ln_dy_abs});
                  end
                  ny = ny + ln_sy;
                end
                nz = nz + ln_z_step;
                nstep = nstep + 16'd1;
              end else begin
                nstep = nstep + 16'd1;
              end
              ln_x <= nx;
              ln_y <= ny;
              ln_z <= nz;
              ln_err <= nerr;
              ln_step_i <= nstep;
              pix_x <= nx <<< 8;
              pix_y <= ny <<< 8;
              pix_z <= nz;
              pix_argb <= color_from_z(nz, mono_mode);
            end
          end
        end

        ST_PRT_PLOT: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (in_bounds) begin
            glow_i <= 3'd0;
            glow_cx <= pix_x;
            glow_cy <= pix_y;
            glow_dim <= dim_argb(pix_argb);
            glow_ret <= RET_PRT;
            beat_addr <= pix_addr;
            beat_data <= pix_argb;
            beat_loaded <= 1'b0;
            aw_done <= 1'b0;
            w_done <= 1'b0;
            ret_kind <= RET_PRT;
            m_state <= ST_WR_ISSUE;
          end else begin
            begin : prt_skip_cell
              reg [3:0] ndx, ndy;
              ndx = spr_dx;
              ndy = spr_dy;
              if ((ndx + 4'd1) < spr_size) begin
                ndx = ndx + 4'd1;
                spr_dx <= ndx;
                pix_x <= spr_base_x + {4'd0, ndx, 8'd0};
                pix_y <= spr_base_y + {4'd0, ndy, 8'd0};
                m_state <= ST_PRT_PLOT;
              end else if ((ndy + 4'd1) < spr_size) begin
                ndx = 4'd0;
                ndy = ndy + 4'd1;
                spr_dx <= ndx;
                spr_dy <= ndy;
                pix_x <= spr_base_x;
                pix_y <= spr_base_y + {4'd0, ndy, 8'd0};
                m_state <= ST_PRT_PLOT;
              end else begin
                prt_idx <= prt_idx + {{IDXW-1{1'b0}}, 1'b1};
                r_stat_pt_done <= r_stat_pt_done + 32'd1;
                r_stat_tok_p <= r_stat_tok_p + 32'd1;
                if (tok_phase == 1'b1) begin
                  if (tok_burst_left <= 16'd1) begin
                    tok_phase <= 1'b0;
                    tok_burst_left <= tok_w_cfg;
                  end else
                    tok_burst_left <= tok_burst_left - 16'd1;
                end
                m_state <= ST_RENDER;
              end
            end
          end
        end

        ST_WR_ISSUE: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (!beat_loaded) begin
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
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (m_axi_bvalid && m_axi_bready) begin
            if (m_axi_bresp[1]) begin
              err_code <= ERR_AXI_W;
              m_state <= ST_ERR;
            end else begin
              r_stat_pix_writes <= r_stat_pix_writes + 32'd1;
              if (glow_en && (glow_i < 3'd4) &&
                  ((ret_kind == RET_WIRE) || (ret_kind == RET_PRT) ||
                   (ret_kind == RET_GLOW))) begin
                /* Arm next halo neighbor (N,E,S,W) */
                begin : glow_arm
                  reg signed [15:0] gx, gy;
                  gx = glow_cx;
                  gy = glow_cy;
                  case (glow_i[1:0])
                    2'd0: gy = gy - 16'sd256;
                    2'd1: gx = gx + 16'sd256;
                    2'd2: gy = gy + 16'sd256;
                    default: gx = gx - 16'sd256;
                  endcase
                  pix_x <= gx;
                  pix_y <= gy;
                  pix_argb <= glow_dim;
                  glow_i <= glow_i + 3'd1;
                  ret_kind <= RET_GLOW;
                  m_state <= ST_GLOW_PLOT;
                end
              end else if ((ret_kind == RET_WIRE) ||
                           ((ret_kind == RET_GLOW) && (glow_ret == RET_WIRE))) begin
                begin : wire_after_wr
                  reg signed [15:0] nx, ny, nz;
                  reg signed [31:0] nerr;
                  reg [15:0] nstep;
                  nx = ln_x;
                  ny = ln_y;
                  nz = ln_z;
                  nerr = ln_err;
                  nstep = ln_step_i;
                  if (nstep < ln_steps) begin
                    if (ln_dom_x) begin
                      nerr = nerr + $signed({16'd0, ln_dy_abs});
                      if (nerr >= 0) begin
                        ny = ny + ln_sy;
                        nerr = nerr - $signed({16'd0, ln_dx_abs});
                      end
                      nx = nx + ln_sx;
                    end else begin
                      nerr = nerr + $signed({16'd0, ln_dx_abs});
                      if (nerr >= 0) begin
                        nx = nx + ln_sx;
                        nerr = nerr - $signed({16'd0, ln_dy_abs});
                      end
                      ny = ny + ln_sy;
                    end
                    nz = nz + ln_z_step;
                    nstep = nstep + 16'd1;
                  end else begin
                    nstep = nstep + 16'd1;
                  end
                  ln_x <= nx;
                  ln_y <= ny;
                  ln_z <= nz;
                  ln_err <= nerr;
                  ln_step_i <= nstep;
                  pix_x <= nx <<< 8;
                  pix_y <= ny <<< 8;
                  pix_z <= nz;
                  pix_argb <= color_from_z(nz, mono_mode);
                end
                m_state <= ST_WIRE_STEP;
              end else begin
                begin : prt_after_wr
                  reg [3:0] ndx, ndy;
                  ndx = spr_dx;
                  ndy = spr_dy;
                  if ((ndx + 4'd1) < spr_size) begin
                    ndx = ndx + 4'd1;
                    spr_dx <= ndx;
                    pix_x <= spr_base_x + {4'd0, ndx, 8'd0};
                    pix_y <= spr_base_y + {4'd0, ndy, 8'd0};
                    m_state <= ST_PRT_PLOT;
                  end else if ((ndy + 4'd1) < spr_size) begin
                    ndx = 4'd0;
                    ndy = ndy + 4'd1;
                    spr_dx <= ndx;
                    spr_dy <= ndy;
                    pix_x <= spr_base_x;
                    pix_y <= spr_base_y + {4'd0, ndy, 8'd0};
                    m_state <= ST_PRT_PLOT;
                  end else begin
                    prt_idx <= prt_idx + {{IDXW-1{1'b0}}, 1'b1};
                    r_stat_pt_done <= r_stat_pt_done + 32'd1;
                    r_stat_tok_p <= r_stat_tok_p + 32'd1;
                    if (tok_phase == 1'b1) begin
                      if (tok_burst_left <= 16'd1) begin
                        tok_phase <= 1'b0;
                        tok_burst_left <= tok_w_cfg;
                      end else
                        tok_burst_left <= tok_burst_left - 16'd1;
                    end
                    m_state <= ST_RENDER;
                  end
                end
              end
            end
          end
        end

        ST_GLOW_PLOT: begin
          if (abort_req) begin
            err_code <= ERR_ABORT;
            m_state <= ST_ERR;
          end else if (in_bounds) begin
            beat_addr <= pix_addr;
            beat_data <= pix_argb;
            beat_loaded <= 1'b0;
            aw_done <= 1'b0;
            w_done <= 1'b0;
            ret_kind <= RET_GLOW;
            m_state <= ST_WR_ISSUE;
          end else if (glow_en && (glow_i < 3'd4)) begin
            begin : glow_skip
              reg signed [15:0] gx, gy;
              gx = glow_cx;
              gy = glow_cy;
              case (glow_i[1:0])
                2'd0: gy = gy - 16'sd256;
                2'd1: gx = gx + 16'sd256;
                2'd2: gy = gy + 16'sd256;
                default: gx = gx - 16'sd256;
              endcase
              pix_x <= gx;
              pix_y <= gy;
              pix_argb <= glow_dim;
              glow_i <= glow_i + 3'd1;
              m_state <= ST_GLOW_PLOT;
            end
          end else if (glow_ret == RET_WIRE) begin
            begin : wire_after_glow_oob
              reg signed [15:0] nx, ny, nz;
              reg signed [31:0] nerr;
              reg [15:0] nstep;
              nx = ln_x;
              ny = ln_y;
              nz = ln_z;
              nerr = ln_err;
              nstep = ln_step_i;
              if (nstep < ln_steps) begin
                if (ln_dom_x) begin
                  nerr = nerr + $signed({16'd0, ln_dy_abs});
                  if (nerr >= 0) begin
                    ny = ny + ln_sy;
                    nerr = nerr - $signed({16'd0, ln_dx_abs});
                  end
                  nx = nx + ln_sx;
                end else begin
                  nerr = nerr + $signed({16'd0, ln_dx_abs});
                  if (nerr >= 0) begin
                    nx = nx + ln_sx;
                    nerr = nerr - $signed({16'd0, ln_dy_abs});
                  end
                  ny = ny + ln_sy;
                end
                nz = nz + ln_z_step;
                nstep = nstep + 16'd1;
              end else begin
                nstep = nstep + 16'd1;
              end
              ln_x <= nx;
              ln_y <= ny;
              ln_z <= nz;
              ln_err <= nerr;
              ln_step_i <= nstep;
              pix_x <= nx <<< 8;
              pix_y <= ny <<< 8;
              pix_z <= nz;
              pix_argb <= color_from_z(nz, mono_mode);
            end
            m_state <= ST_WIRE_STEP;
          end else begin
            begin : prt_after_glow_oob
              reg [3:0] ndx, ndy;
              ndx = spr_dx;
              ndy = spr_dy;
              if ((ndx + 4'd1) < spr_size) begin
                ndx = ndx + 4'd1;
                spr_dx <= ndx;
                pix_x <= spr_base_x + {4'd0, ndx, 8'd0};
                pix_y <= spr_base_y + {4'd0, ndy, 8'd0};
                m_state <= ST_PRT_PLOT;
              end else if ((ndy + 4'd1) < spr_size) begin
                ndx = 4'd0;
                ndy = ndy + 4'd1;
                spr_dx <= ndx;
                spr_dy <= ndy;
                pix_x <= spr_base_x;
                pix_y <= spr_base_y + {4'd0, ndy, 8'd0};
                m_state <= ST_PRT_PLOT;
              end else begin
                prt_idx <= prt_idx + {{IDXW-1{1'b0}}, 1'b1};
                r_stat_pt_done <= r_stat_pt_done + 32'd1;
                r_stat_tok_p <= r_stat_tok_p + 32'd1;
                if (tok_phase == 1'b1) begin
                  if (tok_burst_left <= 16'd1) begin
                    tok_phase <= 1'b0;
                    tok_burst_left <= tok_w_cfg;
                  end else
                    tok_burst_left <= tok_burst_left - 16'd1;
                end
                m_state <= ST_RENDER;
              end
            end
          end
        end

        ST_DONE: begin
          busy <= 1'b0;
          done_lat <= 1'b1;
          err_lat <= 1'b0;
          irq_pending <= 1'b1;
          abort_req <= 1'b0;
          m_state <= ST_IDLE;
        end

        ST_ERR: begin
          busy <= 1'b0;
          done_lat <= 1'b0;
          err_lat <= 1'b1;
          irq_pending <= 1'b1;
          abort_req <= 1'b0;
          m_state <= ST_IDLE;
        end

        default: m_state <= ST_IDLE;
      endcase
    end
  end

endmodule
