import XCTest
@testable import HTMLReaderCore

final class HTMLReaderCoreTests: XCTestCase {

    // MARK: - CharsetDetector Tests

    func testUTF8AndBOMDecoding() {
        let html = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>简阅</title></head><body>你好</body></html>"
        let utf8Data = Data(html.utf8)
        let decoded = CharsetDetector.decodeHTMLData(utf8Data)
        XCTAssertEqual(decoded.charset, .utf8)
        XCTAssertFalse(decoded.hadLegacyMetaCharset)
        XCTAssertTrue(decoded.text.contains("简阅"))

        var bomData = Data([0xEF, 0xBB, 0xBF])
        bomData.append(utf8Data)
        let bomDecoded = CharsetDetector.decodeHTMLData(bomData)
        XCTAssertEqual(bomDecoded.charset, .utf8)
        XCTAssertTrue(bomDecoded.text.contains("你好"))
    }

    func testGBKChineseBytesDecodingAndNormalization() {
        // Construct authentic GBK bytes for:
        // <meta charset="gbk"><title>本地阅读</title><p>流畅优雅</p>
        // GBK hex:
        // 本(B1 BE) 地(B5 D8) 阅(D4 C4) 读(B6 C1)
        // 流(C1 F7) 畅(B3 A9) 优(D3 C5) 雅(D1 C5)
        var bytes = Array("<meta charset=\"gbk\"><title>".utf8)
        bytes += [0xB1, 0xBE, 0xB5, 0xD8, 0xD4, 0xC4, 0xB6, 0xC1]
        bytes += Array("</title><p>".utf8)
        bytes += [0xC1, 0xF7, 0xB3, 0xA9, 0xD3, 0xC5, 0xD1, 0xC5]
        bytes += Array("</p>".utf8)

        let gbkData = Data(bytes)
        let decoded = CharsetDetector.decodeHTMLData(gbkData)
        XCTAssertEqual(decoded.charset, .gb18030)
        XCTAssertTrue(decoded.hadLegacyMetaCharset)
        XCTAssertTrue(decoded.text.contains("本地阅读"))
        XCTAssertTrue(decoded.text.contains("流畅优雅"))

        let normalized = CharsetDetector.normalizeMetaCharsetToUTF8(decoded.text)
        XCTAssertTrue(normalized.contains("charset=\"utf-8\""))
        XCTAssertFalse(normalized.lowercased().contains("charset=\"gbk\""))
    }

    func testUTF8WithStaleLegacyMetaFlagged() {
        let staleHTML = "<html><head><meta http-equiv=\"Content-Type\" content=\"text/html; charset=gb2312\"></head><body>已经是UTF8中文</body></html>"
        let decoded = CharsetDetector.decodeHTMLData(Data(staleHTML.utf8))
        XCTAssertEqual(decoded.charset, .utf8)
        XCTAssertTrue(decoded.hadLegacyMetaCharset)

        let normalized = CharsetDetector.normalizeMetaCharsetToUTF8(decoded.text)
        XCTAssertTrue(normalized.contains("charset=utf-8"))
        XCTAssertFalse(normalized.lowercased().contains("gb2312"))
    }

    // MARK: - HTMLMetadataExtractor Tests

