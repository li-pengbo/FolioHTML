import Foundation

/// Sorting options for the document library.
public enum LibrarySortOrder: String, Codable, CaseIterable, Sendable {
    case recent
    case title
    case size
}

/// Visual layout mode for the library screen.
public enum LibraryLayoutStyle: String, Codable, CaseIterable, Sendable {
    case list
    case grid
}

/// Persistent metadata record for an imported HTML document or HTML folder bundle.
/// Paths are stored relative to the library root directory so iOS sandbox container UUID
/// rotations across app updates never invalidate file references.
public struct DocumentRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public let originalFileName: String
    /// Directory name relative to library root (typically `id.uuidString`).
    public let relativeFolderPath: String
    /// Relative path inside `relativeFolderPath` to the original entry HTML file.
    public let entryRelativePath: String
    /// Optional UTF-8 normalized sibling relative path inside `relativeFolderPath` when the source
    /// used a legacy encoding (e.g. GBK / GB18030 / Big5 / UTF-16).
    public let normalizedEntryRelativePath: String?
    public let fileSizeBytes: Int64
    public var excerpt: String
    public let detectedCharsetRaw: String
    public let isFolderBundle: Bool
    public var isPinned: Bool
    /// Saved reading scroll progress from 0.0 to 1.0.
    public var readingProgress: Double
    public let importedAt: Date
    public var lastOpenedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String,
        originalFileName: String,
        relativeFolderPath: String,
        entryRelativePath: String,
        normalizedEntryRelativePath: String? = nil,
        fileSizeBytes: Int64,
        excerpt: String,
        detectedCharsetRaw: String = DetectedCharset.utf8.rawValue,
        isFolderBundle: Bool = false,
        isPinned: Bool = false,
        readingProgress: Double = 0.0,
        importedAt: Date = Date(),
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.originalFileName = originalFileName
        self.relativeFolderPath = relativeFolderPath
        self.entryRelativePath = entryRelativePath
        self.normalizedEntryRelativePath = normalizedEntryRelativePath
        self.fileSizeBytes = fileSizeBytes
        self.excerpt = excerpt
        self.detectedCharsetRaw = detectedCharsetRaw
        self.isFolderBundle = isFolderBundle
        self.isPinned = isPinned
        self.readingProgress = min(max(readingProgress, 0.0), 1.0)
        self.importedAt = importedAt
        self.lastOpenedAt = lastOpenedAt
    }

    /// Effective relative entry path preferred for `WKWebView.loadFileURL`.
    public var preferredEntryRelativePath: String {
        normalizedEntryRelativePath ?? entryRelativePath
    }

    /// Integer reading progress percentage (`0 ... 100`).
    public var progressPercentage: Int {
        Int((min(max(readingProgress, 0.0), 1.0) * 100.0).rounded())
    }

    /// Most relevant timestamp for recency sorting.
    public var activityDate: Date {
        lastOpenedAt ?? importedAt
    }

    /// Formatted human-readable byte size (e.g., "42 KB", "1.8 MB").
    public var formattedFileSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: fileSizeBytes)
    }
}
