import AppKit
import Foundation

enum AddonState: Equatable {
    case gameNotFound
    case notInstalled
    case differs
    case installed
}

enum Game {
    static let bundleIdentifier = "com.blizzard.worldofwarcraft"
    static let defaultRoot = URL(fileURLWithPath: "/Applications/World of Warcraft", isDirectory: true)
    private static let rootKey = "gameRoot"

    static func running(named name: String) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == bundleIdentifier
                || ($0.localizedName ?? "").localizedCaseInsensitiveContains(name)
                || ($0.executableURL?.lastPathComponent ?? "").localizedCaseInsensitiveContains(name)
        }
    }

    static func editions(in root: URL) -> [URL] {
        let entries =
            (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return
            entries
            .filter {
                let name = $0.lastPathComponent
                let isDirectory = (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                return isDirectory && name.count > 2 && name.hasPrefix("_") && name.hasSuffix("_")
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func isRoot(_ url: URL) -> Bool { !editions(in: url).isEmpty }

    static func root(runningAs name: String) -> URL? {
        if let saved = UserDefaults.standard.string(forKey: rootKey) {
            let url = URL(fileURLWithPath: saved, isDirectory: true)
            if isRoot(url) { return url }
        }
        if let bundle = running(named: name)?.bundleURL {
            let url = bundle.deletingLastPathComponent().deletingLastPathComponent()
            if isRoot(url) { return url }
        }
        return isRoot(defaultRoot) ? defaultRoot : nil
    }

    static func remember(root: URL) {
        UserDefaults.standard.set(root.path, forKey: rootKey)
    }

    static func rootContaining(_ url: URL) -> URL? {
        var candidate = url
        for _ in 0..<4 {
            if isRoot(candidate) { return candidate }
            candidate = candidate.deletingLastPathComponent()
        }
        return nil
    }
}

enum Addon {
    static let name = "BusyBeacon"

    static var bundled: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent(name, isDirectory: true),
            FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return url
    }

    static func folder(in edition: URL) -> URL {
        edition.appendingPathComponent("Interface/AddOns/\(name)", isDirectory: true)
    }

    private static func files(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
    }

    private static func same(_ a: URL, _ b: URL) -> Bool {
        let names = files(in: a)
        guard !names.isEmpty, names == files(in: b) else { return false }
        return names.allSatisfy {
            FileManager.default.contentsEqual(
                atPath: a.appendingPathComponent($0).path, andPath: b.appendingPathComponent($0).path)
        }
    }

    static func state(root: URL?) -> AddonState {
        guard let root, let bundled else { return .gameNotFound }
        let editions = Game.editions(in: root)
        guard !editions.isEmpty else { return .gameNotFound }

        var result = AddonState.installed
        for edition in editions {
            let installed = folder(in: edition)
            if !FileManager.default.fileExists(atPath: installed.path) { return .notInstalled }
            if !same(installed, bundled) { result = .differs }
        }
        return result
    }

    static func install(root: URL) throws -> [String] {
        guard let bundled else {
            throw NSError(
                domain: "HeroBars", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The addon is missing from the app."])
        }
        let manager = FileManager.default
        var done: [String] = []
        for edition in Game.editions(in: root) {
            let target = folder(in: edition)
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
            try manager.copyItem(at: bundled, to: target)
            done.append(edition.lastPathComponent)
        }
        return done
    }
}
