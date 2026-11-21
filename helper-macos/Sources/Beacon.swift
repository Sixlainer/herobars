import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Network
import ScreenCaptureKit
import UniformTypeIdentifiers

let headerPattern: [UInt8] = [7, 4, 2, 1, 3, 5, 6, 0]
let dataBytes = 21
let dataBlocks = dataBytes * 8 / 3
let endMarkerBlock = headerPattern.count + dataBlocks
let totalBlocks = endMarkerBlock + 1
let magic: UInt8 = 0xB6

let factionNames = [1: "Alliance", 2: "Horde"]
let classNames = [
    1: "WARRIOR", 2: "PALADIN", 3: "HUNTER", 4: "ROGUE", 5: "PRIEST", 6: "DEATHKNIGHT", 7: "SHAMAN",
    8: "MAGE", 9: "WARLOCK", 10: "MONK", 11: "DRUID", 12: "DEMONHUNTER", 13: "EVOKER",
]

struct Bitmap {
    let width: Int
    let height: Int
    var data: [UInt8]

    @inline(__always) func bits(_ x: Int, _ y: Int) -> UInt8 {
        let i = (y * width + x) * 4
        return (data[i] > 127 ? 4 : 0) | (data[i + 1] > 127 ? 2 : 0) | (data[i + 2] > 127 ? 1 : 0)
    }

    init(width: Int, height: Int, data: [UInt8]) {
        self.width = width
        self.height = height
        self.data = data
    }

