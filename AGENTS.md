# Vane

在菜单栏查看 Apple Silicon Mac 的风扇转速和温度，并控制风扇的 macOS App。控制风扇要写 SMC，由一个以 root 运行的 helper 完成。

动手前先看：

- `docs/prd.md`：产品规则。改了行为，同一次把它也改掉。
- `CONTRIBUTING.md`：命令、架构图、风扇控制规则和硬件笔记。改了这些内容，同一次把它也改掉。
- `SECURITY.md`：helper 的信任边界。改 helper 之前必须看。

`README.md` 和 `README.zh-CN.md` 内容相同，改一份就同步改另一份。

## 不能破的约束

下面的规则保护硬件和 root 权限。要放宽任何一条，先问用户，并在真实硬件上测试。

**交还风扇**

- 风扇留在手动模式而 helper 已经退出时，转速会一直固定到系统重启。所以每条退出路径都要交还风扇，包括切回自动、App 退出或崩溃、helper 收到 SIGTERM、helper 崩溃后重新启动。
- 一个风扇写入或交还失败时，仍要继续处理其他风扇。交还失败的风扇记在 `FanController` 的 `held` 里，后面的循环会继续重试。
- 过热判断用 `cpuPeak` 和 `gpuPeak`，不用面板上的平均值。没有有效温度时按过热处理。
- 95 °C 交还和 90 °C 重新接管的界限写在 `FanPolicy` 里，其他地方不另写一份。
- `FanController.shutdownRetryLimit` 必须短于 helper plist 里的 `ExitTimeOut`，否则 launchd 会在交还完成前结束 helper。

**写 SMC**

- 只写风扇的模式键和目标转速键，也就是 `F{n}md` 或 `F{n}Md`，以及 `F{n}Tg`。其他键只读。
- 目标转速限制在固件上报的上下限之内。读不到上下限的风扇不驱动。

**helper 的入口**

- App 和 helper 用 `CodeSigning.requirement` 互相校验签名。拿不到 Team ID 时拒绝连接，不放行。
- `HelperProtocol` 只有 `setMode` 和 `setCustomSpeed` 两个方法。helper 自己校验收到的每个值，不信任 App 传来的参数。
- helper 用一个任务按到达顺序处理命令和断开事件。不要绕开这个队列直接调用 `FanController`。
- Release 构建关掉了 `CODE_SIGN_INJECT_BASE_ENTITLEMENTS`，防止其他进程附加到 App 后操控 helper。不要改回来。

## 代码放哪里

| 位置 | 放什么 |
| --- | --- |
| `macOS/` | 菜单栏图标、面板、设置窗口，以及和 helper 的连接 |
| `Shared/` | 不依赖 AppKit 和 helper 的界面和模型，图标和界面文字 |
| `Helper/` | helper 的入口、XPC 监听和 launchd plist，以 root 运行 |
| `Packages/VaneCore/Sources/VaneCore/` | SMC 读写、传感器筛选、风扇规则、`FanController` 和 XPC 协议，App 和 helper 共用 |
| `Packages/VaneCore/Sources/CSensors/` | 访问 AppleSMC 和 HID 温度传感器的 C 代码 |
| `Packages/VaneCore/Sources/vane-probe/` | 打印硬件读数和测试写入的命令行工具 |
| `Packages/VaneCore/Tests/VaneCoreTests/` | 单元测试，用 `FakeFanHardware` 代替真实风扇 |
| `DMG/` | DMG 安装窗口的背景图和 dmgbuild 配置 |

- 风扇规则的判断和计算写进 `VaneCore` 并补测试，不写在视图或 `Helper/main.swift` 里。
- bundle id、Mach 服务名和 plist 文件名用 `HelperConstants` 里的。`HelperPlistTests` 会检查 helper plist 和它一致。
- 两个 Bundle ID 写死为 `app.vane.Vane` 和 `app.vane.Vane.helper`，不随 `APP_BUNDLE_PREFIX` 变。App 和 helper 用它们互相校验身份，`project.yml`、`HelperConstants` 和 helper plist 里的值必须一致。
- `macOS/` 和 `Shared/` 里每个文件只放一个主要类型。

