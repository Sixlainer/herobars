import AppKit
import Darwin
import Network
import ServiceManagement
import SwiftUI

final class Companion: ObservableObject {
    let state = State()
    let bars = BarLink()
    let port: UInt16
    let gameName: String
    private var listener: NWListener?
    private var timer: Timer?

    @Published var permission = false
    @Published var gameRunning = false
    @Published var status = "starting"
    @Published var fresh = false
    @Published var character = ""
    @Published var barAsking = false
    @Published var bar = BarStatus.notFound
    @Published var serverFailure: String?
    @Published var addon = AddonState.gameNotFound
    @Published var addonNote = ""
    @Published var address: String?
    @Published var opensAtLogin = false
    @Published var copied = false

    init() {
        let savedPort = UserDefaults.standard.integer(forKey: "port")
        port = savedPort > 0 && savedPort < 65536 ? UInt16(savedPort) : 8787
        gameName = UserDefaults.standard.string(forKey: "game") ?? "Wow"
    }

    func start() {
        do {
            listener = try startServer(port: port, state: state)
        } catch {
            state.serverFailed(error.localizedDescription)
        }
        let state = self.state, gameName = self.gameName
        Task.detached { await captureLoop(state: state, appName: gameName, hz: 4, dumpDirectory: nil) }

        bars.start()
        let bars = self.bars, port = self.port
        Task.detached { [weak self] in
            while true {
                let status = await bars.sync(address: localAddress().map { "http://\($0):\(port)/" })
                await MainActor.run { [weak self] in self?.bar = status }
                try? await Task.sleep(nanoseconds: status == .linked ? 10_000_000_000 : 3_000_000_000)
            }
        }

        refresh()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    var needsAttention: Bool { !permission || addon != .installed || serverFailure != nil }

    func refresh() {
        let snapshot = state.snapshot()
        permission = CGPreflightScreenCaptureAccess()
        gameRunning = Game.running(named: gameName) != nil
        status = snapshot.status
        fresh = snapshot.fresh
        character = snapshot.reading.map(describe) ?? ""
        barAsking = Date().timeIntervalSince(snapshot.lastRequest) < 5
        serverFailure = snapshot.serverFailure
        addon = Addon.state(root: Game.root(runningAs: gameName))
        address = localAddress().map { "http://\($0):\(port)/" }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func describe(_ reading: Reading) -> String {
        let classes = ["DEATHKNIGHT": "Death Knight", "DEMONHUNTER": "Demon Hunter"]
        let token = classNames[reading.classID] ?? ""
        let name = classes[token] ?? token.capitalized
        let faction = factionNames[reading.faction] ?? ""
        return ["Level \(reading.level)", name, faction].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    func askPermission() {
        CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func installAddon() {
        guard let root = Game.root(runningAs: gameName) ?? chooseGameFolder() else { return }
        do {
            let editions = try Addon.install(root: root)
            addonNote =
                gameRunning
                ? "Installed. Type /reload in the game's chat to load it."
                : "Installed into \(editions.joined(separator: ", ")). Enable BusyBeacon in the addon list."
        } catch {
            addonNote = "Could not install: \(error.localizedDescription)"
        }
        refresh()
    }

    @discardableResult
    func chooseGameFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose the World of Warcraft folder"
        panel.message = "Choose the World of Warcraft folder, the one that holds _retail_ or _classic_."
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let chosen = panel.url else { return nil }
        guard let root = Game.rootContaining(chosen) else {
            addonNote = "That is not a World of Warcraft folder."
            return nil
        }
        Game.remember(root: root)
        addonNote = ""
        refresh()
        return root
    }

    func useThisMac() {
        bars.useThisMac()
    }

    func copyAddress() {
        guard let address else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.copied = false }
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log("Could not change the login item: \(error.localizedDescription)")
        }
        refresh()
    }

    func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}

func localAddress() -> String? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return nil }
    defer { freeifaddrs(list) }

    var found: [(name: String, address: String)] = []
    var cursor: UnsafeMutablePointer<ifaddrs>? = first
    while let entry = cursor {
        defer { cursor = entry.pointee.ifa_next }
        let flags = Int32(entry.pointee.ifa_flags)
        guard let raw = entry.pointee.ifa_addr, raw.pointee.sa_family == UInt8(AF_INET),
            flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0
        else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard
            getnameinfo(raw, socklen_t(raw.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
        else { continue }
        let address = String(cString: host)
        if !address.hasPrefix("169.254.") { found.append((String(cString: entry.pointee.ifa_name), address)) }
    }
    return (found.first { $0.name.hasPrefix("en") } ?? found.first)?.address
}

enum Light {
    case good, attention, idle

    var color: Color {
        switch self {
        case .good: return .green
        case .attention: return .orange
        case .idle: return Color.secondary.opacity(0.5)
        }
    }
}

struct StatusRow<Trailing: View>: View {
    let light: Light
    let title: String
    let detail: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Circle()
                .fill(light.color)
                .frame(width: 8, height: 8)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing().controlSize(.small)
        }
    }
}

