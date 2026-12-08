# Vane（风叶）

Apple Silicon Mac 的菜单栏风扇监控与控制工具：显示风扇转速和芯片温度，提供自动、全速和自定义三种风扇模式。界面跟随系统语言，支持英文和简体中文，其他语言显示英文。

## 界面

- 菜单栏图标：系统控制风扇时是空心的 `fan`，Vane 接管时是实心的 `fan.fill`。点击后弹出面板，按 Esc 关闭。VoiceOver 读作「Vane，风扇由 macOS 控制」或「Vane，风扇由 Vane 控制」。
- 面板：风扇卡片（转速和进度条）、温度（处理器、图形处理器，笔记本显示电池、台式机显示系统芯片）、风扇模式，最后是「设置…」和「退出」。没有风扇的机型不显示风扇卡片和风扇模式；一个风扇用一张宽卡片；多个风扇每行两张，数量为奇数时最后一张占满一行。模式按钮按下时变暗；开启「减弱动态效果」时转速进度条不做动画。
- 设置窗口「Vane 设置」（⌘,）：登录时打开、温度单位（跟随系统、°C、°F）。从 Finder 或 Spotlight 再次打开 Vane 也会打开设置窗口，菜单栏图标被隐藏时用它进入。

## 环境

- macOS 27 或更高，Apple Silicon
- Xcode 27 或更高（自带 Swift 6 和 `swift format`）
- XcodeGen：`brew install xcodegen`
- Apple Development 证书（Debug 构建）。App 和 helper 通过 XPC 互相校验 Team ID，ad-hoc 签名的构建不能控制风扇。Release 构建的校验还要求 Developer ID 证书，用 Apple Development 签名的 Release 构建连不上 helper；Debug 构建接受同一 Team 的任何证书。

首次构建前复制签名配置并填入 Team ID（证书 subject 的 OU 字段，不是证书名括号里的 ID）：

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

## 常用命令

| 命令 | 作用 |
| --- | --- |
| `make generate` | 由 `project.yml` 生成 `Vane.xcodeproj`（不入库） |
| `make build` | 构建 Debug 版 App |
| `make run` | 构建，退出正在运行的 Vane 后启动新版本，再检查 helper 是否最新。改完代码一律用它启动，`open` 只会把旧进程调到前台 |
| `make test` | 运行 VaneCore 单元测试 |
| `make lint` | 检查格式和 lint 规则，有任何问题即失败 |
| `make format` | 原地格式化 |
| `make check` | lint + test + build，提交前必须通过 |
| `make probe` | 打印本机的 SMC 风扇键、温度键和面板计算值 |
| `make helper-restart` | 重新构建 helper 后重启它（需要 sudo），否则 launchd 继续运行旧二进制 |
| `make helper-check` | 比较运行中 helper 和构建产物的代码哈希（CDHash），不一致就报错并提示 `make helper-restart` |
| `make helper-log` | 查看 helper 最近 10 分钟的日志 |

格式和 lint 规则在 `.swift-format`。

`sudo Packages/VaneCore/.build/debug/vane-probe test-write` 会把风扇 0 提到 2000 rpm（至少比最低转速高 500 rpm）保持 10 秒再交还系统，用于在新机型上验证写入路径。

## 结构

```
App/                     菜单栏 App（AppKit 生命周期，NSStatusItem 加面板）
  VaneApp.swift          入口和 AppDelegate，再次打开 Vane 时显示设置窗口
  StatusItemController   菜单栏图标、面板窗口、helper 授权提示
  PanelView, FanSection, ModeSection, TemperatureRow
                         面板的 SwiftUI 视图，PanelView 带 #Preview（0、1、2、3、5 个风扇）
  SettingsWindowController, SettingsView
                         设置窗口（NSWindow）和它的内容
  FanModeController      当前模式、自定义转速、保存和启动时恢复
  HelperConnection       SMAppService 注册和到 helper 的 XPC 连接
  ThermalMonitor         定时读取风扇和温度给界面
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
    App->>SM: register daemon (HelperConnection)
    SM-->>App: requiresApproval / enabled
    App->>H: setMode(full) or setCustomSpeed(rpm) over XPC
    loop every 2 s
        H->>SMC: read temperatures
        H->>SMC: F{i}md = 1, F{i}Tg = target
    end
    App--xH: quit / crash / disconnect
    H->>SMC: F{i}md = 0
```

