import AppKit
import IOKit
import ServiceManagement

let smc = SMC()

/// One read-only snapshot. Power values come from the SMC (live); the battery
/// registry, which macOS refreshes only about once a minute, gives the rest.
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
        // Amperage is signed, but the registry may expose it as an unsigned 64-bit value.
        if let mv = prop("Voltage") as? NSNumber, let ma = prop("Amperage") as? NSNumber {
            p.batteryW = mv.doubleValue * Double(ma.int64Value) / 1e6
        }
        guard p.connected else {
            // On battery, everything the Mac draws comes out of the battery.
            if let w = p.systemW { p.batteryW = -w }
            return p
        }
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
        return lines
    }
}

/// Compact two-line menu bar icon: a tiny label above the value.
/// Green while on charger power, yellow while the battery is being used.
func statusImage(_ caption: String, _ value: String, draining: Bool) -> NSImage {
    let color = draining ? NSColor.systemYellow : NSColor.systemGreen
    let captionStyle: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 7, weight: .medium), .foregroundColor: color]
    let label = NSAttributedString(string: caption, attributes: captionStyle)
    let number = NSAttributedString(string: value, attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: color])
    // Sized for the wider caption, so plugging in or out does not shift the neighbors.
    let widest = NSAttributedString(string: "POWER IN", attributes: captionStyle).size().width
    let width = ceil(max(widest, number.size().width))
    let image = NSImage(size: NSSize(width: width, height: 22), flipped: false) { _ in
        label.draw(at: NSPoint(x: (width - label.size().width) / 2, y: 13))
        number.draw(at: NSPoint(x: (width - number.size().width) / 2, y: 1))
        return true
    }
    image.isTemplate = false
    return image
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private let graph = PowerGraphView()
    private var lastConnected: Bool?
    private var changedAt = Date.distantPast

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
        var p = Power.read()
        // The registry battery value is up to a minute old, so right after plugging in
        // it still holds the discharge from before. Ignore it until it has refreshed.
        // The first reading after launch is not a change.
        if let q = p, q.connected != lastConnected {
            if lastConnected != nil { changedAt = Date() }
            lastConnected = q.connected
        }
        if p?.connected == true, Date().timeIntervalSince(changedAt) < 70 { p?.batteryW = nil }
        if let p, let w = p.shownW { graph.add(w, onBattery: !p.connected) }
        let caption = p?.label ?? "POWER IN", value = p?.title ?? "?W"
        item.button?.image = statusImage(caption, value, draining: p?.drainingBattery ?? false)
        item.button?.setAccessibilityLabel("\(caption) \(value)")
        return p
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let p = refresh()   // the same filtered reading as the menu bar, not a second raw one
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
