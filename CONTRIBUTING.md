# Contributing to Vane

Thanks for helping. Bug fixes, support for more Macs and translations are all welcome. For a larger change, open an issue first so we can agree on the approach.

## Set up

You need the tools and the signing setup from the [README](README.md#install): an Apple Silicon Mac with macOS 27, Xcode 27, XcodeGen and an Apple Development certificate with your Team ID in the `APP_TEAM_ID` environment variable. Without it, `make build` and `make check` sign ad hoc, which only proves that the code compiles, and the targets that launch or package the app stop with an error.

Run `make hooks` once after cloning, so that `make lint` runs before every commit.

`Vane.xcodeproj` is generated from `project.yml` and is not tracked. Run `make generate` after changing `project.yml` or adding files, or use any `make` target that builds.

## Commands

| Command | What it does |
| --- | --- |
| `make generate` | Generate `Vane.xcodeproj` from `project.yml` |
| `make build` | Build the Debug app |
| `make run` | Build, quit the running Vane, launch the new build and check the helper. Always launch through this, because `open` only brings an old process forward |
| `make release` | Build the Release app, signed with your Apple Development certificate. `make release DEVELOPER_ID=1` builds for distribution. It signs with Developer ID and makes the app and helper require Developer ID of each other |
| `make dmg` | Run `make release`, then put the app into `build/Vane-<version>.dmg` with the install window from `DMG/`. It takes `DEVELOPER_ID=1` too, but doesn't notarize. It needs Python 3.11 or later, and the first run downloads [dmgbuild](https://github.com/dmgbuild/dmgbuild) into `build/` |
| `make install` | Replace `/Applications/Vane.app` with a fresh Release build, launch it and check the helper |
| `make test` | Run the VaneCore unit tests |
| `make lint` | Check formatting and lint rules; fails on any finding |
| `make format` | Format sources in place |
| `make check` | Lint, test and build. Must pass before every commit |
| `make hooks` | Run `make lint` before every commit |
| `make clean` | Move `build/`, including any DMG in it, and the generated project to the Trash. Needs the `trash` command |
| `make probe` | Print this Mac's SMC fan and temperature keys and the values the panel shows |
| `make helper-restart` | Restart the helper, which asks for your password. This is rarely needed. At launch, the app registers its helper again whenever the app moved, was reinstalled, or its helper plist or executable changed, and that replaces the running helper |
| `make helper-check` | Fail when the running helper's code hash differs from the helper inside the running app. `make run` and `make install` run it |
| `make helper-log` | Show the helper's log from the last 10 minutes |

The app logs to the `app.vane.Vane` subsystem: `/usr/bin/log show --last 10m --predicate 'subsystem == "app.vane.Vane"'`.

## Pull requests

- Run `make check` and fix every finding. The formatting and lint rules are in `.swift-format`.
- Use [Conventional Commits](https://www.conventionalcommits.org/) for commit messages, for example `fix: hand fans back when the sensor read fails`.
- Keep a pull request to one change. Describe what you tested and on which Mac.
- User-facing strings are English in code. Add their Simplified Chinese translation to `Shared/Localizable.xcstrings`; Xcode adds new keys when it builds.
- Changes to the helper or to fan control need a test in `Packages/VaneCore/Tests` where the logic allows it, and a manual check on real hardware. Check each mode, and check that switching to Automatic, quitting Vane and force quitting it all hand the fans back.

## How Vane works

Reading needs no privileges. The app reads the SMC and the HID temperature sensors directly. Writing fan speeds needs root, so the app registers a small helper as a launchd daemon through `SMAppService` and talks to it over XPC. The helper accepts connections only from an app signed by the same team, and the app accepts connections only from a helper signed by the same team.

```mermaid
sequenceDiagram
    participant App as Vane.app
    participant SM as SMAppService
    participant H as VaneHelper (root)
    participant SMC as AppleSMC
    App->>SM: register the helper
    SM-->>App: requires approval / enabled
    App->>H: set mode over XPC
    loop every 2 seconds
        H->>SMC: read temperatures
        H->>SMC: write fan mode and target speed
    end
    App--xH: quit, crash or disconnect
    H->>SMC: hand fans back to macOS
```

The app doesn't use the App Sandbox, because the sandbox blocks the IOKit connection to AppleSMC.

## Project layout

```
macOS/                   Menu bar app (AppKit lifecycle, NSStatusItem with a panel)
  VaneApp                Entry point
  AppDelegate            Wires the app together; reopening Vane shows Settings
  StatusItemController   Menu bar icon, panel window, helper approval prompt
  PanelView, ModeSection The panel and its mode buttons; PanelView has previews for 0, 1, 2, 3 and 5 fans
  SettingsWindowController, SettingsView
                         The Settings window and its content
  FanModeController      Current mode and custom speed, saved and restored at launch
  HelperConnection       SMAppService registration and the XPC connection to the helper
  ThermalMonitor         Polls fans and temperatures for the UI
Shared/                  Views and models that need neither AppKit nor the helper
  FanSection, TemperatureRow
                         The panel's fan tiles and temperatures
  Localizable.xcstrings, InfoPlist.xcstrings
                         String Catalogs with the Simplified Chinese translation
Helper/                  The privileged helper (launchd daemon) and its launchd plist
DMG/                     The DMG install window
Packages/VaneCore/
  Sources/CSensors/      C wrappers for AppleSMC and IOHIDEventSystem
  Sources/VaneCore/      SMC access, sensor selection, fan policy, FanController, XPC protocol
  Sources/vane-probe/    Command line tool for hardware probing and a write test
  Tests/VaneCoreTests/   Unit tests (Swift Testing)
project.yml              XcodeGen project description, including the signing settings
```

The bundle IDs `app.vane.Vane` and `app.vane.Vane.helper` are fixed. `project.yml`, `HelperConstants` and the launchd plist must agree on them, because the app and the helper use them to verify each other.

## Fan control rules

These rules protect the hardware. A change that relaxes one needs a strong reason and real-hardware testing.

- The helper polls every 2 seconds. Targets stay within each fan's firmware minimum and maximum, and a fan whose limits can't be read is never driven.
- Control and safety use the hottest single sensor, not an average; the panel shows averages. A reading above 110 °C counts as overheating rather than being dropped as noise.
- The fans go back to macOS at 95 °C and Vane takes them again only below 90 °C, so they don't flip between the two near the limit.
- The helper retries handing fans back every 2 seconds until it succeeds, fan by fan, including at helper startup. After SIGTERM, it retries for up to 25 seconds from the signal, and starts a round only if every fan's write retry can finish in that time, so it stops within the 30-second `ExitTimeOut` launchd grants the helper. A fan whose handback fails stays on the helper's list of held fans, so a new mode or a later tick still hands it back. After three failed write cycles in a row, the helper abandons the mode, hands the fans back and disconnects the app, which falls back to Automatic. When the helper stops answering, the app registers it again and then asks for Automatic, because registering alone doesn't start the new helper that hands the fans back.
- launchd restarts the helper after any exit with a non-zero status or a signal, including SIGKILL, even when the app is gone. `AfterInitialDemand` keeps launchd from starting the helper before the app first needs it.
- Quitting waits until the fans are handed back, which takes about a minute when the helper hangs. If the app is killed while it registers the helper again, it finishes that at the next launch.
- The helper processes each client's messages and disconnects in arrival order through one queue. A new client that picks Full Speed or Custom takes over and drops the previous one. Automatic from a client that doesn't control the fans is ignored while another client does, because a dropped app mistakes the disconnect for a helper crash and asks for Automatic. The helper refuses commands that arrive after SIGTERM.
- Custom speeds are a share of the range every fan supports (`FanPolicy.commonSpeedRange` and `customRPM`). The helper takes custom speeds through `setCustomSpeed`; `setMode` refuses `custom`.

## Supporting another Mac

Run `make probe` once with the Mac idle and once under load, for example by running `yes > /dev/null` on every core for a few minutes. Stop the load afterwards with `killall yes`. Attach both outputs, your chip, and your Mac model from `sysctl hw.model` to an issue.

To check the write path on a new Mac, build the probe with `make probe`, then run `sudo Packages/VaneCore/.build/debug/vane-probe test-write`. It runs fan 0 for 10 seconds at 2000 rpm, 500 rpm above its minimum or 500 rpm above its current speed, whichever is highest, but never above its maximum. Then it hands the fan back.

## Hardware notes

Measured on a Mac16,9 Mac Studio with M4 Max:

- `FNum` is 2. The fan keys `F{i}Ac`, `F{i}Mn`, `F{i}Mx` and `F{i}Tg` are little-endian `flt`.
- The mode key is lowercase `F{i}md`, where 0 means system control. There is no `Ftst` unlock key. After writing `F0md=1` and then `F0Tg`, the fan reaches the target within 10 seconds; after writing `F0md=0`, it returns to the firmware's speed within 3 seconds.
- The actual speed can fall below `F{i}Mn`, such as 989 against 1000 rpm.
- With 14 cores at full load for 5 minutes in Automatic, the hottest sensor stayed at 65 to 75 °C and the firmware held the fans at their minimum of about 1000 rpm. The firmware's behaviour at higher temperatures is untested.
- CPU temperatures come from `Tp*` and `Te*`. Idle, powered-down cores report exactly 40.0 or single digits, so Vane filters them out. The hottest core runs about 20 °C above the average.
- GPU temperatures come from `Tg*`. They change over time but haven't been checked under GPU load.
- IOHIDEventSystem only exposes `PMU tdie*` and `PMU tdev*` here, which don't separate CPU and GPU. The SoC temperature shown on desktops is the average of `PMU tdie*`.
- The M4 key table in Exelban's Stats lists keys such as `Tp01` that read 2.5 to 4.0 on the M4 Max, so it can't be used as is.

## Code of conduct

Be respectful and assume good intent. Harassment of any kind isn't tolerated.
