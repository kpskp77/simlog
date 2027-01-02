# simlog — 为 EDA 仿真中的 spdlog 提供仿真时间戳

[English](README.md) | **中文**

一个轻量的 [spdlog](https://github.com/gabime/spdlog) 扩展，为 EDA 仿真中的日志行加上**仿真时间**戳。
时间由以下两个编译期后端之一提供：

| 后端 | 宏 | 仿真时间来源 | 依赖 |
|---|---|---|---|
| **SVDPI**（默认） | `SIMLOG_BACKEND_SVDPI` | DPI 时间 API `svGetTime()` / `svGetTimePrecision()`（IEEE 1800-2023）；旧版仿真器上回退到 `vpi_get_time()` / `tf_gettimeprecision()` | spdlog + `libsimlog.so`（编译型后端，实现在 `src/simlog.cpp`） |
| SystemC | `SIMLOG_BACKEND_SYSTEMC` | `sc_time_stamp()` × `sc_get_time_resolution()` | spdlog + SystemC，编译进 `libsimlog.so` |

- **无需自定义 logger 类型**：`simlog::get()` 返回原生 `spdlog::logger`，`add_sink` / `set_level` 照常可用

## 快速开始

### SVDPI（默认后端）

#### SystemVerilog 仿真器中的 DPI-C 代码

```cpp
#include <simlog/simlog.h>  // SIMLOG_BACKEND_SVDPI 为默认值，无需定义任何宏

extern "C" void tb_step(int cycle) {  // 任意由 SystemVerilog 侧 import 的函数
  auto log = simlog::get("tb_top");   // 首次调用：创建、注册并绑定格式化器
  log->info("cycle {}", cycle);       // 此后即为原生 spdlog API
}
```

仿真精度为 1 ps 时输出：

```
[       12340 ps][tb_top][info] cycle 42
```

#### 在 SystemVerilog 中使用：`simlog_logger`（`sv/simlog_pkg.sv`）

```systemverilog
import simlog_pkg::*;

module tb;
  initial begin
    // %m 在此展开为模块的层次化名称，正是 SIMLOG_LEVEL 的模块规则所匹配的名字。
    simlog_logger lg = new($sformatf("%m"));
    lg.info("reset released");
    #10;
    lg.warn($sformatf("cnt=%0d", 1));  // SystemVerilog 不支持变参调用
    lg.flush();                        // $finish 不会调用析构函数
  end
endmodule
```

```
[           0 ps][tb][info] reset released
[       10000 ps][tb][warning] cnt=1
```

`xmake` 将库生成到 `build/<platform>/<arch>/release/libsimlog.so`，连同 SV 源码一起交给仿真器：

```bash
vcs -full64 -sverilog -sv_lib <build-dir>/libsimlog tb.sv   # 也可把 .so 作为文件参数传入
```

日志行的输出去向由后端决定：SVDPI 的默认 sink 通过仿真器自身的输出流打印，因此 `simv -l sim.log`
中能与 `$display` 的输出并列看到这些行。DPI 标准并未定义打印例程，所以 `sv/simlog_pkg.sv` 导出了一
个小巧的 `export "DPI-C"` 函数（内部调用 `$write`）；写出路径优先走它（调用前先把作用域切到
`simlog_pkg`），设计中未包含该包时回退到 VPI 例程 `vpi_printf()`，没有仿真器宿主（例如普通宿主程序）
时才回退到 stdout。DPI-C 库自己的 `printf` 永远不会进入 `-l` 文件：`-l` 记录的是仿真器的输出流，
而非 C 运行时的 stdout。

| SystemVerilog | C ABI（`libsimlog.so`） | 说明 |
|---|---|---|
| `new(name)` | `simlog_open(name)` | 每个 logger 调用一次；handle *就是*已注册的 spdlog logger，因此对同一名字两次 open 得到的是同一个 logger |
| `lg.trace/debug/info/warn/error/critical(msg)` | `simlog_log(handle, level, msg)` | `SIMLOG_TRACE` … `SIMLOG_CRITICAL` 对应 spdlog 的级别 0 … 5 |
| `lg.flush()` | `simlog_flush(handle)` | 在 `$finish` 之前调用，以便冲刷缓冲 |

### SystemC（`--backend=systemc`）

```cpp
#include <simlog/simlog.h>

int sc_main(int, char**) {
  auto log = simlog::get("tb_top");  // 首次调用：创建、注册并绑定格式化器
  log->info("reset released");       // 此后即为原生 spdlog API
  // 之后再用同名调用会返回已注册的实例
}
```

输出（分辨率 1 ps）：

```
[       12340 ps][tb_top][info] reset released
[       12340 ps][tb_top][warning] retry limit reached   ← 同一时间步，同一时间戳
[       12345 ps][tb_top][info] write complete, addr=0x1ff
```

## 配置

没有 `init()`。只有一个环境变量 `SIMLOG_LEVEL`，它同时指定全局级别与按模块的覆盖规则；其形式会被自动
识别，并在首次调用 `simlog::get()` 时读取一次：

| `SIMLOG_LEVEL` | 含义 |
|---|---|
| `info` | 单独一个级别名（`trace/debug/info/warn/err/critical/off`）表示设置全局级别 |
| `*=debug,dma=info` | `module=level` 规则，以 `,` 分隔，按模块生效 |

默认值为 `info`。非法配置不会被静默采纳：保留默认级别（或忽略该条目），并向 stderr 输出一行提示。

环境变量是**唯一的运行时开关**；不提供 `set_level()` 之类的 API（否则会出现两个配置来源）。级别仅在
创建 logger 时应用一次；要修改已有 logger 的级别，请调用原生的 `logger->set_level()`。格式串固定为
`[%*][%n][%^%l%$] %v`，不能通过环境变量修改。

### 按模块配置级别

```bash
SIMLOG_LEVEL="*=debug,dma=info"    # 全局 debug，模块 "dma" 为 info
SIMLOG_LEVEL="info"                # 仅设置全局级别
```

- 每个条目为 `module=level`；分隔符只有 `,`，且条目按原样解析，因此含空白的条目
  （`"*=debug, dma=info"`）会被拒绝并在 stderr 给出提示，而不会悄悄变成永远无法匹配的模式
- `module` 与传给 `simlog::get()` 的 logger 名字按大小写敏感的方式匹配
- `*` 匹配任意字符序列（含空序列），因此单独的 `*` 是全局规则，`dma*` / `*_tb` 可用于收窄范围
- **匹配最具体的规则生效**：精确名字优先于任何通配符；其次比较字面字符数，多者优先；仍然相同则后写的
  规则优先——因此 `*=debug,dma=info` 与 `dma=info,*=debug` 行为一致
- 没有匹配规则的模块使用全局级别；条目格式不合法时，该模块同样使用全局级别
- 仅在 `simlog::get()` 创建 logger 时生效；已存在的 logger（包括用户自行注册的）绝不会被重新设置级别

## 构建

项目使用 xmake；spdlog（共享库——整个进程只有一个 logger 注册表）、svdpi（header-only，提供 DPI-C 的
`<svdpi.h>`，仅在编译 `src/simlog.cpp` 时需要）与 SystemC（共享库，仅 SystemC 后端需要）均来自
xrepo。公共头文件只声明一个函数 `simlog::get()`；其余实现——时间源、`%*` flag、默认 sink、
`SIMLOG_LEVEL` 规则——在两个后端下都编译进由 `src/simlog.cpp` 构建的 `libsimlog.so`，
因此头文件不需要任何仿真器或 SystemC 的 include 路径。

SV 包支持通过 `--with-sv=y` 显式开启（默认 `--with-sv=n`），它依赖来自
[`xmake-sv-devel`](https://github.com/kpskp77/xmake-sv-devel) 的 `sv-devel` xmake
addon（SystemVerilog 的包管理与仿真支持），以获取 SV 规则（`@addon/sv-devel/...`）与目标选项。
安装该包时不会选择模拟器，因此不需要 VCS；使用方可以选择该 addon 支持的其他模拟器。
开发用途的目标由 `--examples=y` 与 `--tests=y`（均默认关闭）分别控制：`examples/xmake.lua`
定义 `example`，`tests/xmake.lua` 定义测试目标。根 `xmake.lua` 只在对应该选项开启时 include
这些脚本，因此包配置/安装过程完全不会加载 example/测试目标及其专用依赖。SVDPI example 与测试
还需要 `--with-sv=y`，并在 `examples/xmake.lua` / `tests/xmake.lua` 中选择
`set_simulator("vcs")`，所以只有运行本仓库的 SVDPI example/测试时才需要 VCS。默认
`--with-sv=n` 时既不需要该 addon 也不需要 VCS：`xmake` 可在两种后端下构建 `libsimlog.so`，
`xmake install` 也只安装头文件与库（不含 `sv/simlog_pkg.sv`）。如需开启 SV 包支持，请先按照
[`xmake-sv-devel` 文档](https://github.com/kpskp77/xmake-sv-devel)安装一次 addon。

```bash
xmake f --backend=svdpi -y             # 默认后端；仅构建库，无需 addon/VCS/测试目标
xmake                                  # libsimlog.so，由 include/ + src/ 构建
xmake f --backend=svdpi --with-sv=y -y # + SV 包（只需 sv-devel addon，无需模拟器）
xmake f --backend=svdpi --with-sv=y --examples=y -y # + SVDPI 示例（需要 VCS）
xmake run example                      # 由 addon 用 VCS 构建 examples/svdpi/tb.sv + sv/simlog_pkg.sv 并运行
xmake f --backend=svdpi --with-sv=y --tests=y -y # + SVDPI 套件（需要 VCS）
xmake test                             # 在 VCS 中校验 category 2-4，每个场景独立进程
xmake f --backend=systemc --examples=y -y # 切换到 SystemC 后端 + 示例
xmake                                  # 同样是 libsimlog.so——这次编译进去的是 SystemC 后端
xmake run example                      # SystemC 示例，6 行文档输出
xmake f --backend=systemc --tests=y -y # SystemC 测试
xmake test                             # category 1：单元测试，15 个场景
xmake f --backend=svdpi -y             # 切回
```

`justfile` 封装了同样的双后端循环（每个 recipe 都会先 `xmake f` 重新配置）：

```bash
just test-sc       # xmake f --backend=systemc --tests=y && xmake test
just test-sv       # xmake f --backend=svdpi --with-sv=y --tests=y && xmake test
just example-sc    # xmake f --backend=systemc --examples=y && xmake run example
just example-sv    # xmake f --backend=svdpi --with-sv=y --examples=y && xmake run example
just sc-all        # test-sc + example-sc
just sv-all        # test-sv + example-sv
just               # 默认：两个后端全跑（sc-all + sv-all）
```

后端选项即同名的编译期宏，在把 `src/simlog.cpp` 编译进 `libsimlog.so` 时生效：
`--backend=svdpi` 为所有依赖 `simlog` 目标的构建目标定义 `SIMLOG_BACKEND_SVDPI`，
`--backend=systemc` 则定义 `SIMLOG_BACKEND_SYSTEMC`。包含头文件的代码完全不需要任何定义；手工构建
该库则是用其中一个宏（默认后端可不定义）编译 `src/simlog.cpp`——或者，在 xmake 内直接使用
[`eda` 仓库中的包](#在其他项目中集成-simlog)。

`libsimlog.so` 依赖（NEEDED）`libspdlog.so`：在 xmake 之外使用（例如由仿真器手工加载）时，需确保
共享版 spdlog 可被找到，可借助 `LD_LIBRARY_PATH`。在 xmake 内，`xmake run` 与 `xmake test` 会
自动注入各包的 lib 目录。

## 在其他项目中集成 simlog

simlog 已收录到 [EDA xmake 包仓库](https://github.com/kpskp77/xmake-repo)。注册该仓库并 require 该包，
集成就完成了：

```lua
add_repositories("eda https://github.com/kpskp77/xmake-repo.git")

add_requires("simlog")  -- 默认 SVDPI 后端：simlog.h + libsimlog.so（sv = true 时含 sv/simlog_pkg.sv）
-- add_requires("simlog 1.0.0")                                   -- 固定版本
-- add_requires("simlog", { configs = { backend = "systemc" } })  -- SystemC 后端

target("tb")
  set_kind("shared")      -- 由仿真器加载的 DPI-C 库：不能是可执行文件，也不能是静态库
  set_languages("c++17")  -- 头文件的最低要求
  add_files("src/*.cpp")
  add_packages("simlog", { public = true })
```

### 在 SystemVerilog 项目中使用（sv-devel addon）

以 `--with-sv=y` 构建/安装时，该包在 `lib/libsimlog.so` 之外同样包含 `sv/simlog_pkg.sv` 与 sv-devel 元数据，安装本身不需要任何模拟器。安装好
[`sv-devel` addon](https://github.com/kpskp77/xmake-sv-devel) 后，在 SV 目标上
`add_packages("simlog")` 会将该包编进仿真构建，并把共享库作为 DPI 库加载——无需手工指定
`-sv_lib`、头文件路径或编译命令。这里使用默认的 SVDPI 后端（不要选择 `--backend=systemc`），
且 DPI 库需要 VCS 仿真器：

```lua
add_repositories("eda https://github.com/kpskp77/xmake-repo.git")

includes("@addon/sv-devel/config")
set_simulator("vcs")

add_requires("simlog")

target("tb")
  add_rules("@addon/sv-devel/binary")
  add_files("src/*.sv")
  add_packages("simlog")   -- 编译 sv/simlog_pkg.sv 并加载 libsimlog.so
  set_top("tb")
```

```systemverilog
import simlog_pkg::*;

module tb;
  // 模块级声明初始化：%m 就是模块名，正是 SIMLOG_LEVEL 模块规则匹配的名字。
  simlog_logger lg = new($sformatf("%m"));
  initial begin
    lg.info("reset released");
    #10;
    lg.warn("done");
    lg.flush();                        // $finish 不会调用析构函数
    $finish;
  end
endmodule
```

默认 1 ps 时间尺度下的输出：

```
[           0 ps][tb][info] reset released
[       10000 ps][tb][warning] done
```

## 测试

测试分为四个 category。Category 1 与 2 共用同一套场景主体（[`tests/cases.cpp`](tests/cases.cpp)），
使同一份源码在两个后端上校验 API 契约；category 3 与 4 则覆盖 SystemVerilog 侧这一独立接口。

| # | Category | 位置 | 方式 |
|---|---|---|---|
| 1 | SystemC 后端 | [`tests/systemc/tests.cpp`](tests/systemc/tests.cpp) + [`tests/cases.cpp`](tests/cases.cpp) | `xmake test`——15 个场景，每个场景独立进程 |
| 2 | SVDPI，C++ 侧使用 simlog | [`tests/svdpi/cpp/`](tests/svdpi/cpp) + 同一份 `cases.cpp` | `xmake test`——共享场景在 C++ 中断言精确日志行，bench 仅负责 `#delay` |
| 3 | SVDPI，SV 侧使用 simlog | [`tests/svdpi/sv/proxy.sv`](tests/svdpi/sv/proxy.sv) | `xmake test`——期望行写在 `tests/xmake.lua` 中，与 `simv -l` 生成的仿真器日志逐行比较 |
| 4 | C++ 与 SV 共用同一 logger | [`tests/svdpi/mixed/`](tests/svdpi/mixed) | `xmake test`——比较日志行并校验为同一实体 |

```bash
xmake f --backend=systemc --tests=y -y && xmake test    # category 1：15 个场景
xmake test -v                                 # 同时显示通过用例的输出
xmake run tests stamp                         # 直接运行单个场景
xmake f --backend=svdpi --with-sv=y --tests=y -y && xmake test   # 在 VCS 中运行 category 2-4
xmake f --backend=svdpi --with-sv=y --examples=y -y && xmake run example  # 只运行 SVDPI 示例，不做断言
just test-sc                                      # 等价于 SystemC 测试那行
just test-sv                                      # 等价于 SVDPI 测试那行
```

各 category 的内部实现（每个场景独立进程的原因、为何不设宿主机侧的 SVDPI harness、各场景的覆盖范围）
属于维护细节，参见 [AGENTS.md](AGENTS.md)（`Test conventions`）与场景主体
[`tests/cases.cpp`](tests/cases.cpp)。
