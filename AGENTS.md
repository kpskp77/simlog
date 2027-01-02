# AGENTS.md

Guidance for AI coding assistants in this repository: the verification commands and the rules every
change must preserve. Rationale lives in [README.md](README.md) and [README_zh.md](README_zh.md) (the
Chinese translation, which must be updated in the same change) and in the section-header comments of
`include/simlog/simlog.h` (authoritative for *why*).

## The project in one sentence

simlog is a spdlog extension that stamps log lines with **simulation time** (`%*`) — no custom logger
type, no `init()`, no second time source — read from exactly one compile-time backend: **SVDPI**
(default, DPI-C time API) or **SystemC**, both compiled into `libsimlog.so`.
`include/simlog/simlog.h` declares the one public function, `simlog::get()`; everything else lives in
`src/simlog.cpp`.

## Build and verify (mandatory after changes)

The SV package (`simlog_sv`) is opt-in with `--with-sv=y` (default off) and uses the `sv-devel`
xmake addon (rules and target options), installed from an xmake-sv checkout with
`xmake addon --install /path/to/xmake-sv`. Installing the package must not require a simulator:
`--with-sv=y` does not set a simulator, so users can use any simulator supported by the addon.
Development-only targets are isolated behind `--examples=y` and `--tests=y` (both default off):
`examples/xmake.lua` defines the `example` target and `tests/xmake.lua` defines test benches. The
root script includes each script only when the corresponding option is enabled; package
configuration/install therefore never loads example/test targets or their test-only dependencies.
The SVDPI example and tests additionally require `--with-sv=y` and select `set_simulator("vcs")`
inside `examples/xmake.lua` / `tests/xmake.lua`, so VCS is only required for this repository's
SVDPI example/tests. With the default `--with-sv=n`, neither the addon nor VCS is needed: `xmake`
builds `libsimlog.so` and `xmake install` installs only the header and library.

Run the whole suite — the backend is a compile-time choice, so that means *both* configurations:

```bash
xmake f --backend=svdpi -y          # default backend, library only (no addon/VCS/tests)
xmake                               # libsimlog.so (the `simlog` target: include/ + src/)

xmake f --backend=svdpi --with-sv=y -y            # + SV package (sv-devel addon, no simulator/VCS)
xmake f --backend=svdpi --with-sv=y --examples=y -y # + SVDPI example (needs VCS)
xmake run example                   # addon builds examples/svdpi/tb.sv + sv/simlog_pkg.sv in VCS and runs it
xmake f --backend=svdpi --with-sv=y --tests=y -y  # + SVDPI suite (needs VCS)
xmake test                          # categories 2-4 in VCS, one process per test

xmake f --backend=systemc --examples=y -y # SystemC backend + example
xmake                               # libsimlog.so (the `simlog` target: include/ + src/)
xmake run example                   # 6 documented lines (0/10k/20k/30k/40k/40k ps)
xmake f --backend=systemc --tests=y -y   # SystemC backend + tests
xmake test                          # category 1: all 15 scenarios (one process each)

xmake test -v                       # also show stdout of passing tests
xmake run tests stamp               # run one SystemC scenario directly
```

The `justfile` wraps the same backend loops (every recipe reconfigures with `xmake f` first);
the test/example recipes pass `--tests=y` / `--examples=y` (plus `--with-sv=y` for SVDPI): `just test-sc` / `just test-sv`, `just example-sc` / `just example-sv`,
`just sc-all` = `test-sc` + `example-sc`, `just sv-all` = `test-sv` + `example-sv`, and the default
`just` runs both backends (`sc-all` + `sv-all`).
Keep the recipes, `README.md`, `README_zh.md` and this section in sync when changing the justfile.

