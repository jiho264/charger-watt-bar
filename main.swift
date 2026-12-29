import AppKit
import IOKit
import ServiceManagement

let smc = SMC()

/// CPU core temperature sensors of the M4 family (key list from exelban/stats).
/// Keys a chip does not have are skipped; other chips show no temperature.
let cpuTemperatureKeys = ["Te05", "Te0S", "Te09", "Te0H",
                          "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"]

/// One read-only snapshot. Power values come from the SMC (live); the battery
/// registry, which macOS refreshes only about once a minute, gives the rest.
/// Its own power values stay old for that long after a wake or a plug-in, so
/// none of them are used.
struct Power {
    var connected = false
    var charging = false
    var percent: Int?
    var inputW: Double?      // measured power coming in from the charger
    var inputV: Double?
    var inputA: Double?
    var ratedW: Int?         // what the charger negotiated
    var kind: String?        // charger type as macOS describes it
    var negotiated: String?  // voltage and current agreed with the charger
    var profiles: [String] = []  // every voltage the charger offers
    var batteryW: Double?    // + charging, - discharging
    var systemW: Double?     // what the Mac is drawing right now
    var cpuC: [Double] = []  // one reading per CPU core sensor

    static func read() -> Power? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func prop(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        var p = Power()
        p.connected = prop("ExternalConnected") as? Bool ?? false
        p.charging = prop("IsCharging") as? Bool ?? false
        p.percent = (prop("CurrentCapacity") as? NSNumber)?.intValue
        p.systemW = smc?.float("PSTR")
        // A sleeping core cluster can report 0 or less.
        p.cpuC = cpuTemperatureKeys.compactMap { smc?.float($0) }.filter { $0 > 10 && $0 < 130 }
        guard p.connected else {
            // On battery, everything the Mac draws comes out of the battery.
            if let w = p.systemW { p.batteryW = -w }
            return p
        }
        p.batteryW = smc?.int32("B0AP").map { Double($0) / 1000 }  // mW, negative when discharging
        p.inputW = smc?.float("PDTR")
        p.inputV = smc?.float("VD0R")
        p.inputA = smc?.float("ID0R")
        let adapter = prop("AdapterDetails") as? [String: Any] ?? [:]
        p.ratedW = (adapter["Watts"] as? NSNumber)?.intValue
        if let d = adapter["Description"] as? String { p.kind = d == "pd charger" ? "USB PD" : d }
        func pair(_ entry: [String: Any], _ voltKey: String, _ ampKey: String) -> (String, String)? {
            guard let mv = entry[voltKey] as? NSNumber, let ma = entry[ampKey] as? NSNumber else { return nil }
            return (String(format: "%g", mv.doubleValue / 1000), String(format: "%g", ma.doubleValue / 1000))
        }
        p.negotiated = pair(adapter, "AdapterVoltage", "Current").map { "\($0.0) V · \($0.1) A" }
        p.profiles = (adapter["UsbHvcMenu"] as? [[String: Any]] ?? [])
            .compactMap { pair($0, "MaxVoltage", "MaxCurrent").map { "\($0.0) V · \($0.1) A" } }
        return p
    }

    var label: String { connected ? "POWER IN" : "BATTERY" }

    /// Charger input while plugged in, battery draw otherwise.
    var shownW: Double? {
        if connected { return inputW }
        guard let b = batteryW, b < 0 else { return nil }
        return -b
    }

    /// Using the battery: unplugged, or plugged in but the battery is supplementing.
    var drainingBattery: Bool { !connected || (batteryW ?? 0) < -0.5 }

    var title: String {
        shownW.map { String(format: "%.1fW", $0) } ?? (connected ? "?W" : "–")
    }

    /// The hottest core, which is what a package temperature reading means.
    var hottestC: Double? { cpuC.max() }

    var details: [String] {
        var lines: [String] = []
        if connected {
            lines.append("Charger input: " + (inputW.map { String(format: "%.1f W", $0) } ?? "unknown"))
            if let v = inputV, let a = inputA { lines.append(String(format: "Voltage / current: %.1f V · %.2f A", v, a)) }
            if let r = ratedW { lines.append("Charger rating: \(r) W") }
            if let k = kind { lines.append("Charger type: \(k)") }
            if let n = negotiated { lines.append("Negotiated: \(n)") }
            if !profiles.isEmpty { lines.append("Offered:") }
            lines += profiles.map { "    " + $0 }
        } else {
            lines.append("Charger not connected")
        }
        if let b = batteryW { lines.append(String(format: "Battery: %+.1f W", b)) }
        if let c = percent { lines.append("Charge level: \(c)%" + (charging ? " (charging)" : "")) }
        if let hottest = hottestC {
            let average = cpuC.reduce(0, +) / Double(cpuC.count)
            lines.append(String(format: "CPU temperature: %.0f °C (core average %.0f °C)", hottest, average))
        }
        return lines
    }
}

