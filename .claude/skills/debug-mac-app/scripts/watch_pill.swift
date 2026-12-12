// Watches the maintainer's running Wao without touching it. On each "Recording from" log line it records the
// pill window's state (on screen, position, alpha), the pointer and the front app, and crops a screenshot.
// Build and run:  swiftc -o /tmp/watch_pill watch_pill.swift && /tmp/watch_pill <out-dir> <wao-pid>
import AppKit

_ = NSApplication.shared  // CG window calls crash with CGS_REQUIRE_INIT without it.
let dir = CommandLine.arguments[1]
let pid = Int(CommandLine.arguments[2])!

/// The pill is Wao's only window at the status-bar level (25).
func pill() -> (on: Bool, x: Int, y: Int, alpha: Double)? {
    let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
    guard let w = list.first(where: {
        ($0[kCGWindowOwnerPID as String] as? Int) == pid && ($0[kCGWindowLayer as String] as? Int) == 25
    }) else { return nil }
    let b = w[kCGWindowBounds as String] as! [String: Any]
    return ((w[kCGWindowIsOnscreen as String] as? Bool) ?? false, b["X"] as! Int, b["Y"] as! Int,
            w[kCGWindowAlpha as String] as? Double ?? -1)
}

let fmt = DateFormatter()
fmt.dateFormat = "HH:mm:ss.SSS"
func say(_ s: String) { print(fmt.string(from: Date()), s); fflush(stdout) }

var n = 0
let log = Process()
log.executableURL = URL(fileURLWithPath: "/usr/bin/log")
log.arguments = ["stream", "--style", "compact", "--predicate",
                 "processID == \(pid) AND subsystem == \"com.peerasak.wao.mac\""]
let pipe = Pipe()
log.standardOutput = pipe
try log.run()
var buffer = ""
pipe.fileHandleForReading.readabilityHandler = { h in
    buffer += String(decoding: h.availableData, as: UTF8.self)
    while let r = buffer.range(of: "\n") {
        let line = String(buffer[..<r.lowerBound])
        buffer.removeSubrange(..<r.upperBound)
        guard line.contains("Recording from") else { continue }
        n += 1
        let k = n
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) {
            let p = pill()
            let mouse = NSEvent.mouseLocation
            var shot = "-"
            if let p {
                shot = "\(dir)/rec\(k).png"
                let sc = Process()
                sc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                sc.arguments = ["-x", "-R\(p.x),\(p.y + 90),440,70", shot]  // the pill's strip of the panel
                try? sc.run()
                sc.waitUntilExit()
            }
            let state = p.map { "on=\($0.on) at \($0.x),\($0.y) alpha=\($0.alpha)" } ?? "NO WINDOW"
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
            say("rec#\(k) pill=\(state) mouse=\(Int(mouse.x)),\(Int(mouse.y)) front=\(front) shot=\(shot)")
        }
    }
}
say("watching pid \(pid)")
RunLoop.main.run()
