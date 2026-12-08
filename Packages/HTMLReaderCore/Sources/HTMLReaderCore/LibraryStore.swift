import Foundation

/// Errors thrown during HTML document import or resolution.
public enum LibraryStoreError: LocalizedError, Equatable {
    case fileNotFound(String)
    case unsupportedFileType(String)
    case noHTMLFoundInDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let name):
            return "找不到文件：\(name)"
        case .unsupportedFileType(let ext):
            return "暂不支持该文件格式：\(ext)"
        case .noHTMLFoundInDirectory(let name):
            return "文件夹“\(name)”中未找到 HTML 文档"
        }
    }
}

/// Manages local storage, UTF-8 normalization, metadata indexing, and preferences persistence.
public final class LibraryStore {
    public static let supportedHTMLFileExtensions: Set<String> = [
        "html", "htm", "xhtml", "shtml", "webarchive"
    ]

    public let rootDirectoryURL: URL
    private let documentsDirectoryURL: URL
    private let indexFileURL: URL
    private let stateFileURL: URL
    private let fileManager: FileManager

    private struct PersistedState: Codable {
        var preferences: ReadingPreferences = ReadingPreferences()
        var sortOrder: LibrarySortOrder = .recent
        var layoutStyle: LibraryLayoutStyle = .list
        var hasSeededWelcomeDocument: Bool = false
    }

    public private(set) var documents: [DocumentRecord] = []
    private var state: PersistedState = PersistedState()

    public var preferences: ReadingPreferences {
        get { state.preferences }
        set {
            state.preferences = newValue
            saveState()
        }
    }

    public var sortOrder: LibrarySortOrder {
        get { state.sortOrder }
        set {
            state.sortOrder = newValue
            saveState()
        }
    }

    public var layoutStyle: LibraryLayoutStyle {
        get { state.layoutStyle }
        set {
            state.layoutStyle = newValue
            saveState()
        }
    }

    public init(rootDirectoryURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let customRoot = rootDirectoryURL {
            self.rootDirectoryURL = customRoot
        } else {
            let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.rootDirectoryURL = docs.appendingPathComponent("FolioLibrary", isDirectory: true)
        }
        self.documentsDirectoryURL = self.rootDirectoryURL.appendingPathComponent("Items", isDirectory: true)
        self.indexFileURL = self.rootDirectoryURL.appendingPathComponent("library-index.json", isDirectory: false)
        self.stateFileURL = self.rootDirectoryURL.appendingPathComponent("reader-state.json", isDirectory: false)

        try? fileManager.createDirectory(at: self.documentsDirectoryURL, withIntermediateDirectories: true)
        loadFromDisk()
    }

    // MARK: - Querying & Sorting

    public func filteredDocuments(searchQuery: String = "", sortOrder: LibrarySortOrder? = nil) -> [DocumentRecord] {
        let effectiveSort = sortOrder ?? self.sortOrder
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        let matching: [DocumentRecord]
        if trimmed.isEmpty {
            matching = documents
        } else {
            matching = documents.filter { doc in
                doc.title.localizedCaseInsensitiveContains(trimmed)
                    || doc.originalFileName.localizedCaseInsensitiveContains(trimmed)
                    || doc.excerpt.localizedCaseInsensitiveContains(trimmed)
            }
        }

        return matching.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            switch effectiveSort {
            case .recent:
                if lhs.activityDate != rhs.activityDate {
                    return lhs.activityDate > rhs.activityDate
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            case .title:
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            case .size:
                if lhs.fileSizeBytes != rhs.fileSizeBytes {
                    return lhs.fileSizeBytes > rhs.fileSizeBytes
                }
                return lhs.activityDate > rhs.activityDate
            }
        }
    }

    // MARK: - Importing HTML Files & Folder Bundles

    /// Imports either a single HTML/webarchive file or an entire folder containing HTML + local assets.
    @discardableResult
    public func importItem(from sourceURL: URL) throws -> DocumentRecord {
        #if canImport(Darwin)
        let didStartSecurityScope = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didStartSecurityScope {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        #endif

        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDir) else {
            throw LibraryStoreError.fileNotFound(sourceURL.lastPathComponent)
        }

        if isDir.boolValue {
            return try importDirectoryBundle(from: sourceURL)
        } else {
            return try importSingleFile(from: sourceURL)
        }
    }

