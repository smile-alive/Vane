import Foundation
import VaneCore

/// Verifies the fan write path on this Mac: raises fan 0 above its current
/// speed for 10 s, then hands it back to the firmware. Never lowers a fan.
func runWriteTest() -> Int32 {
    guard geteuid() == 0 else {
        print("FAIL: test-write needs root. Run: sudo \(CommandLine.arguments[0]) test-write")
        return 1
    }
    let smc: SMC
    do {
        smc = try SMC()
    } catch {
        print("FAIL: cannot open AppleSMC: \(error)")
        return 1
    }
    let writer = FanWriter(smc: smc)
    guard let modeKey = writer.modeKey(fan: 0) else {
        print("FAIL: fan 0 has no mode key (F0md / F0Md)")
        return 1
    }

    // Restore automatic control even if the test is interrupted with Ctrl-C.
    signal(SIGINT, SIG_IGN)
    let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    interrupt.setEventHandler {
        if let rescue = try? SMC() { try? FanWriter(smc: rescue).restoreAutomatic(fan: 0) }
        print("\ninterrupted: fan 0 handed back to macOS")
        exit(130)
    }
    interrupt.resume()

    // Without both limits the clamp in FanWriter.hold could lower the fan, which this test promises never to do.
    guard let minimum = smc.number("F0Mn"), let maximum = smc.number("F0Mx"), maximum > minimum else {
        print("FAIL: fan 0 limits (F0Mn / F0Mx) can't be read")
        return 1
    }
    // Above the fan's current speed too, so a fan the firmware already spun up is never slowed down.
    let current = smc.number("F0Ac") ?? 0
    let requested = min(max(2000, minimum + 500, current + 500), maximum)
    print("mode key: \(modeKey), range \(Int(minimum))-\(Int(maximum)) rpm, requesting \(Int(requested)) rpm")
    report(smc, modeKey: modeKey, label: "before")

    var passed = false
    do {
        let target = try writer.hold(fan: 0, rpm: requested)
        print("PASS: wrote \(modeKey)=1 and F0Tg=\(Int(target))")
        for second in 1...10 {
            Thread.sleep(forTimeInterval: 1)
            report(smc, modeKey: modeKey, label: "hold \(second)s")
        }
        let actual = smc.number("F0Ac") ?? 0
        passed = actual >= target * 0.9
        print(passed ? "PASS: fan reached \(Int(actual)) rpm" : "FAIL: fan stayed at \(Int(actual)) rpm")
    } catch {
        print("FAIL: write rejected: \(error)")
    }

    do {
        try writer.restoreAutomatic(fan: 0)
        print("PASS: wrote \(modeKey)=0")
    } catch {
        print("FAIL: could not hand fan 0 back to macOS: \(error). Reboot to reset the SMC.")
        return 1
    }
    for second in 1...5 {
        Thread.sleep(forTimeInterval: 1)
        report(smc, modeKey: modeKey, label: "auto \(second)s")
    }
    return passed ? 0 : 1
}

private func report(_ smc: SMC, modeKey: String, label: String) {
    let actual = smc.number("F0Ac").map { String(Int($0)) } ?? "?"
    let target = smc.number("F0Tg").map { String(Int($0)) } ?? "?"
    let mode = smc.number(modeKey).map { String(Int($0)) } ?? "?"
    print("  \(label): actual \(actual) rpm, target \(target) rpm, mode \(mode)")
}
