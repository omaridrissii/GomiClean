import Foundation

/// A suggestion is narrower than eligibility for review. In particular, a
/// user document inside a cache folder must never be selected just by location.
enum Suggestions {
    static let largeThreshold: Int64 = 500_000_000

    static func include(_ candidate: Candidate, under base: URL) -> Bool {
        manualReason(candidate, under: base) == nil
    }

    /// Evaluate with the actual scan root when suggesting a file. For a known
    /// manual row the UI can omit the root and reuse the classification.
    static func manualReason(_ candidate: Candidate, under base: URL? = nil) -> ManualReason? {
        switch candidate.kind {
        case .systemCache: return .sharedCache
        case .large: return .download
        case .orphan: return .unknownPreference
        default: break
        }
        guard candidate.bytes < largeThreshold else { return .large }
        guard !candidate.isFolder else { return .unrecognizedType }
        let name = candidate.url.lastPathComponent.lowercased()
        switch candidate.kind {
        case .cache:
            guard name.hasSuffix(".cache") || name.hasSuffix(".tmp") || name.hasSuffix(".temp") else {
                return .unrecognizedType
            }
        case .log, .temporary:
            break // Scanner already requires a log or temporary file extension.
        default:
            return .unrecognizedType
        }

        // A second extension (e.g. report.pdf.tmp) is ambiguous. A compressed
        // rotated log is the only multi-extension format we suggest.
        let stem = name.hasSuffix(".log.gz") ? String(name.dropLast(7)) : (name as NSString).deletingPathExtension
        guard !stem.contains(".") else { return .multipleExtensions }
        guard let base else { return .sensitivePath }
        let relative = candidate.url.pathComponents.dropFirst(base.pathComponents.count)
        let isSensitive = relative.contains { component in
            let key = component.lowercased()
            return sensitive.contains(where: key.contains)
        }
        return isSensitive ? .sensitivePath : nil
    }

    private static let sensitive = [
        "account", "archive", "auth", "backup", "certificate", "cloud", "cookie", "credential",
        "database", "document", "download", "encrypt", "keychain", "login", "mail", "message",
        "password", "private", "profile", "project", "recovery", "secret", "session", "sqlite",
        "sync", "token", "vault", "wallet"
    ]
}

/// A missing bundle is a hint, not proof of uninstallation. These candidates
/// always require a separate user opt-in. Never scan an app's data containers.
struct OrphanPolicy: Sendable {
    let catalog: AppCatalog
    let activeIDs: @Sendable () -> Set<String>
    let registered: @Sendable (String) -> Bool

    /// Require a complete inventory before suggesting or moving preferences.
    /// Launch Services is queried separately for each still-plausible identifier.
    func currentFilter() throws -> @Sendable (URL) -> Bool {
        let known = try catalog.verifiedIdentifiers().union(activeIDs())
        return { url in
            let id = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == "plist", id.utf8.count <= 240,
                  id.wholeMatch(of: /[A-Za-z][A-Za-z0-9-]*(?:\.[A-Za-z0-9-]+){2,}/) != nil else {
                return false
            }
            let key = id.lowercased()
            guard !Self.protectedPrefixes.contains(where: key.hasPrefix) else { return false }
            var components = id.split(separator: ".")
            // Preserve a helper's settings if a registered parent can own them.
            while components.count >= 3 {
                let name = components.joined(separator: ".")
                guard !known.contains(name.lowercased()), !registered(name) else { return false }
                components.removeLast()
            }
            return true
        }
    }

    private static let protectedPrefixes = [
        "apple.", "com.apple.", "com.appledeveloper.", "com.applecompany.", "com.system.",
        "group.", "system.", "org.cups.", "org.openbsd.", "io.github.omaridrissii.gomiclean", "io.github.omaridrissii.tersivo"
    ]
}