- 自动：交还 macOS；全速：最高转速。
- 没有按温度调速的模式：满载下固件仍把风扇维持在最低转速，更安静的曲线做不到更安静，更激进的曲线只会更吵，实测见硬件笔记。要更大风量就用自定义。
- 自定义：固定转速。选中自定义后面板出现百分比滑块，每档 5%，没有刻度，当前百分比显示在自定义按钮的圆里，松手后生效。0% 是所有风扇都支持的最低转速（风扇不会停转），100% 是共同的最高转速，App 按这个区间把百分比换算成 rpm 发给 helper（区间和换算在 VaneCore 的 `FanPolicy`：`commonSpeedRange`、`customRPM`）。安全规则和其他模式相同。helper 通过单独的 `setCustomSpeed` 调用接收转速，`setMode` 不接受 custom。
- 风扇目标限制在固件给的最低和最高转速之间，不会低于最低转速。读不到最低或最高转速的风扇不会被驱动。
- 控制和安全判断用最热的单个传感器，不用平均值。面板上显示的是平均值。安全判断里，高于 110°C 的读数也算过热，不当作坏值丢弃。
- 最后选的模式和自定义百分比存在 UserDefaults。启动时只有 helper 已经启用才恢复上次的模式，不弹授权提示；helper 没启用就保持自动。
- 授权提示由 `StatusItemController` 弹出，`FanModeController` 不管界面。
- 以下情况 helper 把风扇交还 macOS：切回自动、最热传感器 ≥ 95°C、温度读不到、App 断开连接（退出、崩溃、被强制结束）、helper 收到 SIGTERM、helper 重新启动、连续 3 个 2 秒周期写入失败。helper 崩溃后由 launchd 重新拉起（`KeepAlive.Crashed`），App 发现连接中断也会发消息唤醒它。
- 过热后，最热传感器降到 90°C 以下 Vane 才重新接管，避免风扇在 95°C 附近在两边来回切换。
- 交还失败（写固件模式出错）时，helper 每 2 秒重试到成功为止。每个风扇单独处理，一个失败不影响其他风扇。连续 3 个周期写入失败时，helper 放弃当前模式、交还风扇并断开 App 的连接，面板随之回到自动。
- helper 用一个队列按到达顺序处理每个客户端的消息和断开事件。
- helper 不可用或拒绝模式时，App 回到自动模式，原因只写进日志：`log show --predicate 'subsystem == "app.vane.Vane"'`。

## 硬件笔记

在 Mac Studio（M4 Max，Mac16,9）上实测：

- `FNum` = 2，风扇键 `F{i}Ac` / `F{i}Mn` / `F{i}Mx` / `F{i}Tg` 都是小端 `flt`。
- 模式键是小写的 `F{i}md`，0 表示系统控制，没有 `Ftst` 解锁键。写 `F0md=1` 再写 `F0Tg` 后，转速 10 秒内升到目标；写回 `F0md=0` 后 3 秒落回固件转速。
- 实际转速可能略低于 `F{i}Mn`（989 对 1000 rpm）。
- 自动模式下 14 个核心满载 5 分钟，最热传感器 65 到 75°C，固件一直把风扇维持在最低转速约 1000 rpm。更高温度下固件的转速没有测过。
- CPU 温度来自 `Tp*` / `Te*`。核心空闲断电时 `Tp*` 报恰好 40.0 或个位数，所以要过滤掉。最热核心比平均值高约 20°C。
- GPU 温度来自 `Tg*`，数值随时间变化，但没有在 GPU 负载下验证过。
- IOHIDEventSystem 在这台机器上只给出 `PMU tdie*` / `PMU tdev*`，分不出 CPU 和 GPU。台式机的「系统芯片」温度用 `PMU tdie*` 的平均值。
- Exelban Stats 的 M4 键表里 `Tp01` 等键在 M4 Max 上读数是 2.5 到 4.0，不能直接用。

换新芯片时先跑 `make probe`，对照空闲和满载两次输出确认传感器。