extension StatusRow where Trailing == EmptyView {
    init(light: Light, title: String, detail: String) {
        self.init(light: light, title: title, detail: detail) { EmptyView() }
    }
}

struct PanelView: View {
    @ObservedObject var model: Companion

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Hero Bars").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(version).font(.system(size: 11)).foregroundStyle(.tertiary)
            }

            permissionRow
            addonRow
            gameRow
            stripRow
            barRow

            Divider()
            addressBlock
            Divider()

            HStack {
                Toggle(
                    "Open at login",
                    isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) })
                )
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    @ViewBuilder private var permissionRow: some View {
        if model.permission {
            StatusRow(light: .good, title: "Screen Recording", detail: "Allowed")
        } else {
            StatusRow(
                light: .attention, title: "Screen Recording",
                detail: "Needed to read the strip from the game window. After allowing it, reopen the app."
            ) {
                VStack(alignment: .trailing, spacing: 4) {
                    Button("Allow…") { model.askPermission() }
                    Button("Reopen") { model.relaunch() }
                }
            }
        }
    }

    @ViewBuilder private var addonRow: some View {
        let note = model.addonNote
        switch model.addon {
        case .gameNotFound:
            StatusRow(
                light: .attention, title: "Addon",
                detail: note.isEmpty ? "World of Warcraft was not found on this Mac." : note
            ) {
                Button("Find Game…") { model.chooseGameFolder() }
            }
        case .notInstalled:
            StatusRow(light: .attention, title: "Addon", detail: note.isEmpty ? "BusyBeacon is not installed." : note) {
                Button("Install") { model.installAddon() }
            }
        case .differs:
            StatusRow(
                light: .attention, title: "Addon",
                detail: note.isEmpty ? "The installed BusyBeacon is a different version." : note
            ) {
                Button("Update") { model.installAddon() }
            }
        case .installed:
            StatusRow(light: .good, title: "Addon", detail: note.isEmpty ? "BusyBeacon is installed." : note) {
                Button("Reinstall") { model.installAddon() }
            }
        }
    }

    private var gameRow: some View {
        model.gameRunning
            ? StatusRow(light: .good, title: "Game", detail: "Running")
            : StatusRow(light: .idle, title: "Game", detail: "Not running")
    }

    private var stripRow: some View {
        if !model.permission {
            return StatusRow(light: .idle, title: "Character", detail: "Waiting for Screen Recording.")
        }
        if !model.gameRunning {
            return StatusRow(light: .idle, title: "Character", detail: "Start the game.")
        }
        if model.fresh {
            return StatusRow(light: .good, title: "Character", detail: model.character)
        }
        switch model.status {
        case "ok":
            return StatusRow(
                light: .attention, title: "Character",
                detail: "The game has stopped drawing. Bring its window back on screen.")
        case "beacon_not_found":
            return StatusRow(
                light: .attention, title: "Character",
                detail: "The strip is not visible. Enable BusyBeacon in the addon list, enter the world "
                    + "and keep the bottom right corner of the game window uncovered.")
        case "capture_failed":
            return StatusRow(light: .attention, title: "Character", detail: "Could not capture the game window.")
        default:
            return StatusRow(light: .idle, title: "Character", detail: "Looking for the game window…")
        }
    }

    @ViewBuilder private var barRow: some View {
        if let failure = model.serverFailure {
            StatusRow(
                light: .attention, title: "BUSY Bar",
                detail: "Port \(String(model.port)) is not available: \(failure)")
        } else if model.barAsking {
            StatusRow(light: .good, title: "BUSY Bar", detail: "Connected")
        } else {
            switch model.bar {
            case .linked:
                StatusRow(light: .idle, title: "BUSY Bar", detail: "Found and set up. Open Hero Bars on it.")
            case .appMissing:
                StatusRow(
                    light: .attention, title: "BUSY Bar",
                    detail: "Found, but Hero Bars is not installed on it. Install it from the Apps Catalog.")
            case .elsewhere(let other):
                StatusRow(
                    light: .attention, title: "BUSY Bar",
                    detail: other.isEmpty ? "Found, but not set up yet." : "Found, but it is set to ask \(other)."
                ) {
                    Button("Use This Mac") { model.useThisMac() }
                }
            case .locked:
                StatusRow(
                    light: .attention, title: "BUSY Bar",
                    detail: "Found, but its HTTP API is protected by a password. Enter the address below "
                        + "in the Hero Bars settings in the BUSY app.")
            case .notFound:
                StatusRow(
                    light: .idle, title: "BUSY Bar",
                    detail: "Not found on this network. It has to be on the same Wi-Fi as this Mac.")
            }
        }
    }

    private var addressBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("This Mac's address. The BUSY Bar gets it automatically.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack {
                Text(model.address ?? "No network")
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                Spacer()
                Button(model.copied ? "Copied" : "Copy") { model.copyAddress() }
                    .controlSize(.small)
                    .disabled(model.address == nil)
            }
        }
    }
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Companion()
    private var item: NSStatusItem!
    private var panel: Panel!
    private var hosting: NSHostingView<PanelView>!
    private var watcher: Timer?
    private var outsideClicks: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = barsImage()
        item.button?.toolTip = "Hero Bars"
        item.button?.target = self
        item.button?.action = #selector(toggle)

        hosting = NSHostingView(rootView: PanelView(model: model))
        let backdrop = NSVisualEffectView()
        backdrop.material = .popover
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 12
        backdrop.layer?.masksToBounds = true
        hosting.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: backdrop.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
        ])

        panel = Panel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 300),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.contentView = backdrop
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.panel.orderOut(nil)
        }

        model.start()

        let watcher = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.item.button?.appearsDisabled = !self.model.fresh
            if self.panel.isVisible { self.place() }
        }
        RunLoop.main.add(watcher, forMode: .common)
        self.watcher = watcher

        let firstRun = !UserDefaults.standard.bool(forKey: "opened")
        UserDefaults.standard.set(true, forKey: "opened")
        if firstRun || model.needsAttention {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.show() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    @objc private func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { show() }
    }

    private func show() {
        model.refresh()
        place()
        panel.makeKeyAndOrderFront(nil)
    }

    private func place() {
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        guard let anchor = item.button?.window, let screen = anchor.screen ?? NSScreen.main else {
            panel.setContentSize(size)
            panel.center()
            return
        }
        let visible = screen.visibleFrame
        var x = anchor.frame.midX - size.width / 2
        x = max(visible.minX + 8, min(x, visible.maxX - size.width - 8))
        let top = min(anchor.frame.minY, visible.maxY) - 6
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    private func barsImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            for (index, width) in [13.0, 8.0, 11.0].enumerated() {
                let rect = NSRect(x: 2.5, y: 12.0 - Double(index) * 4.5, width: width, height: 2.5)
                NSBezierPath(roundedRect: rect, xRadius: 1.25, yRadius: 1.25).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

@main
enum HeroBarsApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