    private func importSingleFile(from fileURL: URL) throws -> DocumentRecord {
        let ext = fileURL.pathExtension.lowercased()
        guard Self.supportedHTMLFileExtensions.contains(ext) else {
            throw LibraryStoreError.unsupportedFileType(ext.isEmpty ? fileURL.lastPathComponent : ".\(ext)")
        }

        let id = UUID()
        let folderName = id.uuidString
        let destinationFolder = documentsDirectoryURL.appendingPathComponent(folderName, isDirectory: true)
        try fileManager.createDirectory(at: destinationFolder, withIntermediateDirectories: true)

        let sanitizedFileName = sanitizeFileName(fileURL.lastPathComponent)
        let destinationFileURL = destinationFolder.appendingPathComponent(sanitizedFileName, isDirectory: false)
        try fileManager.copyItem(at: fileURL, to: destinationFileURL)

        // Check if a Safari / Chrome companion "<Stem>_files" or "<Stem>.files" directory sits alongside
        var copiedCompanionFolder = false
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let parentDir = fileURL.deletingLastPathComponent()
        for suffix in ["_files", ".files", "_resources"] {
            let companionName = stem + suffix
            let companionURL = parentDir.appendingPathComponent(companionName, isDirectory: true)
            var companionIsDir: ObjCBool = false
            if fileManager.fileExists(atPath: companionURL.path, isDirectory: &companionIsDir), companionIsDir.boolValue {
                let destCompanion = destinationFolder.appendingPathComponent(companionName, isDirectory: true)
                if (try? fileManager.copyItem(at: companionURL, to: destCompanion)) != nil {
                    copiedCompanionFolder = true
                }
            }
        }

        let record = try buildDocumentRecord(
            id: id,
            folderName: folderName,
            folderURL: destinationFolder,
            entryRelativePath: sanitizedFileName,
            originalFileName: fileURL.lastPathComponent,
            isFolderBundle: copiedCompanionFolder
        )

        documents.insert(record, at: 0)
        saveIndex()
        return record
    }

    private func importDirectoryBundle(from directoryURL: URL) throws -> DocumentRecord {
        let id = UUID()
        let folderName = id.uuidString
        let destinationFolder = documentsDirectoryURL.appendingPathComponent(folderName, isDirectory: true)

        try fileManager.copyItem(at: directoryURL, to: destinationFolder)

        guard let entryRelPath = locateBestEntryHTML(in: destinationFolder) else {
            try? fileManager.removeItem(at: destinationFolder)
            throw LibraryStoreError.noHTMLFoundInDirectory(directoryURL.lastPathComponent)
        }

        let record = try buildDocumentRecord(
            id: id,
            folderName: folderName,
            folderURL: destinationFolder,
            entryRelativePath: entryRelPath,
            originalFileName: directoryURL.lastPathComponent,
            isFolderBundle: true
        )

        documents.insert(record, at: 0)
        saveIndex()
        return record
    }