- **One `simlog` target, always `shared`**: `include/` is the API (`get()` alone), `src/simlog.cpp`
  is everything else — env config, the backend time source, the `%*` flag, the default sink, the
  SV-side C ABI (SVDPI only) → `libsimlog.so`, for both backends. `src/simlog.cpp` is compiled
  exactly once, there; never into a test or example target, and consumers never compile it
  themselves anymore (`get()` is a real exported symbol now, not inline). Dependents link
  `libsimlog.so`; the DPI-C ones add an `$ORIGIN` rpath so the simulator finds it.
- **The header/source split is about dependencies, not the backend**: `simlog.h` stays free of
  `<systemc>` / `<svdpi.h>` and declares only `simlog::get()`; all implementation, for both
  backends, lives in `src/simlog.cpp`. Verify both backends: `xmake test` runs category 1 in the
  SystemC configuration and categories 2-4 in the SVDPI configuration. Without a
  simulator, the SVDPI check is `nm -D libsimlog.so` (six exported `extern "C"` functions, eight
  weak-undefined symbols: four time functions, `vpi_printf`, the design-side DPI export
  `simlog_dpi_write`, and the DPI scope functions `svGetScopeFromName` / `svSetScope`, plus the C++
  white-box symbols the test suites use) — say so when reporting.
- `xmake` runs with `-Wall -Wextra -Werror` on every target; a warning is a build failure, never
  silence one to get green.
- spdlog (shared), svdpi (header-only `<svdpi.h>`) and SystemC (shared) come from xrepo via
  `add_requires`. The spdlog registry must live in exactly one `libspdlog.so` per process, so the
  require is `header_only = false, shared = true` — `shared = true` alone is silently ignored,
  because the package defaults to `header_only` and then installs no library at all (that
  misconfiguration gives every DSO its own registry again). `add_packages` is per target: `simlog`
  takes `spdlog` publicly in both branches, `systemc` publicly only in the SystemC branch, and
  `svdpi` privately (only `src/simlog.cpp` includes it) only in the SVDPI one.
- `xmake run` / `xmake test` inject the shared packages' lib dirs into `LD_LIBRARY_PATH` (SystemC
  and spdlog alike, and the VCS runners through `xmake run`); **never run the SystemC
  `build/.../example` or `build/.../tests` binaries directly** — they link `libsystemc.so`,
  `libspdlog.so` *and* `libsimlog.so`. Outside xmake, make sure `libspdlog.so` (and, for a SystemC
  host, `libsystemc.so`) is findable (e.g. `LD_LIBRARY_PATH`) when something loads `libsimlog.so`.
- A harmless `warning: Ascend SDK not found` appears on this machine; ignore it. The first SystemC
  build is slow, later builds are seconds.

## Layout

