# simlog — simulation-time stamps for spdlog in EDA simulation

**English** | [中文](README_zh.md)

A tiny [spdlog](https://github.com/gabime/spdlog) extension that prints **simulation-time** stamps
inside an EDA simulation, from one of two compile-time backends:

| Backend | Macro | Simulation time comes from | Needs |
|---|---|---|---|
| **SVDPI** (default) | `SIMLOG_BACKEND_SVDPI` | the DPI time API `svGetTime()` / `svGetTimePrecision()` (IEEE 1800-2023), or on older simulators `vpi_get_time()` / `tf_gettimeprecision()` | spdlog + `libsimlog.so` (compiled backend: `src/simlog.cpp`) |
| SystemC | `SIMLOG_BACKEND_SYSTEMC` | `sc_time_stamp()` × `sc_get_time_resolution()` | spdlog + SystemC, compiled into `libsimlog.so` |

- **No custom logger type**: `simlog::get()` returns a native `spdlog::logger`, so `add_sink` /
  `set_level` work as usual

## Quick start

### SVDPI (default backend)

#### DPI-C code inside a SystemVerilog simulator

```cpp
#include <simlog/simlog.h>  // SIMLOG_BACKEND_SVDPI is the default: no define needed

extern "C" void tb_step(int cycle) {  // any function the SystemVerilog side imports
  auto log = simlog::get("tb_top");   // first call: create + register + attach the formatter
  log->info("cycle {}", cycle);       // from here on it is native spdlog API
}
```

Output at 1 ps simulation
precision:

```
[       12340 ps][tb_top][info] cycle 42
```

#### From SystemVerilog: `simlog_logger` (`sv/simlog_pkg.sv`)

```systemverilog
import simlog_pkg::*;

module tb;
  initial begin
    // %m is expanded here, so this is the module's hierarchical name — exactly the
    // name SIMLOG_LEVEL's module rules match.
    simlog_logger lg = new($sformatf("%m"));
    lg.info("reset released");
    #10;
    lg.warn($sformatf("cnt=%0d", 1));  // SystemVerilog has no variadic calls
    lg.flush();                        // $finish runs no destructors
  end
endmodule
```

```
[           0 ps][tb][info] reset released
[       10000 ps][tb][warning] cnt=1
```

`xmake` puts the library at `build/<platform>/<arch>/release/libsimlog.so`; hand it to the simulator
together with the SV sources:

```bash
vcs -full64 -sverilog -sv_lib <build-dir>/libsimlog tb.sv   # or pass the .so as a file
```

Where the lines end up is part of the backend: the SVDPI default sink prints through the simulator's
own output stream, so `simv -l sim.log` contains them next to the `$display` lines. The DPI annex
has no print routine, so `sv/simlog_pkg.sv` exports a small `export "DPI-C"` wrapper around
`$write`; the writer prefers that (setting the package scope for the call), falls back to the VPI
routine `vpi_printf()` when the package is not part of the design, and then to `stdout` when there is
no simulator host at all (a plain host-side program). A DPI-C library's own `printf` would never
do: `-l` mirrors the simulator's stream, not the C runtime's stdout.

| SystemVerilog | C ABI (`libsimlog.so`) | Notes |
|---|---|---|
| `new(name)` | `simlog_open(name)` | once per logger; the handle *is* the registered spdlog logger, so two opens of one name are one logger |
| `lg.trace/debug/info/warn/error/critical(msg)` | `simlog_log(handle, level, msg)` | `SIMLOG_TRACE` … `SIMLOG_CRITICAL` are spdlog's levels 0 … 5 |
| `lg.flush()` | `simlog_flush(handle)` | flush before `$finish` |

### SystemC (`--backend=systemc`)

```cpp
#include <simlog/simlog.h>

int sc_main(int, char**) {
  auto log = simlog::get("tb_top");  // first call: create + register + attach the formatter
  log->info("reset released");       // from here on it is native spdlog API
  // getting the same name again later returns the already registered instance
}
```

Output (resolution 1 ps):

```
[       12340 ps][tb_top][info] reset released
[       12340 ps][tb_top][warning] retry limit reached   ← same timestep, same stamp
[       12345 ps][tb_top][info] write complete, addr=0x1ff
```

## Configuration

There is no `init()`. A single environment variable, `SIMLOG_LEVEL`, carries both the global level
and the per-module overrides; its form is detected automatically and it is read once on the first
`simlog::get()` call:

| `SIMLOG_LEVEL` | Meaning |
|---|---|
| `info` | a bare level name (`trace/debug/info/warn/err/critical/off`) sets the global level |
| `*=debug,dma=info` | `module=level` rules, `,` separated, are applied per module |

Default: `info`. An invalid value never silently takes effect: the default level is kept (or the
entry ignored) and a one-line notice is written to stderr.

The environment is the **only run-time knob**; there is no `set_level()` API (two sources of truth).
Levels are applied once at logger creation; to change the level of an existing logger, call the
native `logger->set_level()`. The pattern is fixed to `[%*][%n][%^%l%$] %v` and cannot be
overridden through the environment.

### Per-module levels

```bash
SIMLOG_LEVEL="*=debug,dma=info"    # everything debug, except module "dma" at info
SIMLOG_LEVEL="info"                # simply the global level
```

- Each entry is `module=level`; the only separator is `,` and entries are taken verbatim, so an
  entry containing whitespace (`"*=debug, dma=info"`) is rejected with a stderr notice instead of
  silently becoming a pattern that can never match
- `module` is matched case-sensitively against the logger name passed to `simlog::get()`
- `*` matches any sequence of characters (including none), so a lone `*` is the global rule and
  `dma*` / `*_tb` narrow it down
- The **most specific matching rule wins**: an exact name beats any wildcard, then more literal
  characters, then the rule written later — so `*=debug,dma=info` and `dma=info,*=debug` behave
  identically
- Modules without a matching rule use the global level, and so does the module of a malformed entry
- Only applied when `simlog::get()` creates the logger; an existing logger (including one the user
  registered) is never re-leveled

## Build

The project uses xmake; spdlog (shared library — one logger registry per process), svdpi
(header-only, the DPI-C `<svdpi.h>`, needed only to compile `src/simlog.cpp`) and SystemC (shared
library, SystemC backend only) come from xrepo. The public header declares a single function,
`simlog::get()`; everything else — the time source, the `%*` flag, the default sink, the
`SIMLOG_LEVEL` rules — is compiled into `libsimlog.so` from `src/simlog.cpp`, for both backends, so
the header needs no simulator or SystemC include path.

SV package support is opt-in with `--with-sv=y` (the default is `--with-sv=n`). It uses the
`sv-devel` xmake addon from [`xmake-sv-devel`](https://github.com/kpskp77/xmake-sv-devel)
(SystemVerilog package management and simulation), which supplies the SV rules
(`@addon/sv-devel/...`) and target options. Installing the package does **not** select a
simulator, so VCS is not required; consumers can use any simulator supported by the addon.
Development-only targets are gated separately by `--examples=y` and `--tests=y` (both default
off): `examples/xmake.lua` defines `example`, and `tests/xmake.lua` defines test benches. The root
script includes each script only when the corresponding option is enabled, so package
configuration/install never loads example/test targets or their test-only dependencies. The SVDPI
example and tests additionally require `--with-sv=y` and select `set_simulator("vcs")` inside
`examples/xmake.lua` / `tests/xmake.lua`, so VCS is only required for this repository's SVDPI
example/tests. With the default `--with-sv=n`, neither the addon nor VCS is required: `xmake` builds
`libsimlog.so` in both backends and `xmake install` installs the header and library (without
`sv/simlog_pkg.sv`). Install the addon once following the
[`xmake-sv-devel` documentation](https://github.com/kpskp77/xmake-sv-devel) before configuring
with `--with-sv=y`.

```bash
xmake f --backend=svdpi -y             # default backend; library only, no addon/VCS/tests needed
xmake                                  # libsimlog.so, built from include/ + src/
xmake f --backend=svdpi --with-sv=y -y # + SV package (sv-devel addon, no simulator needed)
xmake f --backend=svdpi --with-sv=y --examples=y -y # + SVDPI example (needs VCS)
xmake run example                      # addon builds examples/svdpi/tb.sv + sv/simlog_pkg.sv in VCS and runs it
xmake f --backend=svdpi --with-sv=y --tests=y -y # + SVDPI suite (needs VCS)
xmake test                             # categories 2-4 in VCS, one process each
xmake f --backend=systemc --examples=y -y # switch to the SystemC backend + example
xmake                                  # libsimlog.so again — the SystemC backend compiled in this time
xmake run example                      # the SystemC example, 6 documented lines
xmake f --backend=systemc --tests=y -y # SystemC tests
xmake test                             # category 1: the unit suite, 15 scenarios
xmake f --backend=svdpi -y             # switch back
```

The `justfile` wraps those same backend loops (each recipe reconfigures with `xmake f` first):

```bash
just test-sc       # xmake f --backend=systemc --tests=y && xmake test
just test-sv       # xmake f --backend=svdpi --with-sv=y --tests=y && xmake test
just example-sc    # xmake f --backend=systemc --examples=y && xmake run example
just example-sv    # xmake f --backend=svdpi --with-sv=y --examples=y && xmake run example
just sc-all        # test-sc + example-sc
just sv-all        # test-sv + example-sv
just               # default: both backends (sc-all + sv-all)
```

The backend option is the compile-time macro of the same name, defined when `src/simlog.cpp` is
compiled into `libsimlog.so`: `--backend=svdpi` defines `SIMLOG_BACKEND_SVDPI` for everything that
depends on the `simlog` target, `--backend=systemc` defines `SIMLOG_BACKEND_SYSTEMC`. Code that
includes the header never needs a define at all; building the library by hand means compiling
`src/simlog.cpp` with one of the macros — or nothing, for the default backend — or, inside xmake,
take the package from [the `eda` repository](#using-simlog-from-another-project).

`libsimlog.so` is NEEDED on `libspdlog.so`: outside xmake (a simulator loading it by hand), make
sure the shared spdlog is findable, e.g. via `LD_LIBRARY_PATH`. Under xmake, `xmake run` and
`xmake test` inject the package lib dir automatically.

## Using simlog from another project

simlog is published in the [EDA xmake package repository](https://github.com/kpskp77/xmake-repo)
. Register that repository once and require the package — that is the whole
integration:

```lua
add_repositories("eda https://github.com/kpskp77/xmake-repo.git")

add_requires("simlog")  -- default SVDPI backend: simlog.h + libsimlog.so (sv/simlog_pkg.sv with sv = true)
-- add_requires("simlog 1.0.0")                                   -- pin a version
-- add_requires("simlog", { configs = { backend = "systemc" } })  -- SystemC backend

target("tb")
  set_kind("shared")      -- a DPI-C library the simulator loads: never an executable, never static
  set_languages("c++17")  -- the header's floor
  add_files("src/*.cpp")
  add_packages("simlog", { public = true })
```

### From SystemVerilog (sv-devel addon)

Built/installed with `--with-sv=y`, the package also carries `sv/simlog_pkg.sv` and the sv-devel metadata next to `lib/libsimlog.so`; no simulator is required to install it. With the
[`sv-devel` addon](https://github.com/kpskp77/xmake-sv-devel) installed, `add_packages("simlog")`
on an SV target compiles the package into the simulator build and loads the shared library as a
DPI library — no manual `-sv_lib`, include path or compile command. This is the default SVDPI
backend (do not select `--backend=systemc`), and DPI libraries require the VCS simulator:

```lua
add_repositories("eda https://github.com/kpskp77/xmake-repo.git")

includes("@addon/sv-devel/config")
set_simulator("vcs")

add_requires("simlog")

target("tb")
  add_rules("@addon/sv-devel/binary")
  add_files("src/*.sv")
  add_packages("simlog")   -- compiles sv/simlog_pkg.sv and loads libsimlog.so
  set_top("tb")
```

```systemverilog
import simlog_pkg::*;

module tb;
  // Module-level declaration initializer: %m is the module name, which is what
  // SIMLOG_LEVEL module rules match.
  simlog_logger lg = new($sformatf("%m"));
  initial begin
    lg.info("reset released");
    #10;
    lg.warn("done");
    lg.flush();                        // $finish runs no destructors
    $finish;
  end
endmodule
```

Output at the default 1 ps timescale:

```
[           0 ps][tb][info] reset released
[       10000 ps][tb][warning] done
```

## Tests

The suite has four categories. Categories 1 and 2 run the same scenario bodies
([`tests/cases.cpp`](tests/cases.cpp)), so the API contract is checked on both backends from one
source; categories 3 and 4 exist because the SystemVerilog side is a separate surface.

| # | Category | Where | How |
|---|---|---|---|
| 1 | SystemC backend | [`tests/systemc/tests.cpp`](tests/systemc/tests.cpp) + [`tests/cases.cpp`](tests/cases.cpp) | `xmake test` — 15 scenarios, one process each |
| 2 | SVDPI, simlog used from C++ | [`tests/svdpi/cpp/`](tests/svdpi/cpp) + the same `cases.cpp` | `xmake test` — the shared scenarios assert exact log lines inside C++, the bench only applies `#delay` |
| 3 | SVDPI, simlog used from SV | [`tests/svdpi/sv/proxy.sv`](tests/svdpi/sv/proxy.sv) | `xmake test` — expected lines in `tests/xmake.lua`, compared with the simulator log written by `simv -l` |
| 4 | mixed C++ + SV, one logger | [`tests/svdpi/mixed/`](tests/svdpi/mixed) | `xmake test` — compared log lines plus a same-entity check |

```bash
xmake f --backend=systemc --tests=y -y && xmake test    # category 1: 15 scenarios
xmake test -v                                 # also show the output of passing tests
xmake run tests stamp                         # run a single scenario directly
xmake f --backend=svdpi --with-sv=y --tests=y -y && xmake test   # categories 2-4 in VCS
xmake f --backend=svdpi --with-sv=y --examples=y -y && xmake run example  # just run the SVDPI example without assertions
just test-sc                                      # same as the SystemC test line
just test-sv                                      # same as the SVDPI test line
```

How the categories work internally — one process per scenario, why there is no host-side SVDPI
harness, what each scenario covers — is maintenance detail; see [AGENTS.md](AGENTS.md) (`Test
conventions`) and the scenario bodies in [`tests/cases.cpp`](tests/cases.cpp).