## 写法和容易踩的坑

**并发**

- `Vane` target 默认在 MainActor 上，`VaneCore` 和 `VaneHelper` 不是。`VaneHelper` 在 `project.yml` 里单独设成 `nonisolated`，不要删掉。
- XPC 在自己的队列上回调。在 App 里传给 XPC 的闭包要标 `@Sendable`，再用 `Task { @MainActor in … }` 回到主线程，否则运行时会崩溃。
- `NSXPCConnection` 不是 `Sendable`。helper 的连接表用 `NSLock`，换成 `Mutex` 过不了完整构建。
- `Helper/main.swift` 顶层不能写 `await`，否则调用 `dispatchMain()` 时会崩溃。
- 并发隔离错误要靠完整构建发现，只跑 `swiftc -typecheck` 查不出来。

**界面**

- 面板背景用 `NSGlassEffectView`。SwiftUI 的 `glassEffect` 会把次要文字画成主文字的颜色。
- 面板的 `NSHostingController` 不设 `.preferredContentSize`，它会循环触发布局。设置窗口不受影响。
- `Slider` 不传 `step`，否则 macOS 会画出每一档的刻度。拖动过程中也不取整，否则滑块和数字会互相拉扯。`SpeedDrag` 只在显示和松手时取整。
- 自定义滑块出现过拖不动而 `make check` 照样通过的情况。改 `ModeSection`、`SpeedSlider` 或 `SpeedDrag` 时一次只改一处，改完在屏幕上把滑块从一头拖到另一头。
- 界面文字在代码里写英文，简体中文补进 `Shared/Localizable.xcstrings`。不翻译的内容用 `Text(verbatim:)`。
- 图标和读数要有 VoiceOver 标签。动画要响应「减弱动态效果」。

**helper 注册**

- App 启动时比较 helper 的校验值，变了就重新注册。校验值包含 App 路径、helper plist、可执行文件的内容和文件编号。
- 注销之后立刻重新注册会报 EPERM，频繁重试会让等待更久。`HelperConnection.registerAgain` 里的停顿时间逐次变长，不要改成固定的短间隔。

**DMG**

- `DMG/settings.py` 里的图标位置和背景图里的气流线对应，要一起改。

## 验证

各个 make 目标的作用见 `CONTRIBUTING.md` 的命令表。

| 什么时候 | 跑什么 |
| --- | --- |
| 第一次克隆后 | `make hooks`，之后每次提交前自动跑 `make lint` |
| 每次改完 | `make check` |
| 改了 helper、XPC 协议或风扇规则 | 再跑 `make run`，它会检查运行中的 helper 是不是新构建的那个，然后按 `docs/prd.md` 第 7 节的表格手动检查 |
| 改了 SMC 读取或传感器筛选 | `make probe`，核对最后一段面板读数 |
| 改了 `DMG/` | `make dmg`，再打开镜像看窗口 |

- 签名用的 Team ID 取自环境变量 `APP_TEAM_ID`。没设时 `make build` 和 `make check` 用临时签名，只能证明代码能编译，这样的构建控制不了风扇。
- `make run` 和 `make install` 会退出正在运行的 Vane。
- `make helper-check` 报「helper not running」时，可能只是还没选过全速或自定义，helper 没有启动。
- 不要对运行中的 Vane 执行 `open`，它会弹出设置窗口，也不会换成新构建。
- 不打开面板也能测模式。先退出 Vane，用 `defaults write app.vane.Vane` 写 `fanMode` 和 `customSpeed`，再启动 Vane，用 `make probe` 看转速和控制状态。测完把原来的值写回去。
- 同时看 App 和 helper 的日志：`/usr/bin/log show --last 10m --predicate 'subsystem BEGINSWITH "app.vane.Vane"'`。
- `make clean` 会移走整个 `build/`，包括打好的 DMG。
- 单元测试碰不到真实风扇。实际转速、过热时的表现和 helper 授权只能在有风扇的 Mac 上看，没测过的如实写明。
