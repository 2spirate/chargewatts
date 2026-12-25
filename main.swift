import AppKit
import IOKit.ps
import ServiceManagement

/// Une lecture instantanée du contrôleur de batterie.
struct Reading {
    var percent = 0, plugged = false, charging = false, full = false
    var battery = 0.0            // W, positif = charge, négatif = décharge
    var input: Double?           // W réellement tirés du chargeur
    var load: Double?            // W consommés par le Mac
    var adapterMax: Int?
    var adapterVolts: Double?
    var minutes: Int?
    var health: Int?             // capacité actuelle / capacité d'origine, en %
    var cycles: Int?
    var celsius: Double?
    var estimated = false        // autonomie calculée par nous, pas par macOS

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func prop(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        // int64Value : le courant de décharge est parfois exposé comme un entier non signé.
        func num(_ v: Any?) -> Int? { (v as? NSNumber).map { Int($0.int64Value) } }

        percent = num(prop("CurrentCapacity")) ?? 0
        plugged = prop("ExternalConnected") as? Bool ?? false
        charging = prop("IsCharging") as? Bool ?? false
        full = prop("FullyCharged") as? Bool ?? false
        let mA = num(prop("InstantAmperage")) ?? num(prop("Amperage")) ?? 0
        battery = Double(mA) * Double(num(prop("Voltage")) ?? 0) / 1_000_000

        if let t = prop("PowerTelemetryData") as? [String: Any] {
            input = num(t["SystemPowerIn"]).map { Double($0) / 1000 }
            load = num(t["SystemLoad"]).map { Double($0) / 1000 }
        }
        if plugged, let a = prop("AdapterDetails") as? [String: Any] {
            adapterMax = num(a["Watts"])
            adapterVolts = num(a["AdapterVoltage"]).map { Double($0) / 1000 }
        }
        // Mesures en direct ; les valeurs du registre ci-dessus ne servent que de secours.
        let steadyLoad = load ?? 0   // rafraîchi chaque minute : évite que l'autonomie saute à chaque pic
        let smc = SMC.shared
        if let w = smc.value("PSTR"), w > 0 { load = w }
        if let w = smc.value("PDTR") { input = max(w, 0) }
        if let a = smc.value("B0AC"), let v = smc.value("B0AV"), a != 0 { battery = a * v / 1_000_000 }
        if charging, battery < 0.1, let input, let load { battery = max(input - load, 0) }

        if let m = num(prop("TimeRemaining")), m > 0, m < 65535, plugged == charging { minutes = m }
        if !charging, minutes == nil, case let w = steadyLoad > 0.5 ? steadyLoad : load ?? 0, w > 0.5,
           let mAh = num(prop("AppleRawCurrentCapacity")), let mV = num(prop("Voltage")) {
            // mAh réellement restants, donc usure comprise. La tension baisse en se déchargeant :
            // au-delà de 3,85 V par cellule, on compte la tension nominale pour ne pas surestimer.
            let volts = Double(mV) / 1000
            let wh = Double(mAh) / 1000 * min(volts, (volts / 4).rounded() * 3.85)
            minutes = Int(wh / w * 60 / 5) * 5
            estimated = true
        }
        if let now = num(prop("NominalChargeCapacity")), let design = num(prop("DesignCapacity")), design > 0 {
            health = min(100, Int((Double(now) / Double(design) * 100).rounded()))
        }
        cycles = num(prop("CycleCount"))
        celsius = num(prop("Temperature")).map { Double($0) / 100 }
    }

    var headline: String {
        if charging { return "Charge à \(watts(max(battery, 0)))" }
        if !plugged { return "Sur batterie" }
        return full ? "Batterie chargée" : "Branché, sans charge"
    }

    /// Puissance de charge, ou consommation quand la batterie ne charge pas.
    var shortPower: String { String(format: "%.0f W", charging ? battery : load ?? abs(battery)) }

    var rows: [(String, String)] {
        var r = [("Batterie", "\(percent) %")]
        if plugged {
            if let input { r.append(("Reçu du chargeur", watts(input))) }
            if let load { r.append(("Consommé par le Mac", watts(load))) }
            if let adapterMax {
                let v = adapterVolts.map { String(format: " (%.0f V)", $0) } ?? ""
                r.append(("Chargeur, maximum", "\(adapterMax) W\(v)"))
            }
            if battery < -0.5 { r.append(("Puisé dans la batterie", watts(-battery))) }
        } else {
            r.append(("Consommation", watts(load ?? abs(battery))))
        }
        if let minutes {
            let t = String(format: "%d h %02d", minutes / 60, minutes % 60)
            r.append((charging ? "Pleine dans" : plugged ? "Autonomie si débranché" : "Autonomie", (estimated ? "≈ " : "") + t))
        }
        if let health { r.append(("Santé", "\(health) %" + (cycles.map { " · \($0) cycles" } ?? ""))) }
        if let celsius { r.append(("Température", String(format: "%.0f °C", celsius))) }
        return r
    }

