import Cocoa
let pid = Int(CommandLine.arguments.last!)!
if let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String:Any]] {
    for w in windows where w[kCGWindowOwnerPID as String] as? Int == pid {
        print(w[kCGWindowBounds as String]!, "level", w[kCGWindowLayer as String]!)
    }
}
