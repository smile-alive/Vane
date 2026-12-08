# Vane（风叶）

Apple Silicon Mac 的菜单栏风扇监控与控制工具：显示风扇转速和芯片温度，提供安静、自动、高性能、全速和自定义转速五种风扇模式。

## 环境

- macOS 27 或更高，Apple Silicon
- Xcode 27 或更高（自带 Swift 6 和 `swift format`）
- XcodeGen：`brew install xcodegen`
- Apple Development 证书。App 和 helper 通过 XPC 互相校验 Team ID，ad-hoc 签名的构建不能控制风扇。

首次构建前复制签名配置并填入 Team ID（证书 subject 的 OU 字段，不是证书名括号里的 ID）：

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

## 常用命令

| 命令 | 作用 |
| --- | --- |
| `make generate` | 由 `project.yml` 生成 `Vane.xcodeproj`（不入库） |
| `make build` | 构建 Debug 版 App |
| `make run` | 构建并启动 |
| `make test` | 运行 VaneCore 单元测试 |
| `make lint` | 检查格式和 lint 规则，有任何问题即失败 |
| `make format` | 原地格式化 |
| `make check` | lint + test + build，提交前必须通过 |
| `make probe` | 打印本机的 SMC 风扇键、温度键和面板计算值 |
| `make helper-restart` | 重新构建 helper 后重启它（需要 sudo），否则 launchd 继续运行旧二进制 |
| `make helper-log` | 查看 helper 最近 10 分钟的日志 |

格式和 lint 规则在 `.swift-format`。

`sudo Packages/VaneCore/.build/debug/vane-probe test-write` 会把风扇 0 提到 2000 rpm 保持 10 秒再交还系统，用于在新机型上验证写入路径。

## 结构

```
App/                     菜单栏 App（NSStatusItem 加面板），单页设置窗口，注册 helper 并发送模式
  Localizable.xcstrings  String Catalog：代码里写英文源文本，这里放简体中文翻译
Helper/                  特权 helper（launchd 守护进程）和它的 launchd plist
Config/                  签名配置，Local.xcconfig 不入库
Packages/VaneCore/
  Sources/CSensors/      AppleSMC 和 IOHIDEventSystem 的 C 封装
  Sources/VaneCore/      SMC 读写、传感器选择、风扇策略、FanController、XPC 协议
  Sources/vane-probe/    硬件探测和写入测试命令行
  Tests/VaneCoreTests/   单元测试（Swift Testing）
project.yml              XcodeGen 工程描述
```

App 不启用 App Sandbox，因为沙盒会拦截 AppleSMC 的 IOKit user client。分发走 Developer ID 和公证，不上 App Store。

## 风扇控制

读取不需要权限，App 直接读 SMC。写入需要 root，由 helper 完成：

```mermaid
sequenceDiagram
    participant App as Vane.app
    participant SM as SMAppService
    participant H as VaneHelper (root)
    participant SMC as AppleSMC
    App->>SM: register daemon
    SM-->>App: requiresApproval / enabled
    App->>H: setMode(quiet / performance / full) over XPC
    loop every 2 s
        H->>SMC: read temperatures
        H->>SMC: F{i}md = 1, F{i}Tg = target
    end
    App--xH: quit / crash / disconnect
    H->>SMC: F{i}md = 0
```

- 安静：最热传感器 60°C 起步、95°C 满速；高性能：40°C 起步、75°C 满速；全速：最高转速；自动：交还 macOS。
- 自定义：固定转速。选中自定义后面板出现百分比滑块，每档 10%，松手后生效。0% 是所有风扇都支持的最低转速（风扇不会停转），100% 是共同的最高转速，App 按这个区间把百分比换算成 rpm 发给 helper。安全规则和其他模式相同。百分比存在 UserDefaults，App 每次启动仍是自动模式。helper 通过单独的 `setCustomSpeed` 调用接收转速，`setMode` 不接受 custom。
- 风扇目标限制在固件给的最低和最高转速之间，不会低于最低转速。
- 控制和安全判断用最热的单个传感器，不用平均值。面板上显示的是平均值。
- 以下情况 helper 把风扇交还 macOS：最热传感器 ≥ 95°C、温度读不到、App 断开连接（退出、崩溃）、helper 收到 SIGTERM、helper 重新启动。

## 硬件笔记

在 Mac Studio（M4 Max，Mac16,9）上实测：

- `FNum` = 2，风扇键 `F{i}Ac` / `F{i}Mn` / `F{i}Mx` / `F{i}Tg` 都是小端 `flt`。
- 模式键是小写的 `F{i}md`，0 表示系统控制，没有 `Ftst` 解锁键。写 `F0md=1` 再写 `F0Tg` 后，转速 10 秒内升到目标；写回 `F0md=0` 后 3 秒落回固件转速。
- 实际转速可能略低于 `F{i}Mn`（989 对 1000 rpm）。
- CPU 温度来自 `Tp*` / `Te*`。核心空闲断电时 `Tp*` 报恰好 40.0 或个位数，所以要过滤掉。最热核心比平均值高约 20°C。
- GPU 温度来自 `Tg*`，数值随时间变化，但没有在 GPU 负载下验证过。
- IOHIDEventSystem 在这台机器上只给出 `PMU tdie*` / `PMU tdev*`，分不出 CPU 和 GPU。台式机的「系统芯片」温度用 `PMU tdie*` 的平均值。
- Exelban Stats 的 M4 键表里 `Tp01` 等键在 M4 Max 上读数是 2.5 到 4.0，不能直接用。

换新芯片时先跑 `make probe`，对照空闲和满载两次输出确认传感器。