    private func buildDocumentRecord(
        id: UUID,
        folderName: String,
        folderURL: URL,
        entryRelativePath: String,
        originalFileName: String,
        isFolderBundle: Bool
    ) throws -> DocumentRecord {
        let entryFileURL = folderURL.appendingPathComponent(entryRelativePath, isDirectory: false)
        let isWebArchive = entryFileURL.pathExtension.lowercased() == "webarchive"
        let fallbackTitle = URL(fileURLWithPath: originalFileName).deletingPathExtension().lastPathComponent

        let rawData = try Data(contentsOf: entryFileURL, options: [.mappedIfSafe])
        let totalBytes = isFolderBundle ? calculateDirectorySize(at: folderURL) : Int64(rawData.count)

        if isWebArchive {
            let record = DocumentRecord(
                id: id,
                title: fallbackTitle.isEmpty ? originalFileName : fallbackTitle,
                originalFileName: originalFileName,
                relativeFolderPath: folderName,
                entryRelativePath: entryRelativePath,
                normalizedEntryRelativePath: nil,
                fileSizeBytes: totalBytes,
                excerpt: "Safari 网页归档文档 (.webarchive)",
                detectedCharsetRaw: DetectedCharset.utf8.rawValue,
                isFolderBundle: isFolderBundle
            )
            return record
        }

        let metadata = HTMLMetadataExtractor.inspect(
            data: rawData,
            fallbackTitle: fallbackTitle.isEmpty ? originalFileName : fallbackTitle
        )

        // Check whether UTF-8 sibling normalization is needed (only for non-UTF-8 or stale legacy meta charset)
        var normalizedRelPath: String? = nil
        let fullDecode = checkNeedsUTF8Normalization(rawData: rawData)
        if let normalizedHTML = fullDecode.normalizedUTF8HTML {
            let entryURL = URL(fileURLWithPath: entryRelativePath)
            let parentRel = entryURL.deletingLastPathComponent().relativePath
            let normFileName = ".folio_utf8_" + entryURL.lastPathComponent
            let candidateRel = (parentRel == "." || parentRel.isEmpty)
                ? normFileName
                : (parentRel as NSString).appendingPathComponent(normFileName)
            let normURL = folderURL.appendingPathComponent(candidateRel, isDirectory: false)
            if (try? normalizedHTML.write(to: normURL, atomically: true, encoding: .utf8)) != nil {
                normalizedRelPath = candidateRel
            }
        }

        return DocumentRecord(
            id: id,
            title: metadata.title ?? (fallbackTitle.isEmpty ? originalFileName : fallbackTitle),
            originalFileName: originalFileName,
            relativeFolderPath: folderName,
            entryRelativePath: entryRelativePath,
            normalizedEntryRelativePath: normalizedRelPath,
            fileSizeBytes: totalBytes,
            excerpt: metadata.excerpt,
            detectedCharsetRaw: fullDecode.charset.rawValue,
            isFolderBundle: isFolderBundle
        )
    }

    private func checkNeedsUTF8Normalization(rawData: Data) -> (charset: DetectedCharset, normalizedUTF8HTML: String?) {
        // Fast path: pure UTF-8 without BOM and without legacy <meta charset="gbk/big5/...">
        if !rawData.starts(with: [0xEF, 0xBB, 0xBF]),
           !rawData.starts(with: [0xFF, 0xFE]),
           !rawData.starts(with: [0xFE, 0xFF]) {
            let declared = CharsetDetector.extractDeclaredCharset(fromHeaderBytes: rawData.prefix(8192))
            if (declared == nil || declared == .utf8), String(data: rawData, encoding: .utf8) != nil {
                return (.utf8, nil)
            }
        }

        let decoded = CharsetDetector.decodeHTMLData(rawData)
        if decoded.charset == .utf8 && !decoded.hadLegacyMetaCharset {
            return (.utf8, nil)
        }
        let normalized = CharsetDetector.normalizeMetaCharsetToUTF8(decoded.text)
        return (decoded.charset, normalized)
    }

    // MARK: - Resolving File URLs for WKWebView

    /// Returns `(entryFileURL, allowingReadAccessToDirectoryURL)` ready for `WKWebView.loadFileURL`.
    public func resolveLoadURLs(for record: DocumentRecord) -> (fileURL: URL, readAccessDirectoryURL: URL) {
        let folderURL = documentsDirectoryURL.appendingPathComponent(record.relativeFolderPath, isDirectory: true)
        let preferredURL = folderURL.appendingPathComponent(record.preferredEntryRelativePath, isDirectory: false)
        if fileManager.fileExists(atPath: preferredURL.path) {
            return (preferredURL, folderURL)
        }
        let fallbackURL = folderURL.appendingPathComponent(record.entryRelativePath, isDirectory: false)
        return (fallbackURL, folderURL)
    }

    /// Returns the original unmodified HTML file URL (ideal for Share / Export).
    public func resolveOriginalFileURL(for record: DocumentRecord) -> URL {
        documentsDirectoryURL
            .appendingPathComponent(record.relativeFolderPath, isDirectory: true)
            .appendingPathComponent(record.entryRelativePath, isDirectory: false)
    }

    // MARK: - Mutations (Progress, Pin, Rename, Delete)

