import Foundation

/// A folder summarizes reviewed files only. It can never become a Trash candidate.
public struct SpaceMap: Sendable {
    public struct Entry: Identifiable, Sendable {
        public let id: URL
        public let isFolder: Bool
        public let bytes: Int64
        public let count: Int
    }

    public let root: URL
    public let review: Review
    private let paths: [[String]]

    public init(root: URL, review: Review) {
        self.root = root
        self.review = review
        let depth = root.pathComponents.count
        paths = review.items.map { Array($0.url.pathComponents.dropFirst(depth)) }
    }

    public func children(at trail: [String]) -> [Entry] {
        let folder = trail.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
        var groups = [String: Entry]()
        for (index, path) in paths.enumerated() where path.count > trail.count && path.starts(with: trail) {
            let item = review.items[index]
            let name = path[trail.count]
            let directory = path.count > trail.count + 1
            let previous = groups[name]
            groups[name] = Entry(id: previous?.id ?? (directory ? folder.appendingPathComponent(name, isDirectory: true) : item.url),
                                 isFolder: directory, bytes: (previous?.bytes ?? 0) + item.bytes, count: (previous?.count ?? 0) + 1)
        }
        return groups.values.sorted {
            if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
            return $0.id.lastPathComponent < $1.id.lastPathComponent
        }
    }
}
