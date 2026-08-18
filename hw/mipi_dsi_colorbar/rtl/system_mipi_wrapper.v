`timescale 1 ns / 1 ps
// Top: existing font_vec + WP3D BD (system) + ATK MIPI DSI colorbar (PL).
// Colorbar keeps its own PL differential clock (AL8/AL7) — proven on M1a.
module system_mipi_wrapper (
    input             sys_clk_p,
    input             sys_clk_n,
    input             sys_rst_n,
    output            mipi_dsi_rst_n,
    output            mipi_dsi_bl,
    output    [3:0]   mipi_dsi_data_p,
    output    [3:0]   mipi_dsi_data_n,
    output            mipi_dsi_clk_p,
    output            mipi_dsi_clk_n
);

  // PS + font_vec @0x80010000 + WP3D @0x80020000 (no PL I/O on this BD)
  system system_i ();

  mipi_dsi_colorbar u_mipi_dsi_colorbar (
      .sys_clk_p       (sys_clk_p),
      .sys_clk_n       (sys_clk_n),
      .sys_rst_n       (sys_rst_n),
      .mipi_dsi_rst_n  (mipi_dsi_rst_n),
      .mipi_dsi_bl     (mipi_dsi_bl),
      .mipi_dsi_data_p (mipi_dsi_data_p),
      .mipi_dsi_data_n (mipi_dsi_data_n),
      .mipi_dsi_clk_p  (mipi_dsi_clk_p),
      .mipi_dsi_clk_n  (mipi_dsi_clk_n)
  );

endmodule
