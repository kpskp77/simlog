-- Development-only test targets. This file is included by the root xmake.lua
-- only with --tests=y, so package configuration/install never loads these
-- targets or their test-only dependencies (VCS).

if get_config("backend") == "systemc" then
  -- ── Tests: category 1 (SystemC) ─────────────────────────────────────
  -- Category 1 is a unit binary: it runs the shared scenario bodies from
  -- tests/cases.cpp on a real SystemC kernel. The SVDPI categories live in
  -- the other backend branch and run in a simulator through the sv-devel addon.
  target("tests", function()
    set_kind("binary")
    set_default(false)
    set_warnings("all", "extra", "error")
    add_deps("simlog")
    -- Category 1: the SystemC host (sc_main) + the scenario bodies shared with
    -- the SVDPI C++ suite (category 2, tests/svdpi/cpp).
    add_files("systemc/tests.cpp", "cases.cpp")
    add_includedirs(".")
    add_tests("format", { runargs = "format" })
    add_tests("stamp", { runargs = "stamp" })
    add_tests("resolution-100fs", { runargs = "resolution-100fs" })
    add_tests("resolution-10ns", { runargs = "resolution-10ns" })
    add_tests("env-default", { runargs = "env-default" })
    add_tests("env-warn", { runargs = "env-warn" })
    add_tests("env-off", { runargs = "env-off" })
    add_tests("env-invalid", { runargs = "env-invalid" })
    add_tests("env-modules", { runargs = "env-modules" })
    add_tests("env-modules-wildcard", { runargs = "env-modules-wildcard" })
    add_tests("env-modules-global", { runargs = "env-modules-global" })
    add_tests("env-modules-order", { runargs = "env-modules-order" })
    add_tests("env-modules-invalid", { runargs = "env-modules-invalid" })
    add_tests("registry", { runargs = "registry" })
    add_tests("parse-level", { runargs = "parse-level" })
  end)