/// Compact two-line menu bar icon: a tiny label above the value.
/// The CPU temperature is on the left (orange from 85 °C, red from 95 °C).
/// The power on the right is green on charger power, yellow while the battery is being used.
func statusImage(_ caption: String, _ value: String, draining: Bool, cpu: Double?) -> NSImage {
    func text(_ string: String, size: CGFloat, color: NSColor, digits: Bool = false) -> NSAttributedString {
        let font = digits ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
                          : NSFont.systemFont(ofSize: size, weight: .medium)
        return NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    }
    let color = draining ? NSColor.systemYellow : NSColor.systemGreen
    let label = text(caption, size: 7, color: color)
    let number = text(value, size: 11, color: color, digits: true)
    // Sized for the wider caption, so plugging in or out does not shift the neighbors.
    let width = ceil(max(text("POWER IN", size: 7, color: color).size().width, number.size().width))

    var heat: (label: NSAttributedString, number: NSAttributedString)?
    var left: CGFloat = 0, gap: CGFloat = 0
    if let cpu {
        let tint: NSColor = cpu >= 95 ? .systemRed : cpu >= 85 ? .systemOrange : .labelColor
        // Slightly smaller than the power side: the same size in white looks bigger than in green.
        heat = (text("CPU", size: 6.5, color: tint), text(String(format: "%.0f°C", cpu), size: 10, color: tint, digits: true))
        // Room for two digits and the unit; only 100°C and up widens it.
        left = ceil(max(text("88°C", size: 10, color: tint, digits: true).size().width, heat!.number.size().width))
        gap = 7
    }

    let image = NSImage(size: NSSize(width: left + gap + width, height: 22), flipped: false) { _ in
        func column(_ top: NSAttributedString, _ bottom: NSAttributedString, x: CGFloat, width: CGFloat) {
            top.draw(at: NSPoint(x: x + (width - top.size().width) / 2, y: 13))
            bottom.draw(at: NSPoint(x: x + (width - bottom.size().width) / 2, y: 1))
        }
        if let heat { column(heat.label, heat.number, x: 0, width: left) }
        column(label, number, x: left + gap, width: width)
        return true
    }
    image.isTemplate = false
    return image
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private let graph = PowerGraphView()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        item.button?.imagePosition = .imageOnly
        refresh()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func toggleLogin() {
        let app = SMAppService.mainApp
        do {
            if app.status == .enabled { try app.unregister() } else { try app.register() }
        } catch {
            NSLog("Start at Login failed: \(error)")
        }
    }

    @discardableResult
    private func refresh() -> Power? {
        let p = Power.read()
        if let p, let w = p.shownW { graph.add(w, onBattery: !p.connected) }
        let caption = p?.label ?? "POWER IN", value = p?.title ?? "?W"
        item.button?.image = statusImage(caption, value, draining: p?.drainingBattery ?? false, cpu: p?.hottestC)
        let heat = p?.hottestC.map { String(format: "CPU %.0f °C, ", $0) } ?? ""
        item.button?.setAccessibilityLabel("\(heat)\(caption) \(value)")
        return p
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let p = refresh()   // the same reading as the menu bar
        menu.removeAllItems()
        for line in p?.details ?? ["Cannot read battery data"] {
            menu.addItem(withTitle: line, action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        let graphItem = NSMenuItem()
        graphItem.view = graph
        menu.addItem(graphItem)
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
}

// `--print` shows one reading in the terminal, for checking the sensor without the UI.
if CommandLine.arguments.contains("--print") {
    print(Power.read()?.details.joined(separator: "\n") ?? "no battery data")
} else if CommandLine.arguments.contains("--enable-login") {
    // Used by install.sh; the menu item does the same.
    do { try SMAppService.mainApp.register() } catch { print("could not enable: \(error.localizedDescription)") }
    print("start at login: \(SMAppService.mainApp.status == .enabled ? "enabled" : "not enabled")")
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
