import Foundation
import MariaCore

// Maria → Hera: <group.at.binisoft.shared>/Maria/hera/score.json, the daily Mind and Soul score in the format agreed
// with Hera (HeraScoreFile in MariaCore, docs/MIND.md). Device only. Written only behind the exchange switch and while
// Hera's own folder exists on this device; otherwise the file is removed. Never on the watch, never from demo,
// screenshot or in-memory stores (the caller, ThaliaSync, already guards that).

enum HeraScoreSync {
    /// Writes, keeps or removes the file. `reports`: the score history, oldest first. Off the main thread.
    /// Returns true when the file changed.
    @discardableResult
    static func write(reports: [MindScoreReport], deliver: Bool, appVersion: String, now: Date = Date()) -> Bool {
        guard let appFolder = ThaliaExchange.appFolder() else { return false }
        let manager = FileManager.default
        let url = HeraScoreFile.fileURL(appFolder: appFolder)
        var isFolder: ObjCBool = false
        let heraInstalled = manager.fileExists(atPath: HeraScoreFile.heraFolder(appFolder: appFolder).path, isDirectory: &isFolder)
            && isFolder.boolValue
        guard deliver, heraInstalled,
              let data = HeraScoreFile.encode(reports: reports, appVersion: appVersion, writtenAt: now) else {
            guard manager.fileExists(atPath: url.path) else { return false }
            do {
                try manager.removeItem(at: url)
                postChanged()
                return true
            } catch {
                print("[Maria] Hera score: could not remove the file (\(type(of: error)))")
                return false
            }
        }
        if let old = try? Data(contentsOf: url), sameContent(old, data) { return false }
        do {
            let folder = url.deletingLastPathComponent()
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: [.atomic])
            #endif
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var fileURL = url
            try? fileURL.setResourceValues(values)
            var folderURL = folder
            try? folderURL.setResourceValues(values)
            postChanged()
            return true
        } catch {
            print("[Maria] Hera score: could not write the file (\(type(of: error)))")
            return false
        }
    }

    /// Same scores, versions and app version – only `writtenAt` may differ. Avoids waking Hera for nothing.
    static func sameContent(_ old: Data, _ new: Data) -> Bool {
        let decoder = JSONDecoder()
        guard let a = try? decoder.decode(HeraScoreDocument.self, from: old),
              let b = try? decoder.decode(HeraScoreDocument.self, from: new) else { return false }
        return a.v == b.v && a.source == b.source && a.appVersion == b.appVersion && a.scoreVersion == b.scoreVersion
            && a.scores == b.scores
    }

    static func postChanged() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(HeraScoreFile.changedNotification as CFString), nil, nil, true)
    }
}
