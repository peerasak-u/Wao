// Asks the window server which Spaces each window is on, then lists every display's Spaces.
// Build and run:  swiftc -o /tmp/spaces spaces.swift && /tmp/spaces <window-id> [<window-id> ...]
import AppKit
let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
typealias MainConn = @convention(c) () -> Int32
typealias SpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
typealias DisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
let cid = unsafeBitCast(dlsym(h, "SLSMainConnectionID"), to: MainConn.self)()
let forWin = unsafeBitCast(dlsym(h, "SLSCopySpacesForWindows"), to: SpacesForWindows.self)
let disp = unsafeBitCast(dlsym(h, "SLSCopyManagedDisplaySpaces"), to: DisplaySpaces.self)
for wid in CommandLine.arguments.dropFirst().compactMap(Int.init) {
  let s = forWin(cid, 7, [wid] as CFArray)?.takeRetainedValue()
  print("window", wid, "spaces:", s ?? "nil" as Any)
}
if let d = disp(cid)?.takeRetainedValue() as? [[String: Any]] {
  for x in d {
    let cur = (x["Current Space"] as? [String: Any])?["ManagedSpaceID"] ?? "?"
    let all = (x["Spaces"] as? [[String: Any]])?.map { "\($0["ManagedSpaceID"]!)(type \($0["type"]!))" } ?? []
    print("display", x["Display Identifier"]!, "current", cur, "spaces", all)
  }
}