```
include/simlog/simlog.h   the public API: simlog::get() alone (+ SIMLOG_API); no backend code, no
                          <systemc>/<svdpi.h> — no simulator or SystemC include path for consumers
src/simlog.cpp            everything else, in four numbered sections: 1 env config, 2 the
                          backend-selected time source (both backends), 3 %* flag / pattern /
                          default sink, 4 get(); the SVDPI backend's writer and the SV-side
                          extern "C" ABI live at the bottom. Built as libsimlog.so for either
                          backend
sv/simlog_pkg.sv          SystemVerilog side: simlog_logger (one object per logger) over that C ABI
examples/svdpi/tb.sv      pure-SystemVerilog example: two modules, each `simlog_logger` created
                          with `$sformatf("%m")`; built and run by the sv-devel addon in VCS
                          (`xmake run example`); its documented lines match the README sample
examples/systemc/tb.cpp   minimal SystemC testbench example (the README output comes from here);
                          includes <systemc> itself now — simlog.h no longer pulls it in
tests/cases.h             shared scenario contract: phase-stepped bodies, expected-stamp helpers
                          (no SystemC, no simulator, no time advancement)
tests/cases.cpp           the 13 backend-agnostic scenarios (format / stamp / env-* / registry /
                          parse-level), compiled into both the SystemC suite and the SVDPI
                          category-2 library
tests/simlog_detail.h     white-box declarations of the detail functions the suites exercise
                          (exported by libsimlog.so, not public API — lives in tests/, never in
                          include/simlog/)
tests/systemc/tests.cpp   category 1: SystemC host (sc_main), sc_time between phases, the two
                          resolution scenarios SVDPI cannot run (100 fs / 10 ns)
tests/svdpi/cpp/          category 2: SVDPI with simlog used from C++ (core_dpi.cpp exports the
                          phase driver, tb_cpp.sv only applies #delay)
tests/svdpi/sv/           category 3: SVDPI with simlog used through sv/simlog_pkg.sv (proxy)
tests/svdpi/mixed/        category 4: C++ + SV through one logger entity (one shared object)
tests/check.h             CHECK / CHECK_EQ, stream capture, env helpers (no test framework)
examples/xmake.lua       development-only `example` target, included by root xmake.lua only
                          with --examples=y; selects VCS for the SVDPI example
tests/xmake.lua           development-only test targets, included by root xmake.lua only with
                          --tests=y; selects VCS for the SVDPI category tests
xmake.lua                 package/install path only: backend + with-sv + examples + tests options
                          (all except backend default off), sv-devel config and simlog_sv package
                          gated by with-sv, one always-shared simlog target, and conditional
                          `includes("examples")` / `includes("tests")`; loading development
                          scripts separately keeps addon/simulator/test deps out of install
                          (svdpi example/tests use the sv-devel binary rule + VCS for example and
                          categories 2-4, one `add_tests()` per scenario; systemc: example +
                          category 1)
justfile                  per-backend recipe wrapper: test-sc/test-sv, example-sc/example-sv,
                          sc-all/sv-all, default `sc-all sv-all`
```

Inside `src/simlog.cpp` the four numbered sections are the map: 1 config (env), 2 the backend-selected
time source, 3 `%*` flag/formatter/default sink, 4 `get()`. Keep new code in the matching section;
`simlog::detail` holds everything except `get()`.

## Invariants

- **Exactly one public C++ API: `simlog::get(name)`.** Everything else stays in `src/simlog.cpp`
  (namespace `simlog::detail`, except `get()`); the header declares nothing else. No
  builder type, no second high-level entry point, no `init()`. The C ABI of `libsimlog.so` is exactly
  six functions: the two time accessors (`simlog_sv_now_ticks` /
  `simlog_sv_resolution_unit`), the writer behind the default sink (`simlog_sv_write`), plus the three
  SV-facing bridge functions (`simlog_open` / `simlog_log` / `simlog_flush`), which exist because
  SystemVerilog cannot call a C++ object. The C++ symbols the test suites reach through
  `tests/simlog_detail.h` (`now_ticks`, `resolution_unit`, `parse_level`, `wildcard_match`,
  `level_for`, `default_sink`, `make_sim_formatter`) are exported white-box surface, not public API.
- **The bridge is a facade**: obtain the logger through `simlog::get()` (never create or reconfigure
  one), log through the native logger with the message as a `"{}"` argument (never as the format
  string), take **no timestamp** from the SV side, and report a broken argument (empty name, null
  handle, level outside 0 … 5, null message) once on stderr while dropping the line.
- **`include/simlog/` keeps exactly one file.** It declares `simlog::get()` only; the
  implementation is one file too (`src/simlog.cpp`, declarations first and definitions after), so no
  new header is needed anywhere — not even for a third backend.
- **One shared object is one library state** (default sink, `SIMLOG_LEVEL` snapshot), and in both
  backends that object is `libsimlog.so`: consumers link it and never compile `src/simlog.cpp`
  themselves (`get()` is a real exported symbol now — a second copy would give two loggers per
  name). The logger registry itself lives in the shared `libspdlog.so`, one per process, which is
  exactly what lets separate DSOs meet at one registry.
