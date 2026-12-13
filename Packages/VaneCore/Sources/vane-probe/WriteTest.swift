import Foundation
import VaneCore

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

    signal(SIGINT, SIG_IGN)
    let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    interrupt.setEventHandler {
        do {
            try FanWriter(smc: try SMC()).restoreAutomatic(fan: 0)
            print("\ninterrupted: fan 0 handed back to macOS")
        } catch {
            print("\ninterrupted: FAIL: could not hand fan 0 back to macOS: \(error). Reboot to reset the SMC.")
        }
        exit(130)
    }
    interrupt.resume()

    // 测试不能降低风扇转速，写入前必须确认当前转速和固件上下限。
    guard let minimum = smc.number("F0Mn"), let maximum = smc.number("F0Mx"), maximum > minimum else {
        print("FAIL: fan 0 limits (F0Mn / F0Mx) can't be read")
        return 1
    }
    guard let current = smc.number("F0Ac") else {
        print("FAIL: fan 0 speed (F0Ac) can't be read")
        return 1
    }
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
