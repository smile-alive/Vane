<div align="center">
  <img src="docs/images/icon.png" width="128" alt="Vane app icon">
  <h1>Vane</h1>
  <p>Fan speeds, temperatures and fan control for Apple Silicon Macs, in the menu bar.</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-27%2B-blue?style=flat-square" alt="macOS 27 or later">
    <img src="https://img.shields.io/badge/Apple%20Silicon-only-blue?style=flat-square" alt="Apple Silicon only">
    <a href="LICENSE"><img src="https://img.shields.io/github/license/smile-alive/Vane?style=flat-square" alt="MIT license"></a>
  </p>
  <p>English | <a href="README.zh-CN.md">简体中文</a></p>
  <img src="docs/images/panel-en.png" width="300" alt="The Vane panel under the menu bar: the speeds of two fans, CPU, GPU and SoC temperatures, and the Automatic, Full Speed and Custom modes, with Custom running at 25%">
</div>

## Features

- **Live fan speeds.** Vane shows each fan's speed and a bar filled to its share of the fan's maximum speed.
- **Chip temperatures.** The panel displays CPU and GPU temperatures, plus the SoC temperature on desktops and the battery temperature on laptops.
- **Three fan modes.**
  - **Automatic** leaves the fans to macOS. This is the default.
  - **Full Speed** runs every fan at its maximum, for long exports, renders and builds.
  - **Custom** holds the fans at a speed from 0% to 100% in 5% steps. 0% is the lowest speed every fan supports, so the fans never stop.
- **Automatic fallback.** Vane hands the fans back to macOS when the chip gets too hot, when it can't read temperatures or write to the SMC, and when Vane or its helper stops. The [FAQ](#faq) lists every case.
- **Menu bar panel.** The panel uses a Liquid Glass style like Control Center. The menu bar icon is hollow while macOS controls the fans and filled while Vane controls them. The interface supports VoiceOver and Reduce Motion.
- **Preferences and localization.** Vane remembers your mode across launches, can open at login, and shows temperatures in Celsius, Fahrenheit or your system setting. The interface is available in English and Simplified Chinese.

## Install

There are no prebuilt downloads yet, so you need to build Vane from source.

Requirements:

- An Apple Silicon Mac with macOS 27 or later
- Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen), installed via `brew install xcodegen`
- An Apple Development certificate. A free Apple ID works. The app and its helper check each other's signature, so a build without one can read temperatures but can't control the fans.

Set your Team ID in your shell profile. It is the OU field printed by `security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject`.

```sh
export APP_TEAM_ID=<team id>
```

Then clone this repository and run one of these in it:

```sh
make install    # build, copy to /Applications and open
make dmg        # package build/Vane-<version>.dmg; needs Python 3.11+
```

The DMG is signed for development and not notarized, so Gatekeeper blocks it on other Macs.

Run `make install` again to update after pulling new code. Vane replaces its helper on the next launch. If `make install` then reports that the running helper is not the one in `/Applications/Vane.app`, run `make helper-restart`, which asks for your password.

## Getting started

1. Click the fan in the menu bar to open the panel. Press Esc or click elsewhere to close it.
2. Pick **Full Speed** or **Custom**. The first time, macOS asks you to allow Vane in **System Settings > General > Login Items & Extensions**. After allowing it, pick the mode again. Reading speeds and temperatures works without this.
3. In Custom, drag the slider. The new speed takes effect when you let go, and the Custom button shows the percentage.

Press ⌘, in the panel for Settings. Opening Vane again from Finder or Spotlight also shows Settings, which helps when the menu bar icon is hidden.

## FAQ

**Is it safe to control the fans?**
Vane changes fan speeds through the System Management Controller (SMC) and gives the fans back to macOS when:

- you switch to Automatic, quit Vane, or Vane crashes or is force quit;
- the hottest sensor reaches 95 °C, and Vane takes over again only below 90 °C;
- Vane cannot read temperatures;
- writing to the SMC fails when you pick a mode, or three times in a row after that;
- its helper stops, restarts or crashes.

It never sets a speed below the firmware's minimum and never drives a fan whose limits it can't read. Fan control is low-level hardware access. Vane comes with no warranty. See the [license](LICENSE).

**Which Macs does it support?**
Vane is tested on a Mac Studio with M4 Max. Other Apple Silicon Macs with the same SMC keys may work. If yours doesn't, open an issue with the output of `make probe`; [CONTRIBUTING](CONTRIBUTING.md#supporting-another-mac) explains how.

**Why is there no quiet mode or temperature curve?**
On the Mac tested, the firmware keeps the fans at their minimum speed up to at least 75 °C under full CPU load. A lower curve can't make the fans quieter than that, and a higher one only adds noise. Use Custom when you want more airflow.

**Why does Vane need to run in the background?**
Changing fan speeds needs root. Vane installs a small helper that macOS runs in the background, and macOS asks you to allow it once. Vane talks only to a helper signed by the same developer, and the helper accepts connections only from an app signed by the same developer.

**Why isn't it sandboxed or on the Mac App Store?**
The App Sandbox blocks the connection to the SMC that fan control needs. Apps on the Mac App Store must be sandboxed, so Vane can't be listed there.

## Uninstall

1. Switch to Automatic and quit Vane.
2. In **System Settings > General > Login Items & Extensions**, turn Vane off under Allow in the Background and remove it from Open at Login.
3. Move Vane.app to the Trash.

## Development

`Vane.xcodeproj` is generated from `project.yml` and is not checked in.

```sh
make hooks       # run make lint before every commit
make generate    # generate the project
make check       # lint, tests and build
make help        # list all commands
```

Xcode does not read `APP_TEAM_ID`. Signed builds go through `make`.

| Path | Contents |
| --- | --- |
| `Packages/VaneCore` | SMC access, fan rules and unit tests |
| `Shared` | Views without AppKit, localization and icon |
| `macOS` | Mac app |
| `Helper` | Root helper that controls the fans |
| `docs/prd.md` | Product requirements (Chinese) |

Bug reports, support for more Macs and translations are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for tests, architecture and hardware notes. See [SECURITY.md](SECURITY.md) for reporting security issues.

## License

Vane is released under the [MIT License](LICENSE).