- **`sv/simlog_pkg.sv` adds no semantics**: no level filtering, no timestamps, no name guessing. The
  name is explicit (`new($sformatf("%m"))` is the module-level idiom) and `svGetScope()` is not used
  at all.
- **`get()` returns a native `spdlog::logger`** (`std::make_shared` + `spdlog::register_logger`); the
  user keeps `add_sink` / `set_level`. An already-registered logger of the same name is returned
  **untouched** — never re-level, re-pattern or re-sink it.
- **Time is read inside the flag's `format()`**, never cached and never ahead of the call: that is
  what makes the stamp the time *of the log call*, and (SystemC) makes `sc_set_time_resolution()` take
  effect immediately.
- **Exactly one backend is compiled in**, `SIMLOG_BACKEND_SVDPI` by default. The macros are the only
  switch — never a run-time switch, never both at once — and the choice is made where
  `src/simlog.cpp` is compiled (the `simlog` target). The header needs **no** define at all: it
  contains no backend code.
- **The backends meet the rest of the library at exactly three functions**: `now_ticks()`,
  `resolution_unit()` (`{scale, symbol}`) and `simlog_sv_write(text, size)` for the default sink. The
  `%*` flag, the pattern, the levels and `get()` stay backend-agnostic; only the *destination* of a
  line follows the backend (the simulator's output stream on SVDPI — the package's DPI export, else
  `vpi_printf` — and stdout on SystemC), because that is a property of the host. New time-reading
  behaviour belongs in the first two functions, new output routing in the third.
- **Each backend has exactly one time source per process.** SVDPI: `svGetTime(NULL, …)` +
  `svGetTimePrecision(NULL, …)` (`sv_sim_time`, never `sv_scaled_real_time`) when the simulator
  implements IEEE 1800-2023, otherwise `vpi_get_time(NULL, …)` + `tf_gettimeprecision()`, chosen once
  per process by which symbols the host exports; the two paths are never mixed. SystemC:
  `sc_time_stamp().value()` × `sc_get_time_resolution()`.
- **The resolution/precision multiplier is folded into the number, never into the unit**: at 100 fs
  resolution 12340 ticks print `1234000 fs`; a DPI precision of 10 ps prints `{10, "ps"}`. The unit
  column always holds a plain `fs/ps/ns/us/ms/s` symbol, and `scale ≤ 100`.
- **Stamp field is fixed width, right-aligned in 12 columns**, `"{:>12} {}"`. Tests compare full
  lines, so any width change is a deliberate, test-updating change.
- **The pattern is fixed**: `[%*][%n][%^%l%$] %v`, `%*` registered through `custom_flag_formatter`
  (`add_flag<sim_time_flag>('*')`). Not configurable from the environment; `%*` must stay
  non-alphabetic so it cannot collide with a built-in flag.
- **The environment is the only run-time level knob.** `SIMLOG_LEVEL` carries the bare global level
  and `module=level` rules; it is read **once, lazily, on the first `get()`** and never re-read.
  There is no `set_level()`-style API; changing an existing logger's level is native
  `logger->set_level()`. Precedence is defined and order-independent: exact name > wildcard, then
  more literal characters, ties to the rule written later.
- **Invalid configuration is reported, never silently applied**: one line to stderr via `std::fprintf`,
  keeping the default/global level. `spdlog::level::from_str()` stays unused (unknown names map to
  `off`, silently disabling logging). The DPI backend follows the same rule: zero stamp **plus** one
  stderr notice per process.
- **Single-threaded model**: no locks, no atomics; the default sink is the `_st` / null-mutex
  variant and is one process-wide shared instance (`stdout_color_sink_st` on SystemC, a plain
  `base_sink<spdlog::details::null_mutex>` on SVDPI). Any change that needs a mutex is a design change.
- **Synchronous loggers only** (documented limitation): an async logger formats on a background
  thread and the stamp would be the output time.
