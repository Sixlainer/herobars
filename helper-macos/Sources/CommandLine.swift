import AppKit
import CoreGraphics
import Foundation

@main
struct BusyBeaconHelper {
    static func main() async {
        _ = NSApplication.shared

        var port: UInt16 = 8787
        var appName = "Wow"
        var hz = 4.0
        var dumpDirectory: String?
        var args = Array(CommandLine.arguments.dropFirst())
        while !args.isEmpty {
            let arg = args.removeFirst()
            switch arg {
            case "--selftest":
                exit(selfTest() ? 0 : 1)
            case "--image":
                guard let path = args.first, let bmp = loadImage(path) else {
                    log("Could not open the image")
                    exit(1)
                }
                let state = State()
                if let (loc, reading) = findBeacon(bmp) {
                    state.update(reading)
                    log("Beacon: x=\(Int(loc.x0)) y=\(loc.y), block \(String(format: "%.2f", loc.blockWidth)) px")
                } else {
                    state.fail("beacon_not_found")
                }
                print(state.json())
                exit(0)
            case "--port":
                if let value = args.first, let number = UInt16(value) { port = number; args.removeFirst() }
            case "--app":
                if let value = args.first { appName = value; args.removeFirst() }
            case "--dump-misses":
                if let value = args.first { dumpDirectory = value; args.removeFirst() }
            case "--hz":
                if let value = args.first, let number = Double(value) { hz = number; args.removeFirst() }
            default:
                log("Unknown option: \(arg)")
                exit(2)
            }
        }

        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }

        let state = State()
        do {
            let listener = try startServer(port: port, state: state)
            log("Serving JSON on http://0.0.0.0:\(port)/")
            await captureLoop(state: state, appName: appName, hz: hz, dumpDirectory: dumpDirectory)
            listener.cancel()
        } catch {
            log("Could not start the HTTP server on port \(port): \(error.localizedDescription)")
            exit(1)
        }
    }
}
