import Foundation
#if os(iOS)
import AppTrackingTransparency
#endif

enum Installation {
    private static let lock = NSLock()

    static func authorized() -> Bool {
        #if os(iOS)
        return ATTrackingManager.trackingAuthorizationStatus == .authorized
        #else
        // This package reports iOS only. Host builds run the injected test fixtures.
        return false
        #endif
    }

    static func load(_ scope: String) throws -> String {
        let support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask, appropriateFor: nil, create: true)
        return try load(scope, in: support)
    }

    static func load(_ scope: String, in support: URL) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        let manager = FileManager.default
        var directory = support.appendingPathComponent("SuperMacaw", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        #endif
        let file = directory.appendingPathComponent(scope + ".uuid")
        if manager.fileExists(atPath: file.path) {
            let stored = try String(contentsOf: file, encoding: .utf8)
            guard UUID(uuidString: stored) != nil else { throw AttributionError.storage }
            return stored.lowercased()
        }
        let id = UUID().uuidString.lowercased()
        var options = Data.WritingOptions.atomic
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try Data(id.utf8).write(to: file, options: options)
        return id
    }
}