- **C++17 floor.** The header declares `simlog::get()` only, exported via `SIMLOG_API`
  (dllexport/dllimport on Windows, where the library side defines `SIMLOG_BUILD` — privately, on
  the `simlog` target). It must never include `<systemc>` / `<svdpi.h>` or declare a simulator
  symbol — that keeps `<vpi_user.h>` / `<veriuser.h>` usable next to it in any order and asks no
  simulator or SystemC include path of consumers. All implementation lives in `src/simlog.cpp`.
- **The SVDPI backend asks the simulator for its time, never for a timestamp.** `<svdpi.h>` comes from
  the header-only `svdpi` xrepo package; only `src/simlog.cpp` includes it. `svGetTime` /
  `svGetTimePrecision` (IEEE 1800-2023) are declared **weak**, paired with a weak VPI/PLI fallback
  (`vpi_get_time` + `tf_gettimeprecision`) — a hard reference makes the library unlinkable on every
  pre-2023 simulator (VCS O-2018.09 exports neither). Keep the fallback a plain value query: no VPI
  handle, no `vpi_iterate`/`vpi_scan`, no callback, no registration, no simulator header include
  (the four signatures are declared in `simlog.cpp`; `svTimeVal` *is* `s_vpi_time`).
- **The SVDPI default sink prints through the simulator, not through stdout.** A DPI-C library's
  `printf` goes to the C runtime's stream, which `simv -l sim.log` does not copy — the C++ lines would
  be missing from the simulation log. The DPI annex defines no print routine, so `sv/simlog_pkg.sv`
  exports a one-line `export "DPI-C" function simlog_dpi_write` wrapping `$write`; `simlog_sv_write`
  prefers it (the DPI-first order, mirroring the time source), falls back to the standard IEEE 1800
  VPI routine `vpi_printf()` (weak, like the time functions), and falls back to `stdout` only when the
  host has neither. `simlog_dpi_write` is resolved relative to the active scope, so the writer sets
  the `simlog_pkg` scope (`svSetScope` / `svGetScopeFromName`, also weak) around the call and restores
  the previous scope; if the simulator does not resolve a package as a scope, the VPI path answers.
  The package's `simlog_log` / `simlog_flush` imports are `context` (a DPI export call requires it),
  and the same applies to a user's own DPI import that logs from C++. The line is passed as an
  argument, never as the format string. Do not replace this with a vendor routine (`io_printf`), a
  `FILE*` sink or a second sink: one process-wide sink, one writer, and `simlog::get()` still
  attaches it.
- **`get()` takes `const std::string&`**: spdlog's registry only accepts `std::string`, and a view
  would force an allocation on the registered-logger fast path.

## Where new content goes