    func testMetadataAndOutlineExtraction() {
        let sampleHTML = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>SwiftUI &amp; WebKit 指南 &mdash; 第一章</title>
            <style>body { color: #333; }</style>
            <script>const fake = "<h1>Should Ignore</h1>";</script>
        </head>
        <body>
            <h1 id="intro">引言</h1>
            <p>这是一段干净优雅的正文摘要，用于展示文库列表预览效果。</p>
            <h2>核心特性</h2>
            <h3>离线极速渲染</h3>
        </body>
        </html>
        """

        let meta = HTMLMetadataExtractor.inspect(data: Data(sampleHTML.utf8))
        XCTAssertEqual(meta.title, "SwiftUI & WebKit 指南 — 第一章")
        XCTAssertTrue(meta.hasViewportMeta)
        XCTAssertTrue(meta.excerpt.contains("这是一段干净优雅的正文摘要"))
        XCTAssertFalse(meta.excerpt.contains("Should Ignore"))

        XCTAssertEqual(meta.outlinePreview.count, 3)
        XCTAssertEqual(meta.outlinePreview[0].id, "intro")
        XCTAssertEqual(meta.outlinePreview[0].title, "引言")
        XCTAssertEqual(meta.outlinePreview[0].level, 1)
        XCTAssertEqual(meta.outlinePreview[1].title, "核心特性")
        XCTAssertEqual(meta.outlinePreview[1].level, 2)
        XCTAssertEqual(meta.outlinePreview[2].title, "离线极速渲染")
        XCTAssertEqual(meta.outlinePreview[2].level, 3)
    }

    // MARK: - ReadingPreferences & ReaderStyleEngine Tests

    func testReadingPreferencesScaleClampingAndStyles() throws {
        var prefs = ReadingPreferences(
            theme: .sepia,
            layoutMode: .cleanReader,
            fontFamily: .serif,
            fontScale: 1.2,
            mobileViewportFit: true,
            allowRemoteResources: false
        )
        XCTAssertEqual(prefs.fontScalePercentage, 120)

        for _ in 0..<20 { prefs.increaseFontScale() }
        XCTAssertEqual(prefs.fontScale, ReadingPreferences.maxFontScale)

        for _ in 0..<30 { prefs.decreaseFontScale() }
        XCTAssertEqual(prefs.fontScale, ReadingPreferences.minFontScale)

        prefs.resetFontScale()
        XCTAssertEqual(prefs.fontScalePercentage, 100)

        let css = ReaderStyleEngine.generateCSS(preferences: prefs, systemIsDark: false)
        XCTAssertTrue(css.contains("#F7F1E5"))
        XCTAssertTrue(css.contains("Songti SC"))
        XCTAssertTrue(css.contains("max-width: 44rem"))

        // Validate Content Blocker JSON syntax
        let blockerData = Data(ReaderStyleEngine.offlineContentBlockerJSON.utf8)
        let parsedJSON = try JSONSerialization.jsonObject(with: blockerData) as? [[String: Any]]
        XCTAssertNotNil(parsedJSON)
        XCTAssertEqual(parsedJSON?.count, 1)
    }

    // MARK: - LibraryStore End-to-End Tests

    func testLibraryStoreImportBundleNormalizationAndPersistence() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioHTMLTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let stagingDir = tempRoot.appendingPathComponent("Staging", isDirectory: true)
        let storeRoot = tempRoot.appendingPathComponent("Store", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        // 1. Create a GBK HTML file alongside a companion "_files" asset folder
        var gbkBytes = Array("<html><head><meta charset=\"gbk\"><title>".utf8)
        gbkBytes += [0xB1, 0xBE, 0xB5, 0xD8] // "本地"
        gbkBytes += Array("</title></head><body><img src=\"article_files/pic.svg\"><p>".utf8)
        gbkBytes += [0xD4, 0xC4, 0xB6, 0xC1] // "阅读"
        gbkBytes += Array("</p></body></html>".utf8)

        let articleURL = stagingDir.appendingPathComponent("article.html")
        try Data(gbkBytes).write(to: articleURL)

        let companionDir = stagingDir.appendingPathComponent("article_files", isDirectory: true)
        try FileManager.default.createDirectory(at: companionDir, withIntermediateDirectories: true)
        let svgAsset = companionDir.appendingPathComponent("pic.svg")
        try "<svg xmlns='http://www.w3.org/2000/svg'></svg>".write(to: svgAsset, atomically: true, encoding: .utf8)

        let store = LibraryStore(rootDirectoryURL: storeRoot)
        let imported = try store.importItem(from: articleURL)

        XCTAssertEqual(imported.title, "本地")
        XCTAssertTrue(imported.isFolderBundle)
        XCTAssertNotNil(imported.normalizedEntryRelativePath)

        // Verify normalized UTF-8 sibling and companion asset reside in the same folder
        let resolved = store.resolveLoadURLs(for: imported)
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.fileURL.path))
        let copiedAsset = resolved.readAccessDirectoryURL
            .appendingPathComponent("article_files/pic.svg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedAsset.path))

        let normalizedText = try String(contentsOf: resolved.fileURL, encoding: .utf8)
        XCTAssertTrue(normalizedText.contains("本地"))
        XCTAssertTrue(normalizedText.contains("charset=\"utf-8\""))

        // 2. Import a multi-file directory bundle
        let bookFolder = stagingDir.appendingPathComponent("MyBook", isDirectory: true)
        try FileManager.default.createDirectory(at: bookFolder, withIntermediateDirectories: true)
        try "<html><head><title>第一章</title></head><body><a href='ch2.html'>下一章</a></body></html>"
            .write(to: bookFolder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try "<html><head><title>第二章</title></head><body>正文内容</body></html>"
            .write(to: bookFolder.appendingPathComponent("ch2.html"), atomically: true, encoding: .utf8)

        let bookRecord = try store.importItem(from: bookFolder)
        XCTAssertEqual(bookRecord.title, "第一章")
        XCTAssertEqual(bookRecord.entryRelativePath, "index.html")
        XCTAssertNil(bookRecord.normalizedEntryRelativePath) // Pure UTF-8 requires zero duplicate copy!

        // 3. Test mutations & disk persistence reload
        store.togglePin(id: imported.id)
        store.updateReadingProgress(id: imported.id, progress: 0.64)
        store.renameDocument(id: bookRecord.id, newTitle: "精装合集")

        let reloadedStore = LibraryStore(rootDirectoryURL: storeRoot)
        let sorted = reloadedStore.filteredDocuments(sortOrder: .recent)
        XCTAssertEqual(sorted.count, 2)
        XCTAssertEqual(sorted.first?.id, imported.id) // Pinned item comes first
        XCTAssertEqual(sorted.first?.progressPercentage, 64)
        XCTAssertEqual(sorted.last?.title, "精装合集")

        let searchHits = reloadedStore.filteredDocuments(searchQuery: "精装")
        XCTAssertEqual(searchHits.count, 1)
        XCTAssertEqual(searchHits.first?.id, bookRecord.id)

        // 4. Delete cleans up sandbox directory
        reloadedStore.deleteDocument(id: imported.id)
        XCTAssertEqual(reloadedStore.documents.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: resolved.readAccessDirectoryURL.path))
    }
}
