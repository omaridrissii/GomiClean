import CryptoKit
import Darwin
import Foundation
import os

public struct ReviewIssue: LocalizedError, Sendable {
    public let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

public enum Kind: String, Sendable {
    case cache = "Cache"
    case systemCache = "System caches"
    case log = "Log"
    case temporary = "Temporary file"
    case large = "Large file"
    case orphan = "Possible leftover"
    case application = "Application"
    case residue = "Leftover"
    case data = "App data"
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
            throw ReviewIssue("This item changed after the preview. Scan again.")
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
    // Copies of this review share one confirmation, including across tasks.
    private let submitted = OSAllocatedUnfairLock(initialState: false)
    private let folders: [String: FileIdentity]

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

        // Sibling moves legitimately change directory timestamps. Capture the
        // identity of each distinct ancestor instead, once per preview.
        var parents = [String: FileIdentity]()
        for item in items {
            var parent = item.url.deletingLastPathComponent()
            while parent.path != "/", parents[parent.path] == nil {
                guard let stamp = try? Stamp(parent), stamp.isDirectory else { break }
                parents[parent.path] = stamp.identity
                parent.deleteLastPathComponent()
            }
        }
        folders = parents
    }

    func submit() throws {
        try submitted.withLock { used in
            guard !used else { throw ReviewIssue("This preview was already submitted. Scan again.") }
            used = true
        }
    }

    /// Keep a descriptor open through the path-based move. This narrows the
    /// final race but cannot make FileManager.trashItem atomic with validation.
    func moveVerified(_ item: Candidate, using move: (URL) throws -> Void) throws {
        var parent = item.url.deletingLastPathComponent()
        while parent.path != "/" {
            guard let identity = folders[parent.path], try Stamp(parent).identity == identity else {
                throw ReviewIssue("A parent folder changed after the preview. Scan again.")
            }
            parent.deleteLastPathComponent()
        }
        let fd = try Stamp.openForInspection(item.url)
        defer { close(fd) }
        guard try Stamp(descriptor: fd) == item.stamp, try Stamp(item.url) == item.stamp else {
            throw ReviewIssue("This item changed before the move. Scan again.")
        }
        try move(item.url)
    }
}

struct FileIdentity: Hashable, Sendable {
    let device: dev_t
    let inode: ino_t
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
    var identity: FileIdentity { FileIdentity(device: device, inode: inode) }
    var isDirectory: Bool { mode & S_IFMT == S_IFDIR }
    var isRegular: Bool { mode & S_IFMT == S_IFREG }
    var modified: Date { Date(timeIntervalSince1970: Double(mtime)) }

    static func openForInspection(_ url: URL) throws -> Int32 {
        let fd = open(url.path, O_EVTONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return fd
    }

    init(_ url: URL) throws {
        let fd = try Self.openForInspection(url)
        defer { close(fd) }
        try self.init(descriptor: fd)
    }

    init(descriptor fd: Int32) throws {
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
            guard depth <= 128 else { throw ReviewIssue("Too many nested folders.") }
            let children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            for child in children.sorted(by: { $0.path < $1.path }) {
                try Task.checkCancellation()
                count += 1
                guard count <= 400_000 else { throw ReviewIssue("The package is too large to verify.") }
                var info = stat()
                guard lstat(child.path, &info) == 0, info.st_dev == stamp.device else {
                    throw ReviewIssue("Cannot verify the contents of \(folder.lastPathComponent).")
                }
                let s = Stamp(info)
                hash.update(data: Data("\(child.path)\0\(s)\0".utf8))
                if s.isDirectory {
                    guard try Stamp(child) == s else { throw ReviewIssue("The folder has changed.") }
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
                guard try Stamp(url) == stamp else { throw ReviewIssue("The folder changed during verification.") }
                items.append(Candidate(url, kind, stamp, tree: tree))
            } catch {
                if url == app.url || error is CancellationError { throw error }
                issues.append("\(url.path) — \(error.localizedDescription)")
            }
        }
        return Review(items: items, app: app, catalog: self, issues: issues)
    }
}
