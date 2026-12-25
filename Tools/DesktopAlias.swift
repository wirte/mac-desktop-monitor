import Foundation
let home = FileManager.default.homeDirectoryForCurrentUser
let app = home.appendingPathComponent("Applications/桌面监控.app")
let shortcut = home.appendingPathComponent("Desktop/桌面监控")
guard FileManager.default.fileExists(atPath: app.path) else { exit(1) }
if !FileManager.default.fileExists(atPath: shortcut.path) {
    let data = try app.bookmarkData(options: [.suitableForBookmarkFile],
                                    includingResourceValuesForKeys: nil, relativeTo: nil)
    try URL.writeBookmarkData(data, to: shortcut)
}
let resolved = try URL(resolvingAliasFileAt: shortcut, options: [.withoutUI])
guard resolved.standardizedFileURL.path == app.standardizedFileURL.path else { exit(2) }
print(shortcut.path, "→", resolved.path)