elseif get_config("backend") == "svdpi" then
  if not get_config("with-sv") then
    error("simlog: SVDPI tests require --with-sv=y (the simlog_sv target)")
  end
  -- These benches are VCS-only, so selecting VCS is a test configuration
  -- detail: it is only ever reached with --tests=y and never affects package
  -- installation (which must work with any simulator).
  set_simulator("vcs")

  -- ── SVDPI: real-simulator run (Synopsys VCS) ────────────────────────
  -- The shared scenarios run through `xmake test`; each scenario is its own
  -- process so the once-per-process SIMLOG_LEVEL snapshot and SystemC time
  -- resolution stay isolated. `prepare()` in tests/cases.cpp unsets the level
  -- for non-env scenarios; env scenarios set it themselves, so the runner does
  -- not need to manage it for category 2.
  local cpp_base_scenarios = {
    "format",
    "stamp",
    "env-default",
    "env-warn",
    "env-off",
    "env-invalid",
    "env-modules",
    "env-modules-wildcard",
    "env-modules-global",
    "env-modules-order",
    "env-modules-invalid",
    "registry",
    "parse-level",
  }
  local cpp_scaled_scenarios = { "format", "stamp" }

  local function cpp_runargs(name, scale, unit)
    return { "+scenario=" .. name, "+scale=" .. tostring(scale), "+unit=" .. unit }
  end
  -- Category 2 — C++ side of simlog, driven by an SV bench that only advances
  -- time. The backend comes from libsimlog.so, which is a DPI dependency of
  -- this library; its symbols stay undefined here, exactly the way a real
  -- project loads the packaged DPI-C library. tests/cases.cpp is the shared
  -- scenario core, the same file the SystemC unit suite compiles.
  target("svdpi_cpp", function()
    set_kind("shared")
    set_default(false)
    set_warnings("all", "extra", "error")
    set_filename("libsimlog_svdpi_cpp.so")
    add_deps("simlog")
    add_files("svdpi/cpp/core_dpi.cpp", "cases.cpp")
    add_includedirs(".")
    add_rpathdirs("$ORIGIN")
  end)

  -- Category 4 — mixed mode. The SV bench loads only this library, and this
  -- library links libsimlog.so (the `simlog` target) rather than compiling
  -- src/simlog.cpp again: one shared object is one library state, so the C++
  -- logger registry and the SV-side bridge (simlog_open/simlog_log) are the
  -- same state, exactly as for any other consumer. src/simlog.cpp is compiled
  -- once, into the `simlog` target — never duplicated into a test library.
  target("svdpi_mixed", function()
    set_kind("shared")
    set_default(false)
    set_warnings("all", "extra", "error")
    set_filename("libsimlog_svdpi_mixed.so")
    add_deps("simlog")
    add_files("svdpi/mixed/mixed.cpp")
    add_includedirs(".")
    add_packages("svdpi")
    add_rpathdirs("$ORIGIN")
  end)

  -- Category 2 at its four timescales: each timescale needs its own simv
  -- because VCS pins the precision at compile time.
  target("tb_cpp_1ps", function()
    add_rules("@addon/sv-devel/binary")
    set_default(false)
    set_top("tb")
    add_svflags("-override_timescale=1ps/1ps")
    add_files("svdpi/cpp/tb_cpp.sv")
    add_deps("simlog_sv", "simlog", "svdpi_cpp")
    for _, name in ipairs(cpp_base_scenarios) do
      add_tests(name, {
        runenvs = { SIMLOG_LEVEL = "" },
        runargs = cpp_runargs(name, 1, "ps"),
      })
    end
  end)

  target("tb_cpp_100fs", function()
    add_rules("@addon/sv-devel/binary")
    set_default(false)
    set_top("tb")
    add_svflags("-override_timescale=1ns/100fs")
    add_files("svdpi/cpp/tb_cpp.sv")
    add_deps("simlog_sv", "simlog", "svdpi_cpp")
    for _, name in ipairs(cpp_scaled_scenarios) do
      add_tests(name, {
        runenvs = { SIMLOG_LEVEL = "" },
        runargs = cpp_runargs(name, 100, "fs"),
      })
    end
  end)

  target("tb_cpp_1ns", function()
    add_rules("@addon/sv-devel/binary")
    set_default(false)
    set_top("tb")
    add_svflags("-override_timescale=1ns/1ns")
    add_files("svdpi/cpp/tb_cpp.sv")
    add_deps("simlog_sv", "simlog", "svdpi_cpp")
    for _, name in ipairs(cpp_scaled_scenarios) do
      add_tests(name, {
        runenvs = { SIMLOG_LEVEL = "" },
        runargs = cpp_runargs(name, 1, "ns"),
      })
    end
  end)

  target("tb_cpp_1fs", function()
    add_rules("@addon/sv-devel/binary")
    set_default(false)
    set_top("tb")
    add_svflags("-override_timescale=1ns/1fs")
    add_files("svdpi/cpp/tb_cpp.sv")
    add_deps("simlog_sv", "simlog", "svdpi_cpp")
    for _, name in ipairs(cpp_scaled_scenarios) do
      add_tests(name, {
        runenvs = { SIMLOG_LEVEL = "" },
        runargs = cpp_runargs(name, 1, "fs"),
      })
    end
  end)

  -- Category 3 — SV proxy class against libsimlog.so. The expected lines are
  -- read from the simulator's own log (-l), filtered to the simlog lines, so
  -- they prove the default sink writes through the simulator's output stream
  -- and not through C stdout. Each test gets its own log file because all
  -- tests of a target share its run directory.
  target("tb_proxy", function()
    add_rules("@addon/sv-devel/binary")
    set_default(false)
    set_top("tb")
    add_svflags("-override_timescale=1ps/1ps")
    add_files("svdpi/sv/proxy.sv")
    add_deps("simlog_sv", "simlog")
    add_tests("levels", {
      runenvs = { SIMLOG_LEVEL = "" },
      runargs = { "-l", "sim-levels.log", "+scenario=levels" },
      output_file = "sim-levels.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][info] info kept
[           0 ps][tb][warning] warn kept
[           0 ps][tb][error] error kept
[           0 ps][tb][critical] critical kept
[          10 ps][tb][info] info after delay]],
    })
    add_tests("format", {
      runenvs = { SIMLOG_LEVEL = "" },
      runargs = { "-l", "sim-format.log", "+scenario=format" },
      output_file = "sim-format.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][info] plain
[           0 ps][tb][warning] braces {} percent % value=42
[           0 ps][tb][error] format chars: %d %s {
[          20 ps][tb][info] after 20]],
    })
    add_tests("modules", {
      runenvs = { SIMLOG_LEVEL = "" },
      runargs = { "-l", "sim-modules.log", "+scenario=modules" },
      output_file = "sim-modules.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][info] tb first
[           0 ps][dma0][info] dma first
[          10 ps][dma0][warning] dma second
[          10 ps][tb][info] tb second]],
    })
    add_tests("env", {
      runenvs = { SIMLOG_LEVEL = "tb=warn" },
      runargs = { "-l", "sim-env.log", "+scenario=env" },
      output_file = "sim-env.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][warning] tb warn kept
[           0 ps][dma0][info] dma0 info kept]],
    })
    add_tests("empty-name", {
      runenvs = { SIMLOG_LEVEL = "" },
      runargs = { "-l", "sim-empty-name.log", "+scenario=empty-name" },
      output_file = "sim-empty-name.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][info] valid]],
      stderr_filter = "simlog_open: empty logger name",
      pass_stderr_outputs = "[simlog] simlog_open: empty logger name; the handle is null and every line for it is dropped",
    })
  end)

  -- Category 4 — mixed C++/SV bench against libsimlog_svdpi_mixed.so.
  target("tb_mixed", function()
    add_rules("@addon/sv-devel/binary")
    set_default(false)
    set_top("tb")
    add_svflags("-override_timescale=1ps/1ps")
    add_files("svdpi/mixed/tb_mixed.sv")
    add_deps("simlog_sv", "svdpi_mixed")
    add_tests("order", {
      runenvs = { SIMLOG_LEVEL = "" },
      runargs = { "-l", "sim-order.log", "+scenario=order" },
      output_file = "sim-order.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][info] cpp first
[           0 ps][tb][info] sv second
[          10 ps][tb][warning] sv third
[          10 ps][tb][info] cpp fourth]],
    })
    add_tests("sv-first", {
      runenvs = { SIMLOG_LEVEL = "" },
      runargs = { "-l", "sim-sv-first.log", "+scenario=sv-first" },
      output_file = "sim-sv-first.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][info] sv first
[           0 ps][tb][info] cpp second
[          10 ps][tb][error] cpp third
[          10 ps][tb][warning] sv fourth]],
    })
    add_tests("level", {
      runenvs = { SIMLOG_LEVEL = "tb=warn" },
      runargs = { "-l", "sim-level.log", "+scenario=level" },
      output_file = "sim-level.log",
      filter = "^%[ +[0-9]",
      trim_output = true,
      plain = true,
      pass_outputs = [[
[           0 ps][tb][warning] sv warn kept
[           0 ps][tb][warning] cpp warn kept]],
    })
  end)
end
