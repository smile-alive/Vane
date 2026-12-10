<div align="center">
  <img src="docs/images/icon.png" width="128" alt="Vane app icon">
  <h1>Vane</h1>
  <p>Fan speeds, temperatures and fan control for Apple Silicon Macs, in the menu bar.</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-27%2B-blue?style=flat-square" alt="macOS 27 or later">
    <img src="https://img.shields.io/badge/Apple%20Silicon-only-blue?style=flat-square" alt="Apple Silicon only">
    <a href="LICENSE"><img src="https://img.shields.io/github/license/smile-alive/Vane?style=flat-square" alt="MIT license"></a>
  </p>
  <p>English | <a href="README.zh-Hans.md">简体中文</a></p>
  <img src="docs/images/panel-en.png" width="300" alt="The Vane panel under the menu bar: the speeds of two fans, CPU, GPU and SoC temperatures, and the Automatic, Full Speed and Custom modes, with Custom running at 25%">
</div>

## Features

- **Every fan at a glance.** Live speed for each fan, with a bar that shows where it sits between its minimum and maximum.
- **Chip temperatures.** Processor and graphics temperatures, plus the system chip on desktops and the battery on laptops.
- **Three fan modes.**
  - **Automatic** leaves the fans to macOS. This is the default.
  - **Full Speed** runs every fan at its maximum, for long exports, renders and builds.
  - **Custom** holds the fans at a speed from 0% to 100% in 5% steps. 0% is the lowest speed every fan supports, so the fans never stop.
- **Safe by design.** Vane hands the fans back to macOS whenever it can't be sure it is in control. See [Safety](#safety).
- **Feels like part of macOS.** A Liquid Glass panel like Control Center's, a menu bar icon that is hollow while macOS runs the fans and filled while Vane does, VoiceOver and Reduce Motion support.
- **Small extras.** Remembers your mode across launches, opens at login if you want, and shows temperatures in Celsius, Fahrenheit or your system setting. In English and Simplified Chinese.

## Install

There are no prebuilt downloads yet, so Vane is built from source.

### Requirements

- An Apple Silicon Mac with macOS 27 or later
- Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- An Apple Development certificate. The app and its helper check each other's signature, so a build without one can read temperatures but can't control the fans.

### Build and install

1. Clone this repository and open a terminal in it.
2. Copy the signing settings and fill in your Team ID: the OU field of your Apple Development certificate, which the second command prints.

   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   ```bash
   security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject
   ```

3. Build a Release copy, install it to `/Applications` and open it.

   ```bash
   make install
   ```

   Run the same command to update after pulling new code. Vane replaces its helper on the next launch. If it still reports an old helper, run `make helper-restart`, which asks for your password.

## Getting started

1. Click the fan in the menu bar to open the panel. Press Esc or click elsewhere to close it.
2. Pick **Full Speed** or **Custom**. The first time, macOS asks you to allow Vane in **System Settings > General > Login Items & Extensions**. Reading speeds and temperatures works without this.
3. In Custom, drag the slider. The new speed takes effect when you let go, and the Custom button shows the percentage.

Press ⌘, in the panel for Settings. Opening Vane again from Finder or Spotlight also shows Settings, which helps when the menu bar icon is hidden.

## Safety

Vane changes fan speeds through the System Management Controller (SMC) and gives the fans back to macOS when:

- you switch to Automatic, quit Vane, or Vane crashes or is force quit;
- the hottest sensor reaches 95 °C (Vane takes over again only below 90 °C);
- temperatures can't be read, or writing to the SMC fails three times in a row;
- its helper stops, restarts or crashes.

It never sets a speed below the firmware's minimum and never drives a fan whose limits it can't read. Fan control is low-level hardware access, and Vane comes with no warranty; see the [license](LICENSE).

## FAQ

**Which Macs does it support?**
Vane is tested on a Mac Studio (M4 Max). Other Apple Silicon Macs with the same SMC keys should work. If yours doesn't, open an issue with the output of `make probe`; [CONTRIBUTING](CONTRIBUTING.md#supporting-another-mac) explains how.

**Why is there no quiet mode or temperature curve?**
On the Mac tested, the firmware keeps the fans at their minimum speed up to at least 75 °C under full CPU load. A quieter curve can't be quieter than that, and a faster one only adds noise. Use Custom when you want more airflow.

**Why does Vane need to run in the background?**
Changing fan speeds needs root. Vane installs a small helper that macOS runs in the background, and macOS asks you to allow it once. Vane talks only to a helper signed by the same developer, and the helper only to such an app.

**Why isn't it sandboxed or on the Mac App Store?**
The App Sandbox blocks the connection to the SMC that fan control needs.

## Uninstall

1. Switch to Automatic and quit Vane.
2. In **System Settings > General > Login Items & Extensions**, turn Vane off under Allow in the Background and remove it from Open at Login.
3. Move Vane.app to the Trash.

## Contributing

Bug reports, support for more Macs and translations are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for building, testing, how Vane works and hardware notes, and [SECURITY.md](SECURITY.md) for reporting security issues.

## License

Vane is released under the [MIT License](LICENSE).
