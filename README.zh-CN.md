<div align="center">
  <img src="docs/images/icon.png" width="128" alt="Vane 应用图标">
  <h1>Vane（风叶）</h1>
  <p>在菜单栏查看 Apple Silicon Mac 的风扇转速和温度，并控制风扇。</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-27%2B-blue?style=flat-square" alt="macOS 27 或更高">
    <img src="https://img.shields.io/badge/Apple%20Silicon-only-blue?style=flat-square" alt="仅支持 Apple Silicon">
    <a href="LICENSE"><img src="https://img.shields.io/github/license/smile-alive/Vane?style=flat-square" alt="MIT 许可证"></a>
  </p>
  <p><a href="README.md">English</a> | 简体中文</p>
  <img src="docs/images/panel-zh-Hans.png" width="300" alt="菜单栏下的 Vane 面板：两个风扇的转速，处理器、图形处理器和系统芯片的温度，以及自动、全速、自定义三种模式，当前自定义为 25%">
</div>

## 功能

- **实时风扇转速。** 显示每个风扇的当前转速，并用进度条显示它占该风扇最高转速的比例。
- **芯片温度。** 显示处理器和图形处理器温度；台式机同时显示系统芯片温度，笔记本显示电池温度。
- **三种风扇模式。**
  - **自动**把风扇交给 macOS 控制，这是默认模式。
  - **全速**将所有风扇开到最高转速，适合长时间导出、渲染和编译。
  - **自定义**把风扇固定在 0% 到 100% 之间的指定转速，每档 5%。0% 是所有风扇都支持的最低转速，风扇不会停转。
- **自动交还控制权。** 芯片过热、读不到温度、写不进 SMC，或者 Vane 和它的 helper 停止运行时，Vane 都会把风扇交还给 macOS，全部情况见[常见问题](#常见问题)。
- **菜单栏面板。** 面板采用与控制中心一致的 Liquid Glass 样式。macOS 控制风扇时菜单栏图标为空心，Vane 控制时为实心。界面支持 VoiceOver 和「减弱动态效果」。
- **偏好设置与多语言。** Vane 会记住上次的模式，支持登录时打开，温度单位可选摄氏、华氏或跟随系统。界面提供英文和简体中文。

## 安装

目前还没有预编译的安装包，需要从源码构建。

需要：

- Apple Silicon Mac，macOS 27 或更高
- Xcode 27 或更高，以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)，可通过 `brew install xcodegen` 安装
- Apple Development 证书，免费 Apple ID 也可以。App 和 helper 会互相校验签名，没有证书的构建能读温度，但不能控制风扇。

在 shell 配置里设置 Team ID。它是 `security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject` 输出里的 OU 字段。

```sh
export APP_TEAM_ID=<team id>
```

然后克隆本仓库，在仓库目录里运行下面的一条命令：

```sh
make install    # 构建、复制到 /Applications 并打开
make dmg        # 打包成 build/Vane-<version>.dmg，需要 Python 3.11+
```

DMG 用开发证书签名，没有公证，在别的 Mac 上会被 Gatekeeper 拦下。

拉取新代码后再运行一次 `make install` 即可更新，Vane 下次启动时会自动换上新的 helper。如果 `make install` 最后报告运行中的 helper 不是 `/Applications/Vane.app` 里的那个，运行 `make helper-restart`，它会要求输入密码。

## 快速上手

1. 点击菜单栏的风扇图标打开面板，按 Esc 或点击别处关闭。
2. 选「全速」或「自定义」。第一次选时，macOS 会要求你在「系统设置 > 通用 > 登录项与扩展」里允许 Vane。允许之后，回到面板再选一次模式。只看转速和温度不需要这一步。
3. 在自定义模式下拖动滑块，松手时生效，自定义按钮里会显示当前百分比。

在面板里按 ⌘, 打开设置。从访达或聚焦搜索再次打开 Vane 也会打开设置，菜单栏图标被隐藏时可以用这个办法。

## 常见问题

**控制风扇安全吗？**
Vane 通过系统管理控制器（SMC）改变风扇转速。出现下面任何一种情况，它都会把风扇交还给 macOS：

- 切回自动、退出 Vane，或者 Vane 崩溃、被强制退出；
- 最热的传感器达到 95 °C，降到 90 °C 以下后才会重新接管；
- 读不到温度；
- 选模式时写入 SMC 失败，或者之后连续三次写入失败；
- helper 停止、重启或崩溃。

Vane 不会把转速设到固件最低值以下，也不会驱动读不到转速上下限的风扇。控制风扇属于底层硬件操作，Vane 不提供任何担保，详见[许可证](LICENSE)。

**支持哪些 Mac？**
Vane 在配备 M4 Max 的 Mac Studio 上测试过。其他提供相同 SMC 键的 Apple Silicon Mac 也可能适用。如果你的机器不行，请附上 `make probe` 的输出提交 issue，做法见英文版 [CONTRIBUTING](CONTRIBUTING.md#supporting-another-mac)。

**为什么没有安静模式或温度曲线？**
在测试的机器上，CPU 满载时固件一直把风扇维持在最低转速，直到至少 75 °C。调低曲线也不会比这更安静，调高只会更吵。想要更大风量，用自定义。

**为什么 Vane 需要在后台运行？**
改变风扇转速需要 root 权限。Vane 会安装一个由 macOS 在后台运行的小 helper，macOS 会请你允许一次。Vane 只和同一开发者签名的 helper 通信，helper 也只接受同一开发者签名的 App 连接。

**为什么不用沙盒，也不上架 Mac App Store？**
App Sandbox 会拦截控制风扇所需的 SMC 连接。Mac App Store 要求 App 启用沙盒，所以 Vane 无法上架。

## 卸载

1. 切回自动，退出 Vane。
2. 在「系统设置 > 通用 > 登录项与扩展」里，关掉「允许在后台」中的 Vane，并把它从「登录时打开」中移除。
3. 把 Vane.app 移到废纸篓。

## 开发

`Vane.xcodeproj` 由 `project.yml` 生成，不入库。

```sh
make hooks       # 每次提交前自动跑 make lint
make generate    # 生成工程
make check       # 格式检查、测试和构建
make help        # 列出全部命令
```

Xcode 读不到 `APP_TEAM_ID`，需要签名的构建都用 `make`。

| 路径 | 内容 |
| --- | --- |
| `Packages/VaneCore` | SMC 读写、风扇规则和单元测试 |
| `Shared` | 不依赖 AppKit 的界面、界面文字和图标 |
| `macOS` | Mac App |
| `Helper` | 以 root 运行、负责控制风扇的 helper |
| `docs/prd.md` | 产品需求文档 |

欢迎报告问题、适配更多机型和补充翻译。测试、工作原理和硬件笔记见英文版 [CONTRIBUTING.md](CONTRIBUTING.md)。安全问题请按 [SECURITY.md](SECURITY.md) 报告。

## 许可证

Vane 采用 [MIT 许可证](LICENSE)发布。