    public func markOpened(id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].lastOpenedAt = Date()
        saveIndex()
    }

    public func updateReadingProgress(id: UUID, progress: Double) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        let clamped = min(max(progress, 0.0), 1.0)
        guard abs(documents[idx].readingProgress - clamped) >= 0.005 else { return }
        documents[idx].readingProgress = clamped
        saveIndex()
    }

    public func togglePin(id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].isPinned.toggle()
        saveIndex()
    }

    public func renameDocument(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].title = trimmed
        saveIndex()
    }

    public func deleteDocument(id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        let record = documents.remove(at: idx)
        let folderURL = documentsDirectoryURL.appendingPathComponent(record.relativeFolderPath, isDirectory: true)
        try? fileManager.removeItem(at: folderURL)
        saveIndex()
    }

    // MARK: - Welcome Guide Seeding

    @discardableResult
    public func seedWelcomeDocumentIfNeeded(force: Bool = false) -> DocumentRecord? {
        if !force && state.hasSeededWelcomeDocument {
            return nil
        }
        state.hasSeededWelcomeDocument = true
        saveState()

        let tempURL = fileManager.temporaryDirectory.appendingPathComponent("欢迎使用简阅HTML.html")
        try? Self.defaultWelcomeHTML.write(to: tempURL, atomically: true, encoding: .utf8)
        defer { try? fileManager.removeItem(at: tempURL) }
        return try? importItem(from: tempURL)
    }

    // MARK: - Persistence Helpers

    private func loadFromDisk() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: indexFileURL),
           let decoded = try? decoder.decode([DocumentRecord].self, from: data) {
            self.documents = decoded
        }

        if let stateData = try? Data(contentsOf: stateFileURL),
           let decodedState = try? decoder.decode(PersistedState.self, from: stateData) {
            self.state = decodedState
        }
    }

    private func saveIndex() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(documents) {
            try? data.write(to: indexFileURL, options: [.atomic])
        }
    }

    private func saveState() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: stateFileURL, options: [.atomic])
        }
    }

    private func locateBestEntryHTML(in directoryURL: URL) -> String? {
        let preferredNames = ["index.html", "index.htm", "main.html", "default.html", "readme.html"]
        if let topItems = try? fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.isRegularFileKey]) {
            let regularFiles = topItems.filter { url in
                (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
            for preferred in preferredNames {
                if let match = regularFiles.first(where: { $0.lastPathComponent.lowercased() == preferred }) {
                    return match.lastPathComponent
                }
            }
            let topHTMLs = regularFiles
                .filter { Self.supportedHTMLFileExtensions.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            if let firstTop = topHTMLs.first {
                return firstTop.lastPathComponent
            }
        }

        // Shallow recursive search if HTML sits inside a single wrapper directory
        guard let enumerator = fileManager.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var candidates: [String] = []
        let basePrefix = directoryURL.standardizedFileURL.path + "/"
        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            if Self.supportedHTMLFileExtensions.contains(ext) {
                let fullPath = fileURL.standardizedFileURL.path
                if fullPath.hasPrefix(basePrefix) {
                    let rel = String(fullPath.dropFirst(basePrefix.count))
                    candidates.append(rel)
                }
            }
        }

        candidates.sort { lhs, rhs in
            let lDepth = lhs.filter { $0 == "/" }.count
            let rDepth = rhs.filter { $0 == "/" }.count
            if lDepth != rDepth { return lDepth < rDepth }
            let lIsIndex = URL(fileURLWithPath: lhs).lastPathComponent.lowercased().hasPrefix("index.")
            let rIsIndex = URL(fileURLWithPath: rhs).lastPathComponent.lowercased().hasPrefix("index.")
            if lIsIndex != rIsIndex { return lIsIndex }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
        return candidates.first
    }

    private func calculateDirectorySize(at directoryURL: URL) -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private func sanitizeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
        return cleaned.isEmpty ? "document.html" : cleaned
    }

    public static let defaultWelcomeHTML: String = """
    <!DOCTYPE html>
    <html lang="zh-CN">
    <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>欢迎使用简阅 HTML</title>
        <style>
            body {
                font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
                max-width: 680px;
                margin: 0 auto;
                padding: 28px 20px 80px;
                line-height: 1.78;
                color: #1c1c1e;
                background: #ffffff;
            }
            @media (prefers-color-scheme: dark) {
                body { color: #e5e5ea; background: #141416; }
                .card { background: #1f1f23 !important; border-color: #2e2e34 !important; }
                code { background: #2c2c30 !important; }
            }
            .eyebrow {
                font-size: 13px;
                font-weight: 600;
                letter-spacing: 0.06em;
                color: #0066cc;
                text-transform: uppercase;
                margin-bottom: 6px;
            }
            h1 { font-size: 28px; line-height: 1.28; margin: 0 0 16px; font-weight: 700; }
            h2 { font-size: 20px; margin-top: 32px; margin-bottom: 10px; font-weight: 650; }
            h3 { font-size: 17px; margin-top: 22px; margin-bottom: 8px; font-weight: 600; }
            p { margin: 0 0 16px; }
            .card {
                background: #f5f5f7;
                border: 1px solid #e5e5ea;
                border-radius: 14px;
                padding: 16px 18px;
                margin: 20px 0;
            }
            code {
                font-family: "SF Mono", Menlo, monospace;
                font-size: 0.9em;
                background: #ededf0;
                padding: 2px 6px;
                border-radius: 5px;
            }
            ul { padding-left: 20px; }
            li { margin-bottom: 8px; }
            blockquote {
                margin: 18px 0;
                padding: 10px 16px;
                border-left: 3px solid #0066cc;
                color: #636366;
            }
        </style>
    </head>
    <body>
        <div class="eyebrow">Folio HTML · 简阅</div>
        <h1>纯粹、流畅的本地 HTML 阅读体验</h1>
        <p>欢迎使用 <strong>简阅 HTML</strong>。这是一款专为 iPhone 与 iPad 打造的本地网页与文档阅读器，遵循原生 iOS 设计语言，兼顾极速渲染与沉浸式排版。</p>

        <div class="card">
            <strong>快速上手提示：</strong>轻点屏幕空白处可随时隐藏或唤出顶部工具栏；向下滚动时工具栏会自动收起，给你毫无干扰的纯净画面。
        </div>

        <h2>一、多种方式导入文档</h2>
        <p>无论是通过浏览器保存的完整单文件网页（SingleFile）、电子书章节，还是附带本地图片与样式表的文件夹，都能直接流畅打开：</p>
        <ul>
            <li><strong>从「文件」导入</strong>：点击文库右上角 <code>+</code>，可选择单个或多个 <code>.html</code> / <code>.htm</code> / <code>.xhtml</code> / <code>.webarchive</code> 文件。</li>
            <li><strong>导入资源文件夹</strong>：若网页包含配套的 <code>_files</code> 图片或本地 CSS 目录，选择「导入 HTML 文件夹」即可完整保留相对路径资源。</li>
            <li><strong>系统隔空投送与其他应用打开</strong>：在微信、邮件、「文件」或 Safari 中选择「用简阅 HTML 打开」，即刻导入并开始阅读。</li>
        </ul>

        <h2>二、个性化排版与护眼主题</h2>
        <p>轻点右上角的 <strong>Aa</strong> 按钮，即可实时调整阅读外观而无需刷新页面：</p>
        <h3>1. 四款精心调校的主题</h3>
        <p>内置<strong>跟随系统</strong>、<strong>纯白</strong>、<strong>羊皮纸</strong>与<strong>静夜</strong>模式，背景底色与 WebKit 容器无缝同步，彻底告别夜间切页时的刺眼白屏。</p>
        <h3>2. 原版排版 vs 优雅阅读</h3>
        <p>默认保留 HTML 原始样式，并自动优化移动端视口宽度防止横向溢出；切换到<strong>优雅阅读</strong>模式后，将应用媲美 Apple Books 的行距、字重与衬线/无衬线字体。</p>

        <h2>三、智能目录、查找与进度记忆</h2>
        <ul>
            <li><strong>自动提取目录</strong>：自动识别文档内的 <code>H1</code>–<code>H4</code> 标题层级，一键跳转章节。</li>
            <li><strong>页内查找</strong>：点击放大镜图标即可高亮检索关键词并在匹配项间快速定位。</li>
            <li><strong>乱码自动修复</strong>：自动识别 <code>UTF-8</code>、<code>GB18030 / GBK / GB2312</code>、<code>Big5</code> 与 <code>UTF-16</code> 编码，中文旧档也能清晰呈现。</li>
            <li><strong>离线极速模式</strong>：默认拦截失效的远程追踪脚本，避免离线打开保存网页时长时间卡顿。</li>
        </ul>

        <blockquote>“好的阅读器应当隐于文字背后，只把安静与专注留给阅读本身。”</blockquote>
    </body>
    </html>
    """
}