    init?(image: CGImage) {
        let w = image.width, h = image.height
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard
                let ctx = CGContext(
                    data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        self.init(width: w, height: h, data: buffer)
    }
}

struct Reading {
    var level = 0
    var xp = 0
    var xpMax = 0
    var xpRested = 0
    var classID = 0
    var faction = 0
    var flags = 0
    var counter = 0
    var money = 0
}

struct Location {
    var x0: Double
    var y: Int
    var blockWidth: Double
}

private struct Run {
    var color: UInt8
    var start: Int
    var length: Int
    var end: Int { start + length }
}

private func runs(in bmp: Bitmap, row y: Int) -> [Run] {
    var raw: [Run] = []
    raw.reserveCapacity(64)
    var current = bmp.bits(0, y)
    var start = 0
    for x in 1..<bmp.width {
        let c = bmp.bits(x, y)
        if c != current {
            raw.append(Run(color: current, start: start, length: x - start))
            current = c
            start = x
        }
    }
    raw.append(Run(color: current, start: start, length: bmp.width - start))

    var merged: [Run] = []
    merged.reserveCapacity(raw.count)
    for (i, run) in raw.enumerated() {
        let isSpeck =
            run.length == 1 && !merged.isEmpty && i + 1 < raw.count
            && (merged[merged.count - 1].length >= 3 || raw[i + 1].length >= 3)
        if isSpeck || (!merged.isEmpty && merged[merged.count - 1].color == run.color) {
            merged[merged.count - 1].length += run.length
        } else {
            merged.append(run)
        }
    }
    return merged
}

func decode(_ bmp: Bitmap, at loc: Location) -> Reading? {
    func blockBits(_ index: Int) -> UInt8? {
        let x = Int(loc.x0 + (Double(index) + 0.5) * loc.blockWidth)
        guard x >= 0, x < bmp.width, loc.y >= 0, loc.y < bmp.height else { return nil }
        return bmp.bits(x, loc.y)
    }

    guard blockBits(endMarkerBlock) == 5 else { return nil }

    var bytes: [Int] = []
    var acc = 0
    var count = 0
    for b in 0..<dataBlocks {
        guard let v = blockBits(headerPattern.count + b) else { return nil }
        acc = (acc << 3) | Int(v)
        count += 3
        while count >= 8 {
            count -= 8
            bytes.append((acc >> count) & 0xFF)
            acc &= (1 << count) - 1
        }
    }
    guard bytes.count == dataBytes, bytes[0] == Int(magic) else { return nil }
    var sum = 0
    for i in 0..<(dataBytes - 1) { sum = (sum * 31 + bytes[i]) % 256 }
    guard sum == bytes[dataBytes - 1] else { return nil }

    func number(_ offset: Int, _ size: Int) -> Int {
        var v = 0
        for i in 0..<size { v = v * 256 + bytes[offset + i] }
        return v
    }

    var r = Reading()
    r.level = number(1, 1)
    r.xp = number(2, 3)
    r.xpMax = number(5, 3)
    r.xpRested = number(8, 3)
    r.classID = number(11, 1)
    r.faction = number(12, 1)
    r.flags = number(13, 1)
    r.counter = number(14, 1)
    r.money = number(15, 4)
    return r
}

private func refine(_ bmp: Bitmap, row y: Int, secondBlockStart: Double, estimate: Double) -> (Location, Reading)? {
    var passing: [(Location, Reading)] = []
    let margin = min(1.0, estimate / 4)
    var width = estimate * 0.85
    while width <= estimate * 1.1 {
        var shift = -2.0
        while shift <= 2.0 {
            let loc = Location(x0: secondBlockStart - width + shift, y: y, blockWidth: width)
            if let reading = decode(bmp, at: loc),
                let left = decode(bmp, at: Location(x0: loc.x0 - margin, y: y, blockWidth: width)),
                let right = decode(bmp, at: Location(x0: loc.x0 + margin, y: y, blockWidth: width)),
                left.counter == reading.counter, right.counter == reading.counter
            {
                passing.append((loc, reading))
            }
            shift += 0.5
        }
        width += 0.01
    }
    return passing.isEmpty ? nil : passing[passing.count / 2]
}

func findBeacon(_ bmp: Bitmap) -> (Location, Reading)? {
    let tail = Array(headerPattern.dropFirst())
    guard bmp.width >= totalBlocks else { return nil }
    for y in stride(from: bmp.height - 1, through: 0, by: -1) {
        let row = runs(in: bmp, row: y)
        guard row.count > tail.count else { continue }
        for i in 0..<(row.count - tail.count) where row[i].color == headerPattern[0] {
            var matches = true
            for k in 0..<tail.count where row[i + 1 + k].color != tail[k] {
                matches = false
                break
            }
            guard matches else { continue }
            let first = row[i + 1], last = row[i + tail.count]
            let blockWidth = Double(last.end - first.start) / Double(tail.count)
            guard blockWidth >= 1.5, Double(row[i].length) >= blockWidth - 1 else { continue }
            let tolerance = max(1.0, blockWidth * 0.35)
            var even = true
            for k in 0..<tail.count where abs(Double(row[i + 1 + k].length) - blockWidth) > tolerance {
                even = false
                break
            }
            guard even else { continue }
            for candidate in [y - Int(blockWidth / 2), y] where candidate >= 0 {
                if let hit = refine(bmp, row: candidate, secondBlockStart: Double(first.start), estimate: blockWidth) {
                    return hit
                }
            }
        }
    }
    return nil
}

final class State: @unchecked Sendable {
    private let lock = NSLock()
    private var reading: Reading?
    private var lastChange = Date.distantPast
    private var status = "starting"
    private var lastRequest = Date.distantPast
    private var serverFailure: String?

    struct Snapshot {
        var status: String
        var reading: Reading?
        var fresh: Bool
        var lastRequest: Date
        var serverFailure: String?
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        let fresh = status == "ok" && reading != nil && Date().timeIntervalSince(lastChange) < 2
        return Snapshot(
            status: status, reading: reading, fresh: fresh, lastRequest: lastRequest, serverFailure: serverFailure)
    }

    func noteRequest() {
        lock.lock()
        defer { lock.unlock() }
        lastRequest = Date()
    }

    func serverFailed(_ reason: String?) {
        lock.lock()
        defer { lock.unlock() }
        serverFailure = reason
    }

    func update(_ r: Reading) {
        lock.lock()
        defer { lock.unlock() }
        if reading?.counter != r.counter { lastChange = Date() }
        reading = r
        status = "ok"
    }

    func fail(_ reason: String) {
        lock.lock()
        defer { lock.unlock() }
        status = reason
    }

