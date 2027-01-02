-- Development-only example targets. This file is included by the root xmake.lua
-- only with --examples=y; package configuration/install never loads it.

if get_config("backend") == "systemc" then
  target("example", function()
    set_default(false)
    add_deps("simlog")
    set_kind("binary")
    set_warnings("all", "extra", "error")
    add_files("systemc/tb.cpp")
  end)
elseif get_config("backend") == "svdpi" then
  if not get_config("with-sv") then
    error("simlog: SVDPI example requires --with-sv=y (the simlog_sv target)")
  end
  -- The SVDPI example is a VCS bench (DPI library plus VCS-only timescale flag).
  -- Selecting VCS is a development/example detail, never part of package install.
  set_simulator("vcs")
  target("example", function()
    add_rules("@addon/sv-devel/binary")
    set_default(false)
    set_top("tb")
    add_svflags("-override_timescale=1ps/1ps")
    add_files("svdpi/tb.sv")
    add_deps("simlog_sv", "simlog")
  end)
end
