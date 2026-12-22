import AppKit
import UniformTypeIdentifiers

// MARK: Items on disk

struct Item: Identifiable, Equatable {
    let url: URL
    let isFolder: Bool      // a real folder; apps, libraries and symlinks count as files
    let isLink: Bool
    let size: Int64         // files only
    let modified: Date
    let added: Date
    let kind: String
    let type: UTType?
    let inCloud: Bool       // iCloud placeholder: never read it, that would download it
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

func exists(_ path: String) -> Bool { var s = stat(); return lstat(path, &s) == 0 }

enum Disk {
    static let home = URL(fileURLWithPath: NSHomeDirectory())
    /// The standard home folders can be opened but never trashed.
    static var protected: Set<String> = Set(["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures",
        "Public", "Applications", "Library"].map { home.appendingPathComponent($0).path })

    static func list(_ dir: URL) throws -> [Item] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey,
            .contentModificationDateKey, .addedToDirectoryDateKey, .localizedTypeDescriptionKey, .contentTypeKey]
        return try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys),
                                                           options: [.skipsHiddenFiles]).map { u in
            let v = try? u.resourceValues(forKeys: keys)
            let link = v?.isSymbolicLink ?? false
            var s = stat(); lstat(u.path, &s)
            let mod = v?.contentModificationDate ?? .distantPast
            return Item(url: u, isFolder: (v?.isDirectory ?? false) && !(v?.isPackage ?? false) && !link, isLink: link,
                        size: Int64(v?.totalFileAllocatedSize ?? 0), modified: mod,
                        added: v?.addedToDirectoryDate ?? mod,
                        kind: link ? "Shortcut (link)" : v?.localizedTypeDescription ?? "File", type: v?.contentType,
                        inCloud: s.st_flags & 0x4000_0000 != 0)
        }
    }

    /// Hidden files that matter, such as .env or .git. Finder's own bookkeeping files do not count.
    static func hiddenNames(_ dir: URL) throws -> [String] {
        let shown = Set(try list(dir).map(\.name))
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { !shown.contains($0) && ![".DS_Store", ".localized", "Icon\r"].contains($0) }.sorted()
    }
}

// MARK: Folder totals

struct Totals { var files = 0; var repos = 0; var bytes: Int64 = 0; var newest = Date.distantPast; var kinds: [(String, Int)] = [] }

/// Walks folders off the main thread. Cards jump the queue ahead of the bulk "biggest first" pass.
final class TotalsStore {
    static let shared = TotalsStore()
    private var cache: [String: Totals] = [:]
    private var waiting: [String: [(Totals) -> Void]] = [:]
    private var ops: [String: Operation] = [:]
    private let cards = OperationQueue(), bulk = OperationQueue()
    init() {
        cards.maxConcurrentOperationCount = 4; cards.qualityOfService = .userInitiated
        bulk.maxConcurrentOperationCount = 4; bulk.qualityOfService = .utility
    }

    // Main thread only.
    func cached(_ path: String) -> Totals? { cache[path] }
    func forget(_ path: String) { cache = cache.filter { !(path == $0.key || path.hasPrefix($0.key + "/")) } }

    func get(_ path: String, card: Bool, done: @escaping (Totals) -> Void) {
        if let t = cache[path] { done(t); return }
        waiting[path, default: []].append(done)
        if let op = ops[path] {
            guard card, !op.isExecuting, !op.isFinished else { return }
            op.cancel()
        }
        let op = BlockOperation()
        op.addExecutionBlock { [weak self, weak op] in
            guard let op, !op.isCancelled else { return }
            let t = Self.walk(path)
            DispatchQueue.main.async {
                guard let self else { return }
                self.cache[path] = t; self.ops[path] = nil
                (self.waiting.removeValue(forKey: path) ?? []).forEach { $0(t) }
            }
        }
        ops[path] = op
        (card ? cards : bulk).addOperation(op)
    }

    static func walk(_ path: String) -> Totals {
        var t = Totals(); var ext: [String: Int] = [:]; var newest = 0
        guard let c = strdup(path) else { return t }
        defer { free(c) }
        var argv: [UnsafeMutablePointer<CChar>?] = [c, nil]
        guard let f = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return t }
        defer { fts_close(f) }
        while let e = fts_read(f) {
            let info = Int32(e.pointee.fts_info)
            if e.pointee.fts_level > 1, info == FTS_D || info == FTS_F, e.pointee.fts_namelen == 4,
               (String(cString: e.pointee.fts_path) as NSString).lastPathComponent == ".git" { t.repos += 1 }
            guard info == FTS_F || info == FTS_SL || info == FTS_DEFAULT, let s = e.pointee.fts_statp else { continue }
            t.files += 1; t.bytes += Int64(s.pointee.st_blocks) * 512
            newest = max(newest, s.pointee.st_mtimespec.tv_sec)
            let p = String(cString: e.pointee.fts_path) as NSString
            let x = p.pathExtension.lowercased()
            if !x.isEmpty && x.count < 9 && p.range(of: "/.git/").location == NSNotFound { ext[x, default: 0] += 1 }
        }
        if newest > 0 { t.newest = Date(timeIntervalSince1970: TimeInterval(newest)) }
        t.kinds = ext.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(4).map { ($0.key, $0.value) }
        return t
    }
}

// MARK: Git check, so an unpushed project is not thrown away by accident

func gitWarning(_ dir: URL) -> String? {
    guard exists(dir.appendingPathComponent(".git").path) else { return nil }
    func git(_ args: [String]) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", dir.path] + args
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: d, as: UTF8.self) : nil
    }
    guard let status = git(["status", "--porcelain"]) else { return "Git project (could not check its state)" }
    let dirty = status.split(separator: "\n").count
    let local = git(["log", "--branches", "--not", "--remotes", "--oneline"])?.split(separator: "\n").count ?? 0
    var parts: [String] = []
    if dirty > 0 { parts.append("\(dirty) uncommitted") }
    if local > 0 { parts.append("\(local) commits not pushed") }
    return parts.isEmpty ? "Git project, everything pushed" : "Git project: " + parts.joined(separator: ", ")
}

// MARK: Trash

struct TrashRecord: Codable, Identifiable {
    var id = UUID()
    let original: String
    var trashed: String?
    let bytes: Int64
    let isFolder: Bool
    var date = Date()
    var name: String { (original as NSString).lastPathComponent }
}

/// All moves run in order on one queue, so undo can never overtake the delete it reverses.
enum Trash {
    static let queue = DispatchQueue(label: "trash", qos: .userInitiated)

    private static var places: [UUID: String] = [:]   // touched only on `queue`

    static func put(_ url: URL, id: UUID, done: @escaping (Result<String, Error>) -> Void) {
        queue.async {
            let r = Result<String, Error> {
                var out: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &out)
                guard let p = out?.path else { throw CocoaError(.fileNoSuchFile) }
                places[id] = p
                return p
            }
            DispatchQueue.main.async { done(r) }
        }
    }

    /// moveItem refuses to overwrite, so a newer file at the old location is safe.
    static func restore(_ rec: TrashRecord, done: @escaping (Error?) -> Void) {
        queue.async {
            do {
                guard let src = places[rec.id] ?? rec.trashed else { throw CocoaError(.fileNoSuchFile) }
                try FileManager.default.moveItem(atPath: src, toPath: rec.original)
                places[rec.id] = nil
                DispatchQueue.main.async { done(nil) }
            } catch { DispatchQueue.main.async { done(error) } }
        }
    }
}