    func json() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let r = reading else { return "{\"ok\":false,\"status\":\"\(status)\"}" }
        let age = Int(Date().timeIntervalSince(lastChange) * 1000)
        let fresh = status == "ok" && age < 2000
        let fields: [String] = [
            "\"ok\":\(fresh)",
            "\"status\":\"\(status)\"",
            "\"ageMs\":\(age)",
            "\"level\":\(r.level)",
            "\"xp\":\(r.xp)", "\"xpMax\":\(r.xpMax)", "\"xpRested\":\(r.xpRested)",
            "\"money\":\(r.money)",
            "\"dead\":\(r.flags & 6 != 0)",
            "\"ghost\":\(r.flags & 4 != 0)",
            "\"resting\":\(r.flags & 8 != 0)",
            "\"class\":\"\(classNames[r.classID] ?? "UNKNOWN")\"",
            "\"faction\":\"\(factionNames[r.faction] ?? "unknown")\"",
        ]
        return "{" + fields.joined(separator: ",") + "}"
    }
}

func log(_ message: String) {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
}

func startServer(port: UInt16, state: State) throws -> NWListener {
    let params = NWParameters.tcp
    params.allowLocalEndpointReuse = true
    guard let nwPort = NWEndpoint.Port(rawValue: port) else {
        throw NSError(domain: "BusyBeaconHelper", code: 1, userInfo: [NSLocalizedDescriptionKey: "invalid port"])
    }
    let listener = try NWListener(using: params, on: nwPort)
    let queue = DispatchQueue(label: "http")
    listener.newConnectionHandler = { connection in
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
            state.noteRequest()
            let body = state.json()
            let head =
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\n"
                + "Access-Control-Allow-Origin: *\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            connection.send(
                content: (head + body).data(using: .utf8),
                completion: .contentProcessed { _ in connection.cancel() })
        }
    }
    listener.stateUpdateHandler = { newState in
        switch newState {
        case .failed(let error):
            log("HTTP server stopped: \(error)")
            state.serverFailed(error.localizedDescription)
        case .ready:
            state.serverFailed(nil)
        default:
            break
        }
    }
    listener.start(queue: queue)
    return listener
}

func savePNG(_ image: CGImage, to path: String) {
    guard
        let destination = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

func captureLoop(state: State, appName: String, hz: Double, dumpDirectory: String?) async {
    var dumped = 0
    let pause = UInt64(1_000_000_000 / max(0.5, hz))
    var filter: SCContentFilter?
    var filterTime = Date.distantPast
    var crop: CGRect?
    var cropAllowed = true
    var cropFailures = 0
    var lastStatus = ""

    func report(_ status: String) {
        if status != lastStatus {
            log(status)
            lastStatus = status
        }
    }

    while !Task.isCancelled {
        guard CGPreflightScreenCaptureAccess() else {
            filter = nil
            crop = nil
            state.fail("no_permission")
            report(
                "Screen recording permission is required: "
                    + "System Settings → Privacy & Security → Screen & System Audio Recording.")
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            continue
        }
        do {
            if filter == nil || Date().timeIntervalSince(filterTime) > 5 {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let window = content.windows
                    .filter {
                        ($0.owningApplication?.applicationName ?? "").localizedCaseInsensitiveContains(appName)
                            && $0.frame.width > 300 && $0.frame.height > 200
                    }
                    .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
                guard let window else {
                    filter = nil
                    crop = nil
                    state.fail("window_not_found")
                    report("Game window not found (looking for an app with \"\(appName)\" in its name)")
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    continue
                }
                filter = SCContentFilter(desktopIndependentWindow: window)
                filterTime = Date()
            }
            guard let filter else { continue }

            let scale = Double(filter.pointPixelScale)
            let full = CGRect(origin: .zero, size: filter.contentRect.size)
            let usingCrop = cropAllowed && crop != nil
            let rect = usingCrop ? crop! : full

            let config = SCStreamConfiguration()
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            config.captureResolution = .best
            config.colorSpaceName = CGColorSpace.sRGB
            if usingCrop { config.sourceRect = rect }
            config.width = max(1, Int((rect.width * scale).rounded()))
            config.height = max(1, Int((rect.height * scale).rounded()))

            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            if let bmp = Bitmap(image: image), let (loc, reading) = findBeacon(bmp) {
                state.update(reading)
                report("Beacon found, block \(String(format: "%.1f", loc.blockWidth)) px")
                if usingCrop {
                    cropFailures = 0
                } else if cropAllowed {
                    let margin = 8.0
                    let x = (loc.x0 / scale - margin).rounded(.down)
                    let y = (Double(loc.y) / scale - margin).rounded(.down)
                    let w = (Double(totalBlocks) * loc.blockWidth / scale + 2 * margin).rounded(.up)
                    let h = (loc.blockWidth / scale + 2 * margin).rounded(.up)
                    let wanted = CGRect(x: x, y: y, width: w, height: h).intersection(full)
                    crop = wanted.isEmpty ? nil : wanted
                }
            } else if usingCrop {
                crop = nil
                cropFailures += 1
                if cropFailures >= 3 {
                    cropAllowed = false
                    report("Cropped capture did not work, capturing the whole window")
                }
                continue
            } else {
                state.fail("beacon_not_found")
                report("Beacon not found in the window capture")
                if let dumpDirectory, dumped < 12 {
                    dumped += 1
                    let stamp = Int(Date().timeIntervalSince1970 * 10)
                    savePNG(image, to: "\(dumpDirectory)/miss-\(stamp).png")
                }
            }
        } catch {
            filter = nil
            crop = nil
            state.fail("capture_failed")
            report("Could not capture the window: \(error.localizedDescription)")
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            continue
        }
        try? await Task.sleep(nanoseconds: pause)
    }
}

func loadImage(_ path: String) -> Bitmap? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return Bitmap(image: image)
}