    var symbol: String {
        if plugged { return "battery.100percent.bolt" }
        switch percent {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

func watts(_ w: Double, decimals: Int = 1) -> String {
    String(format: "%.\(decimals)f W", locale: Locale(identifier: "fr_FR"), w)
}

/// Les apps qui consomment le plus, puis tout ce qui n'est pas attribuable à une app.
func appRows(_ apps: [(name: String, watts: Double)]?, load: Double?) -> [(String, String)] {
    guard let apps else { return [("Mesure en cours…", "")] }
    let top = apps.prefix(8).filter { $0.watts >= 0.005 }
    var r = top.map { ($0.name, watts($0.watts, decimals: 2)) }
    let total = apps.reduce(0) { $0 + $1.watts }
    let others = total - top.reduce(0) { $0 + $1.watts }
    if others >= 0.005 { r.append(("Autres apps", watts(others, decimals: 2))) }
    if let load { r.append(("Écran, système et reste", watts(max(load - total, 0), decimals: 2))) }
    return r
}

/// Ce qui accompagne l'icône dans la barre des menus.
enum BarText: Int, CaseIterable {
    case percent = 0, watts = 1, both = 3, none = 2
    var title: String {
        switch self {
        case .percent: return "Pourcentage"
        case .watts: return "Puissance"
        case .both: return "Pourcentage et puissance"
        case .none: return "Icône seule"
        }
    }
    static var current: BarText {
        get { BarText(rawValue: UserDefaults.standard.integer(forKey: "barText")) ?? .percent }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "barText") }
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    let info = NSMenuItem()
    let login = NSMenuItem(title: "Ouvrir au démarrage", action: #selector(toggleLogin), keyEquivalent: "")
    let appleIcon = NSMenuItem(title: "Afficher l'icône batterie d'Apple", action: #selector(toggleAppleIcon), keyEquivalent: "")
    let barMenu = NSMenu()
    let energy = AppEnergy()
    var timer: Timer?       // actif menu ouvert
    var barTimer: Timer?    // actif seulement si la puissance est affichée dans la barre

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        login.target = self
        appleIcon.target = self
        for t in BarText.allCases {
            let i = NSMenuItem(title: t.title, action: #selector(chooseBarText(_:)), keyEquivalent: "")
            i.target = self
            i.tag = t.rawValue
            barMenu.addItem(i)
        }
        let bar = NSMenuItem(title: "Dans la barre des menus", action: nil, keyEquivalent: "")
        bar.submenu = barMenu
        menu.addItem(info)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Réglages Batterie…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(bar)
        menu.addItem(appleIcon)
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quitter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        status.menu = menu

        // macOS nous prévient des changements : pas besoin de minuteur en mode pourcentage.
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue().refresh()
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        }
        applyBarText()
    }

    func refresh() {
        guard let r = Reading() else {
            status.button?.title = "—"
            status.button?.toolTip = "Aucune batterie détectée"
            return
        }
        status.button?.image = NSImage(systemSymbolName: r.symbol, accessibilityDescription: "\(r.headline), \(r.percent) %")
        switch BarText.current {
        case .percent: status.button?.title = "\(r.percent) %"
        case .watts: status.button?.title = r.shortPower
        case .both: status.button?.title = "\(r.percent) % · \(r.shortPower)"
        case .none: status.button?.title = ""
        }
        status.button?.imagePosition = BarText.current == .none ? .imageOnly : .imageTrailing
        if timer != nil || info.view == nil { info.view = panel(r, apps: appRows(timer == nil ? nil : energy.sample(), load: r.load)) }
    }

    func panel(_ r: Reading, apps: [(String, String)]) -> NSView {
        func label(_ s: String, _ font: NSFont, _ color: NSColor = .labelColor) -> NSTextField {
            let l = NSTextField(labelWithString: s)
            l.font = font
            l.textColor = color
            return l
        }
        let title = label(r.headline, .systemFont(ofSize: 17, weight: .semibold))
        func table(_ rows: [(String, String)]) -> NSGridView {
            let grid = NSGridView(views: rows.map { row in
                let name = label(row.0, .menuFont(ofSize: 0), .secondaryLabelColor)
                name.lineBreakMode = .byTruncatingTail
                name.widthAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
                return [name, label(row.1, .monospacedDigitSystemFont(ofSize: 13, weight: .regular))]
            })
            grid.rowSpacing = 4
            grid.columnSpacing = 24
            grid.column(at: 1).xPlacement = .trailing
            return grid
        }
        let tables = [table(r.rows), table(apps)]
        let stack = NSStackView(views: [title, tables[0], label("Processeur, par app", .systemFont(ofSize: 13, weight: .semibold)), tables[1]])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 8, right: 14)
        stack.setCustomSpacing(14, after: tables[0])
        for t in tables { t.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -14).isActive = true }
        stack.frame.size = stack.fittingSize
        return stack
    }

    func menuWillOpen(_ m: NSMenu) {
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        appleIcon.state = AppleIcon.hidden ? .off : .on
        timer?.invalidate()
        energy.reset()
        // Premier relevé après une seconde, pour afficher vite la consommation des apps.
        let t = Timer(fire: Date() + 1, interval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    func menuDidClose(_ m: NSMenu) {
        timer?.invalidate()
        timer = nil
    }

    func applyBarText() {
        let mode = BarText.current
        barMenu.items.forEach { $0.state = $0.tag == mode.rawValue ? .on : .off }
        barTimer?.invalidate()
        barTimer = nil
        if mode == .watts || mode == .both {
            barTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
            barTimer?.tolerance = 1
        }
        refresh()
    }

    @objc func chooseBarText(_ item: NSMenuItem) {
        BarText.current = BarText(rawValue: item.tag) ?? .percent
        applyBarText()
    }

    @objc func toggleAppleIcon() { AppleIcon.hidden.toggle() }

    @objc func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
    }

    @objc func toggleLogin() {
        do {
            let s = SMAppService.mainApp
            if s.status == .enabled { try s.unregister() } else { try s.register() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

if CommandLine.arguments.contains("--print") {
    guard let r = Reading() else { print("Aucune batterie détectée"); exit(1) }
    print(r.headline)
    let energy = AppEnergy()
    _ = energy.sample()
    sleep(2)
    (r.rows + appRows(energy.sample(), load: Reading()?.load)).forEach { print("\($0.0) : \($0.1)") }
    exit(0)
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
