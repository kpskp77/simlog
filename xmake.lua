set_project("simlog")
set_version("1.3.0")
set_languages("c++17")

add_rules("mode.debug", "mode.release")

-- SV package support is opt-in: the sv-devel addon is only needed to install
-- sv/simlog_pkg.sv and its metadata, never to build/install libsimlog.so itself.
-- Installing the package must not require a simulator, so no simulator is
-- selected here; consumers are free to use any simulator supported by the addon.
option("with-sv", function()
  set_default(false)
  set_description("build/install the SystemVerilog package (needs the sv-devel addon)")
  set_showmenu(true)
end)

-- Development-only targets are gated separately from the package/install path.
-- Package installation never enables these options, so it does not parse example
-- or test targets or request their test-only dependencies (VCS).
option("examples", function()
  set_default(false)
  set_description("build example programs (SVDPI example also needs --with-sv=y)")
  set_showmenu(true)
end)

option("tests", function()
  set_default(false)
  set_description("build test benches (SVDPI tests also need --with-sv=y)")
  set_showmenu(true)
end)

local with_sv = get_config("with-sv")

if with_sv then includes("@addon/sv-devel/config") end

-- The only backend switch: it picks the define on `simlog`, never a run-time option.
option("backend", function()
  set_default("svdpi")
  set_values("svdpi", "systemc")
  set_description("simulation-time backend: svdpi (DPI-C, default) or systemc")
  set_showmenu(true)
end)

-- Top-level on purpose: add_requires is not allowed after option/target blocks here.
-- Shared on purpose: the spdlog logger registry must live in one place per
-- process (libspdlog.so), not one copy per shared object. header_only must be
-- false or the package silently stays header-only and every DSO keeps its own
-- registry again.
add_requires("spdlog", { configs = { header_only = false, shared = true } })
if get_config("backend") == "systemc" then
  add_requires("systemc", { configs = { shared = true } })
else
  add_requires("svdpi")
end

-- One target, one backend, always shared: libsimlog.so is one library state
-- (default sink, SIMLOG_LEVEL snapshot, the SV bridge) no matter the backend,
-- and the SystemC backend's time source is compiled here exactly like the
-- SVDPI one. src/simlog.cpp is compiled exactly once, here, never into a test
-- or example target. Never a static archive and never get_config("kind"): the
-- built-in kind config defaults to static, and both backends need one shared
-- object per process (two copies would be two loggers per name again).
target("simlog", function()
  set_kind("shared")
  set_warnings("all", "extra", "error")
  add_headerfiles("include/(simlog/*.h)")
  add_includedirs("include", { public = true })
  add_files("src/simlog.cpp")
  -- Private: the dllexport side of SIMLOG_API on Windows; consumers must not
  -- inherit it.
  add_defines("SIMLOG_BUILD")
  add_packages("spdlog", { public = true })
  if get_config("backend") == "systemc" then
    add_defines("SIMLOG_BACKEND_SYSTEMC", { public = true })
    add_packages("systemc", { public = true })
  else
    add_defines("SIMLOG_BACKEND_SVDPI", { public = true })
    add_packages("svdpi")
  end
end)

-- The proxy package must be compiled before every bench. A local sv-devel
-- library dependency makes the addon place sv/simlog_pkg.sv first in each
-- binary's source list (own sources are otherwise sorted by path, which puts
-- examples/svdpi/tb.sv before sv/simlog_pkg.sv).
if with_sv then
  target("simlog_sv", function()
    add_rules("@addon/sv-devel/library")
    add_files("sv/simlog_pkg.sv")
  end)
end

-- Keep example/test targets in their own scripts and load them only for
-- development. Installing the package must not require the sv-devel binary
-- rule or a simulator, and xmake evaluates every loaded target during `xmake f`.
if get_config("examples") then includes("examples") end
if get_config("tests") then includes("tests") end
