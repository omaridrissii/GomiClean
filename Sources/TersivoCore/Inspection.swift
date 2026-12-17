import CryptoKit
import Darwin
import Foundation

public struct ReviewIssue: LocalizedError, Sendable {
    public let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

public enum Kind: String, Sendable {
    case cache = "Cache"
    case systemCache = "Cache di sistema"
    case log = "Log"
    case temporary = "File temporaneo"
    case large = "File grande"
    case orphan = "Possibile residuo"
    case application = "Applicazione"
    case residue = "Residuo"
    case data = "Dati dell’app"
}

public struct Candidate: Identifiable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let kind: Kind
    public let bytes: Int64
    public let modified: Date
    public let isFolder: Bool
    let stamp: Stamp
    let digest: SHA256.Digest?

    init(_ url: URL, _ kind: Kind, _ stamp: Stamp, tree: Tree? = nil) {
        self.url = url
        self.kind = kind
        self.stamp = stamp
        modified = stamp.modified
        isFolder = stamp.isDirectory
        bytes = tree?.bytes ?? stamp.size
        digest = tree?.digest
    }

    func recheck() throws {
        let now = try Stamp(url)
        guard stamp == now, digest == (try Tree.inspect(url, stamp: now)?.digest),
              try Stamp(url) == stamp else {
            throw ReviewIssue("Elemento cambiato dopo l’anteprima. Ripeti l’analisi.")
        }
    }
}

/// A preview binds the reviewed URLs and their metadata to a single operation.
/// Only inspection code in this module can construct one.
public struct Review: Sendable {
    public let items: [Candidate]
    public let app: InstalledApp?
    public let issues: [String]
    public let date: Date
    public let bytes: Int64
    let catalog: AppCatalog?
    let activeIDs: @Sendable () -> Set<String>
    let orphans: OrphanPolicy?

    init(items: [Candidate], app: InstalledApp? = nil, catalog: AppCatalog? = nil,
         issues: [String] = [], activeIDs: @escaping @Sendable () -> Set<String> = { [] },
         orphans: OrphanPolicy? = nil) {
        self.items = items
        self.app = app
        self.catalog = catalog
        self.issues = issues
        self.activeIDs = activeIDs
        self.orphans = orphans
        date = Date()
        bytes = items.reduce(0) { $0 + $1.bytes }
    }
}

/// Capture identity and nanosecond timestamps through a descriptor. Refuse
/// symbolic links anywhere in the path, including replaced parent folders.
struct Stamp: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let owner: uid_t
    let mode: mode_t
    let links: nlink_t
    let size: off_t
    let mtime, mns, ctime, cns: Int
    var isDirectory: Bool { mode & S_IFMT == S_IFDIR }
    var isRegular: Bool { mode & S_IFMT == S_IFREG }
    var modified: Date { Date(timeIntervalSince1970: Double(mtime)) }

    init(_ url: URL) throws {
        let fd = open(url.path, O_EVTONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw POSIXError(.EIO) }
        self.init(info)
    }

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        owner = info.st_uid
        mode = info.st_mode
        links = info.st_nlink
        size = info.st_size
        mtime = info.st_mtimespec.tv_sec
        mns = info.st_mtimespec.tv_nsec
        ctime = info.st_ctimespec.tv_sec
        cns = info.st_ctimespec.tv_nsec
    }
}

/// An app or residue is moved as one unit. Hash the metadata of the full
/// tree, including hidden files and links themselves, never their targets.
struct Tree {
    let bytes: Int64
    let digest: SHA256.Digest

    static func inspect(_ url: URL, stamp: Stamp) throws -> Tree? {
        guard stamp.isDirectory else { return nil }
        var hash = SHA256()
        var bytes: Int64 = 0
        var count = 0

        func visit(_ folder: URL, depth: Int) throws {
            try Task.checkCancellation()
            guard depth <= 128 else { throw ReviewIssue("Troppi livelli di cartelle.") }
            let children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            for child in children.sorted(by: { $0.path < $1.path }) {
                try Task.checkCancellation()
                count += 1
                guard count <= 400_000 else { throw ReviewIssue("Pacchetto troppo esteso per la verifica.") }
                var info = stat()
                guard lstat(child.path, &info) == 0, info.st_dev == stamp.device else {
                    throw ReviewIssue("Contenuto non verificabile in \(folder.lastPathComponent).")
                }
                let s = Stamp(info)
                hash.update(data: Data("\(child.path)\0\(s)\0".utf8))
                if s.isDirectory {
                    guard try Stamp(child) == s else { throw ReviewIssue("La cartella è cambiata.") }
                    try visit(child, depth: depth + 1)
                } else if s.isRegular {
                    bytes += s.size
                }
            }
        }
        try visit(url, depth: 0)
        return Tree(bytes: bytes, digest: hash.finalize())
    }
}

public extension AppCatalog {
    func preview(_ app: InstalledApp) throws -> Review {
        let related = try related(to: app)
        var items: [Candidate] = []
        var issues: [String] = []
        for url in [app.url] + related {
            do {
                let stamp = try Stamp(url)
                let isData = url.deletingLastPathComponent().lastPathComponent == "Application Support"
                let kind: Kind = url == app.url ? .application : (isData ? .data : .residue)
                let tree = try Tree.inspect(url, stamp: stamp)
                guard try Stamp(url) == stamp else { throw ReviewIssue("Cartella modificata durante la verifica.") }
                items.append(Candidate(url, kind, stamp, tree: tree))
            } catch {
                if url == app.url || error is CancellationError { throw error }
                issues.append("\(url.path) — \(error.localizedDescription)")
            }
        }
        return Review(items: items, app: app, catalog: self, issues: issues)
    }
}
