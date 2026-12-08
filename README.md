# Vane（风叶）

Apple Silicon Mac 的菜单栏风扇监控与控制工具。当前阶段只读：显示风扇转速和芯片温度。

## 环境

- macOS 26 或更高，Apple Silicon
- Xcode 26 或更高（自带 Swift 6 和 `swift format`）
- XcodeGen：`brew install xcodegen`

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

格式和 lint 规则在 `.swift-format`。

## 结构

```
App/                     SwiftUI 菜单栏 App（MenuBarExtra）
Packages/VaneCore/
  Sources/CSensors/      AppleSMC 和 IOHIDEventSystem 的 C 封装
  Sources/VaneCore/      SMC 解码、传感器选择、ThermalReader
  Sources/vane-probe/    硬件探测命令行
  Tests/VaneCoreTests/   单元测试（Swift Testing）
project.yml              XcodeGen 工程描述
```

App 不启用 App Sandbox，因为沙盒会拦截 AppleSMC 的 IOKit user client。分发走 Developer ID 和公证，不上 App Store。

## 硬件笔记

在 Mac Studio（M4 Max，Mac16,9）上实测：

- `FNum` = 2，风扇键 `F{i}Ac` / `F{i}Mn` / `F{i}Mx` / `F{i}Tg` 都是小端 `flt`。
- 模式键是小写的 `F{i}md`，0 表示系统控制。
- 实际转速可能略低于 `F{i}Mn`（989 对 1000 rpm）。
- CPU 温度来自 `Tp*` / `Te*`。核心空闲断电时 `Tp*` 报恰好 40.0 或个位数，所以要过滤掉。
- GPU 温度来自 `Tg*`，数值随时间变化，但没有在 GPU 负载下验证过。
- IOHIDEventSystem 在这台机器上只给出 `PMU tdie*` / `PMU tdev*`，分不出 CPU 和 GPU。台式机的「系统芯片」温度用 `PMU tdie*` 的平均值。
- Exelban Stats 的 M4 键表里 `Tp01` 等键在 M4 Max 上读数是 2.5 到 4.0，不能直接用。

换新芯片时先跑 `make probe`，对照空闲和满载两次输出确认传感器。