| Content | Location |
|---|---|
| New environment knob / rule semantics | `src/simlog.cpp` section 1 (`parse_*`, `level_for`) |
| New time formatting / resolution handling (shared) | `src/simlog.cpp` section 3 (`sim_time_flag`) |
| Time reading of the SystemC backend | `src/simlog.cpp` section 2, inside the SystemC `#if` branch only |
| Time reading of the SVDPI backend | `src/simlog.cpp` — section 2 declares the three `extern "C"` functions, the backend block at the bottom defines them |
| Output routing of the default sink (SVDPI) | `src/simlog.cpp` (`simlog_sv_write`); the sink class itself is section 3 |
| The SV-side C ABI | `src/simlog.cpp` (no header: the target that compiles it carries its own declaration — `tests/svdpi/mixed/mixed.cpp` does) |
| A third backend | `src/simlog.cpp` backend block + a new branch in section 2 (three functions!), a sink in section 3 if the host needs its own output stream, the `backend` option in `xmake.lua`, a test suite, README/AGENTS — treat it as a scope decision |
| New scenario | **Shared (preferred):** a phase-stepped function in `tests/cases.cpp` + the `shared()` list, then the name in the `tests` target's `add_tests()` and in `cpp_base_scenarios` in `tests/xmake.lua`. **SystemC-only:** `tests/systemc/tests.cpp` + `add_tests()` |
| A real-simulator C++ case | a new shared scenario, or a dedicated phase/export in `tests/svdpi/cpp/core_dpi.cpp` + a plusarg arm in `tb_cpp.sv` + `add_tests()` in `tests/xmake.lua` |
| A new SV-side helper | `sv/simlog_pkg.sv` — and, only if new behaviour is needed, a function in `src/simlog.cpp`; never a time source or a level policy in SystemVerilog |
| SystemVerilog-side behaviour (category 3) | a task + `case` arm in `tests/svdpi/sv/proxy.sv` and one `add_tests()` entry in `tests/xmake.lua` (`tb_proxy`) |
| Mixed C++ + SV behaviour (category 4) | a `case` arm in `tests/svdpi/mixed/tb_mixed.sv`, an export in `tests/svdpi/mixed/mixed.cpp`, one `add_tests()` entry in `tests/xmake.lua` (`tb_mixed`) |
| New assertion helper | `tests/check.h` (`namespace test`) |
| Example change | `examples/systemc/tb.cpp` / `examples/svdpi/tb.sv` (+ the expected lines in the `example` target's `add_tests()` in `tests/xmake.lua`) — and the sample output in `README.md` and `README_zh.md` |

Anything that needs a new file in `include/simlog/` is a scope decision: update `README.md`,
`xmake.lua` (`add_headerfiles`) and this file in the same change.

## Test conventions

- **The unit suite is SystemC-only.** `tests/systemc/tests.cpp` is the SystemC host (`sc_main`,
  15 scenarios). The bodies live in `tests/cases.cpp` and are shared with the SVDPI category-2
  library, which keeps both backends honest about the same API contract. Only the two resolution
  scenarios are SystemC-only. Do not add a fake-host harness for SVDPI: it would have to imitate
  the DPI/VPI API, which a simulator already provides.
- **One process per scenario, on purpose**: `SIMLOG_LEVEL` is read once and SystemC accepts a time
  resolution once per run. A new shared scenario must be registered in `tests/xmake.lua` for the
  SystemC `tests` target and in `cpp_base_scenarios` (plus `cpp_scaled_scenarios` if it runs at
  every resolution); registering only one side silently loses coverage.
- **The four categories are fixed**: (1) SystemC backend; (2) SVDPI with simlog used from C++;
  (3) SVDPI through `sv/simlog_pkg.sv`; (4) mixed C++ + SV through one logger entity. Keep new
  coverage in the category whose surface it exercises instead of creating a fifth harness.
- Scenarios whose name does not start with `env-` get `SIMLOG_LEVEL` unset before they run; an
  `env-*` scenario manages the variable itself, before the first `simlog::get()` in that process.
- Use `test::capture` + `test::log_lines()` to assert on exact output lines (`log_lines()` keeps only
  lines starting with `[` and strips ANSI SGR, because SystemC prints its banner on the same stream).
  Flush the logger before `stop()`.
- `CHECK` / `CHECK_EQ` only; a scenario exits non-zero when any check failed. No test framework.
- Every scenario must be deterministic: no wall-clock, no thread ordering, no reliance on sink
  interleaving. Time advances only through the host — `sc_start()` in the SystemC suite, the bench's
  `#delay` in category 2 — never inside a scenario body.
- **The SVDPI side has one harness: `xmake test` through the simulator.** Coverage is added as
  `add_tests()` entries in `tests/xmake.lua`. Category 2 runs the shared scenarios on the `tb_cpp_*`
  targets through `core_dpi.cpp` + `tb_cpp.sv` and asserts in C++; categories 3 and 4 compare the
  exact log lines **read from the simulator's own log (`simv -l` via `output_file`)**, not from the
  stdout redirect — that is what proves the lines travel through the simulator's output stream. The
  `[simlog]` stderr notices stay in the stderr capture on purpose: they are diagnostics for the
  user running the simulator, not part of its log. Category 2 runs the full shared suite at 1 ps
  and `format`/`stamp` at 100 fs / 1 ns / 1 fs; the addon tests pass `+scale`/`+unit` through
  `runargs` so expected stamps stay backend-independent. Each simulator test gets its own `-l`
  log file because the tests of one target share its run directory.

## Code style (mandatory before committing)

```bash
clang-format -i <changed .h/.cpp>
stylua xmake.lua examples/xmake.lua tests/xmake.lua
```

- `.clang-format` (Google base, 2-space indent, column limit 100) and `.stylua.toml` (100 columns, 2
  spaces, double quotes) are authoritative. Format only files you changed.
- `.verible-format` (100 columns, 2 spaces) is the style for the `.sv` files, but verible is not
  installed and is not part of the verification loop: format those by hand in the surrounding style.
- Comments carry the design rationale in this project. A non-obvious rule added in code belongs in a
  comment at least as much as in this file; keep the section banners and per-function "why" comments
  when editing nearby code.
- `SIMLOG_BACKEND_*` is defined **once**, on the `simlog` target in `xmake.lua` (public
  `add_defines`), so every dependent target inherits exactly one backend. Never add a backend
  `add_defines` to an individual target, and never "fix" a mis-selected backend with `-U`.
  `SIMLOG_BUILD` is the companion private define: it selects the dllexport side of `SIMLOG_API`
  and must never be public.

## Pitfalls in this environment (already hit)

- **`sc_main` must stay exported**: `examples/systemc/tb.cpp` uses `SIMLOG_EXAMPLE_EXPORT` and
  `tests/systemc/tests.cpp` uses `SIMLOG_TEST_EXPORT`, so they still run if a build ever uses hidden
  default visibility. Dropping it links but never runs.
- **`xmake run` is mandatory** for anything linking SystemC (no rpath from `add_packages`), and
  the tests/example binaries link `libsimlog.so` now in both backends — run them through
  `xmake test` / `xmake run`, never by hand.
- **The SVDPI simulator symbols are weak on purpose**: `svGetTime` / `svGetTimePrecision`,
  `vpi_get_time` / `tf_gettimeprecision`, `vpi_printf`, `simlog_dpi_write` (a design export, not a
  simulator one) and `svGetScopeFromName` / `svSetScope` are `__attribute__((weak))` (other
  compilers get strong references and no fallback). Never turn them back into hard references: VCS
  O-2018.09 exports none of the time ones, so the link fails. Detection is the pointer being non-null
  at run time — no env-var or compile-time switch.
- **`libsimlog.so` must keep its six entry points exported and its simulator symbols unresolved.**
  `SIMLOG_API` (default visibility, defined in `simlog.h`) is what makes `nm -D` list `simlog_open` /
  `simlog_log` / `simlog_flush` / `simlog_sv_now_ticks` / `simlog_sv_resolution_unit` /
  `simlog_sv_write`. The spdlog registry lives
  in the shared `libspdlog.so`: category 4's single-entity check passes only because every DSO
  links that same shared package; reverting spdlog to header-only gives each DSO its own registry
  again and breaks the test. The four
  simulator time functions, `vpi_printf`, `simlog_dpi_write` and the two DPI scope functions must
  stay **weak undefined** (`w` in `nm -D`): never link a simulator library, never add
  `--no-undefined`. **C linkage is name-only**, so the names in `src/simlog.cpp` and
  `sv/simlog_pkg.sv` (including the `simlog_dpi_write` export) must be kept in step by hand — a
  renamed function still links and corrupts the arguments at run time.
- **A shared library cannot see an executable's symbols unless they are exported**: `libsimlog.so`
  resolves the four time functions, `vpi_printf`, the two scope functions and `simlog_dpi_write`
  (defined by the design when `sv/simlog_pkg.sv` is compiled in) in the global scope, so the *host*
  has to export them (a simulator does). If you link the library into a host binary, that binary
  needs default visibility and `-rdynamic` — otherwise every stamp silently becomes `0 s` plus a
  notice, and the log lines fall back to stdout instead of the simulator's log.
- **A DPI-C library's `printf` does not reach `simv -l sim.log`**: VCS copies its *own* output
  stream into the `-l` file, so the C++ side of a testbench has to print through the simulator. That
  is what `simlog_sv_write` is for (the package's DPI export, else `vpi_printf`); the symptom of
  losing it is a complete log file with the SV lines but none of the C++ ones. Two consequences: the
  default SVDPI sink is a plain `base_sink` (no ANSI colour in the file, and `%^%l%$` simply records
  a colour range nothing consumes), and the category-3/4 diffs read the `-l` file so a regression
  cannot pass.
- **SystemVerilog has no variadic functions, no variadic macros and no method overloading**: that is
  why `simlog_logger` takes a finished string and the call site uses `$sformatf`. Do not pass a format
  plus arguments through DPI, and do not move `$sformatf` into C++.
- **Mixing `<vpi_user.h>` with `<svdpi.h>`**: VCS's `vpi_user.h` defines `t_vpi_time` without the
  `VPI_TIME` guard the DPI header checks, so including both in one translation unit redefines the
  struct. Confined to `src/simlog.cpp`; do not put `<svdpi.h>` back into the header.
- **VCS specifics (O-2018.09-SP2)**: it has no `svGetTime`, so the real-simulator run exercises the
  VPI/PLI path; `tf_gettimeprecision()` reports the global precision even from a module with a
  coarser timescale. When VCS compiles C++ sources itself, `-cc gcc -cpp g++` is required.
  `-override_timescale` overrides every module, including one that declares its own timescale —
  category 2 relies on that, and the expected tick counts assume the overriding timescale.
- **`%m` is scope-sensitive in VCS**: `simlog_logger lg = new($sformatf("%m"));` as a declaration
  initializer in a module's `initial` block yields the module name, but a later assignment yields
  `tb.unnamed$$_0`, and inside a task/function it yields the task scope. `tests/svdpi/sv/proxy.sv`
  therefore creates the levels logger with the declaration initializer and passes it into the task.
- **Switching the backend needs a reconfigure** (`xmake f --backend=… -y`, adding
  `--examples=y` / `--tests=y` for development targets and `--with-sv=y` for the SV package or
  SVDPI example/tests), and the two configurations run different `xmake test` targets (SystemC
  `tests` vs SVDPI `example` and `tb_*`), so a green run of one says nothing about the other.
- The `svdpi` package lives in the local `myrepo` xmake repository and `add_requires("svdpi")`
  must stay **top-level** — outside any `option`/`target` callback, which this xmake version
  rejects. It deliberately sits *after* the `backend` option: `get_config("backend")` guards it,
  so each backend pulls in only its own time-source package (`systemc` vs `svdpi`, never both).
  Do not replace it with a simulator include path.
- The `tests` target (and the SVDPI bench targets) has `set_default(false)`: `xmake` alone does not build it — `xmake test` does.
- `build/` and `.xmake/` are git-ignored; never commit or hand-edit them, and never edit generated
  files to make a test pass.
- SystemC rejects resolutions other than 1/10/100 × unit (E514), which is why `scale ≤ 100` and the
  SystemC tests only cover 1 ps / 100 fs / 10 ns.
- Tick × multiplier uses `__int128` when available (`__SIZEOF_INT128__`): 64-bit overflow starts
  around 1.8e17 ticks at scale 100. Do not replace `wide_ticks` with a plain `std::uint64_t`.
- During SystemC elaboration `sc_time_stamp()` is 0 and that is not an error — the stamp prints
  `[           0 ps]`. The DPI analogue is a host that returns 0 ticks (or cannot answer at all:
  stamp 0 + one stderr notice).
