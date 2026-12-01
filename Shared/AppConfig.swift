import Foundation

/// Identifiers injected via Config/Base.xcconfig → Info.plist. Never hard-code them elsewhere.
enum AppConfig {
    static var appCloudKitContainer: String {
        info("AppCloudKitContainer") ?? "iCloud.at.binisoft.maria"
    }

    static var sharedCloudKitContainer: String {
        info("SharedCloudKitContainer") ?? "iCloud.at.binisoft.shared"
    }

    static var sharedAppGroup: String {
        info("SharedAppGroup") ?? "group.at.binisoft.shared"
    }

    static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "at.binisoft.maria"
    }

    static var version: String {
        let short = info("CFBundleShortVersionString") ?? "1.0"
        let build = info("CFBundleVersion") ?? "1"
        return "\(short) (\(build))"
    }

    private static func info(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty, !value.contains("$(") else { return nil }
        return value
    }
}