func selfTest() -> Bool {
    var allPassed = true
    let cases: [(Int, Int, Int, UInt8?)] = [
        (4, 2560, 1600, nil), (2, 1280, 800, nil), (6, 3456, 2234, nil), (4, 2560, 1600, 255), (4, 2560, 1600, 0),
    ]
    for (blockWidth, width, height, background) in cases {
        var data = [UInt8](repeating: background ?? 0, count: width * height * 4)
        if background == nil {
            var seed: UInt32 = 12345
            for i in 0..<data.count {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                data[i] = UInt8(truncatingIfNeeded: seed >> 16)
            }
        }

        var bytes = [Int](repeating: 0, count: dataBytes)
        func put(_ offset: Int, _ size: Int, _ value: Int) {
            var v = value
            for i in stride(from: size - 1, through: 0, by: -1) {
                bytes[offset + i] = v % 256
                v /= 256
            }
        }
        bytes[0] = Int(magic)
        put(1, 1, 29); put(2, 3, 29238); put(5, 3, 44300); put(8, 3, 5144)
        put(11, 1, 8); put(12, 1, 1)
        bytes[13] = 8; bytes[14] = 77
        put(15, 4, 213804)
        var sum = 0
        for i in 0..<(dataBytes - 1) { sum = (sum * 31 + bytes[i]) % 256 }
        bytes[dataBytes - 1] = sum

        var blocks = headerPattern
        for b in 0..<dataBlocks {
            let base = (b / 8) * 3
            let word = bytes[base] << 16 | bytes[base + 1] << 8 | bytes[base + 2]
            blocks.append(UInt8((word >> (21 - (b % 8) * 3)) & 7))
        }

        let left = width - totalBlocks * blockWidth
        let top = height - blockWidth
        func fill(_ x: Int, _ bits: UInt8) {
            for y in top..<height {
                let i = (y * width + x) * 4
                data[i] = bits & 4 != 0 ? 255 : 0
                data[i + 1] = bits & 2 != 0 ? 255 : 0
                data[i + 2] = bits & 1 != 0 ? 255 : 0
                data[i + 3] = 255
            }
        }
        for (index, bits) in blocks.enumerated() {
            for dx in 0..<blockWidth { fill(left + index * blockWidth + dx, bits) }
        }
        for dx in 0..<blockWidth { fill(left + endMarkerBlock * blockWidth + dx, 5) }

        let bmp = Bitmap(width: width, height: height, data: data)
        let started = Date()
        let found = findBeacon(bmp)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        if let (loc, r) = found,
            r.level == 29, r.xp == 29238, r.xpMax == 44300, r.xpRested == 5144,
            r.classID == 8, r.faction == 1, r.flags == 8, r.counter == 77, r.money == 213804
        {
            print("OK    block \(blockWidth) px, \(width)x\(height), background \(background.map(String.init) ?? "noise"): found at x=\(Int(loc.x0)) y=\(loc.y), search \(ms) ms")
        } else {
            print("FAIL  block \(blockWidth) px, \(width)x\(height), background \(background.map(String.init) ?? "noise"): \(String(describing: found))")
            allPassed = false
        }
    }
    return allPassed
}
