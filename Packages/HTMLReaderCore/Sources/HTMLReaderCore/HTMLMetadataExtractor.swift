import Foundation

/// Represents a heading entry in an HTML document's Table of Contents.
public struct OutlineItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    /// Heading depth from 1 (`<h1>`) to 4 (`<h4>`).
    public let level: Int
    /// Fractional vertical offset (0.0 ... 1.0) in the rendered page when reported by WebKit.
    public let offsetRatio: Double

    public init(id: String, title: String, level: Int, offsetRatio: Double = 0.0) {
        self.id = id
        self.title = title
        self.level = min(max(level, 1), 6)
        self.offsetRatio = offsetRatio
    }
}

/// Summary metadata extracted from an HTML file upon import or inspection.
public struct HTMLDocumentMetadata: Equatable, Sendable {
    public let title: String?
    public let excerpt: String
    public let hasViewportMeta: Bool
    public let detectedCharset: DetectedCharset
    public let outlinePreview: [OutlineItem]

    public init(
        title: String?,
        excerpt: String,
        hasViewportMeta: Bool,
        detectedCharset: DetectedCharset,
        outlinePreview: [OutlineItem]
    ) {
        self.title = title
        self.excerpt = excerpt
        self.hasViewportMeta = hasViewportMeta
        self.detectedCharset = detectedCharset
        self.outlinePreview = outlinePreview
    }
}

/// Fast, dependency-free HTML metadata and text snippet extractor designed for responsive imports.
public enum HTMLMetadataExtractor {
    /// Inspects up to `maxInspectionBytes` (default 128 KB) so importing even a 50 MB SingleFile
    /// HTML archive extracts its title and summary instantaneously.
    public static func inspect(data: Data, fallbackTitle: String? = nil, maxInspectionBytes: Int = 131_072) -> HTMLDocumentMetadata {
        let slice = data.count > maxInspectionBytes ? Data(data.prefix(maxInspectionBytes)) : data
        let decoded = sampleDecode(slice)
        let html = decoded.text

        let extractedTitle = extractTitle(from: html)
            ?? extractFirstHeading(from: html)
            ?? fallbackTitle
        let excerpt = extractExcerpt(from: html, maxLength: 140)
        let hasViewport = detectViewportMeta(in: html)
        let outline = extractStaticOutline(from: html, maxItems: 50)

        return HTMLDocumentMetadata(
            title: extractedTitle,
            excerpt: excerpt,
            hasViewportMeta: hasViewport,
            detectedCharset: decoded.charset,
            outlinePreview: outline
        )
    }

    public static func extractTitle(from html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<title\b[^>]*>([\s\S]*?)</title>"#,
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range),
              match.numberOfRanges >= 2,
              let contentRange = Range(match.range(at: 1), in: html)
        else {
            return nil
        }
        let cleaned = cleanHTMLText(String(html[contentRange]))
        return cleaned.isEmpty ? nil : cleaned
    }

    public static func extractFirstHeading(from html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"<h[1-2]\b[^>]*>([\s\S]*?)</h[1-2]>"#,
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range),
              match.numberOfRanges >= 2,
              let contentRange = Range(match.range(at: 1), in: html)
        else {
            return nil
        }
        let cleaned = cleanHTMLText(String(html[contentRange]))
        return cleaned.isEmpty ? nil : cleaned
    }

    public static func detectViewportMeta(in html: String) -> Bool {
        guard let regex = try? NSRegularExpression(
            pattern: #"<meta\b[^>]*?\bname\s*=\s*["']viewport["'][^>]*>"#,
            options: [.caseInsensitive]
        ) else {
            return false
        }
        let headerEnd = html.index(html.startIndex, offsetBy: min(html.count, 16_384))
        let range = NSRange(html.startIndex..<headerEnd, in: html)
        return regex.firstMatch(in: html, options: [], range: range) != nil
    }

    public static func extractStaticOutline(from html: String, maxItems: Int = 100) -> [OutlineItem] {
        // Strip script/style blocks first so we don't match template literals inside JS
        let stripped = stripNonVisibleBlocks(from: html)
        guard let regex = try? NSRegularExpression(
            pattern: #"<h([1-4])\b([^>]*)>([\s\S]*?)</h\1>"#,
            options: [.caseInsensitive]
        ) else {
            return []
        }

        let range = NSRange(stripped.startIndex..<stripped.endIndex, in: stripped)
        let matches = regex.matches(in: stripped, options: [], range: range)

        var items: [OutlineItem] = []
        items.reserveCapacity(min(matches.count, maxItems))

        for (index, match) in matches.enumerated() {
            if items.count >= maxItems { break }
            guard match.numberOfRanges >= 4,
                  let levelRange = Range(match.range(at: 1), in: stripped),
                  let attrsRange = Range(match.range(at: 2), in: stripped),
                  let innerRange = Range(match.range(at: 3), in: stripped),
                  let level = Int(stripped[levelRange])
            else {
                continue
            }

            let title = cleanHTMLText(String(stripped[innerRange]))
            guard !title.isEmpty else { continue }

            let attrs = String(stripped[attrsRange])
            let existingID = extractAttribute(named: "id", from: attrs)
            let itemID = (existingID?.isEmpty == false) ? existingID! : "folio-heading-\(index)"
            items.append(OutlineItem(id: itemID, title: title, level: level))
        }

        return items
    }

    public static func extractExcerpt(from html: String, maxLength: Int = 140) -> String {
        // Focus on <body> if present so <head> metadata doesn't pollute the excerpt
        let bodySubstring: String
        if let bodyRange = html.range(of: "<body", options: .caseInsensitive) {
            bodySubstring = String(html[bodyRange.lowerBound...])
        } else {
            bodySubstring = html
        }

        let withoutBlocks = stripNonVisibleBlocks(from: bodySubstring)
        // Remove title/h1 if it's the very beginning so excerpt adds useful context
        let withoutFirstH1: String
        if let h1Regex = try? NSRegularExpression(pattern: #"<h1\b[^>]*>[\s\S]*?</h1>"#, options: [.caseInsensitive]) {
            let range = NSRange(withoutBlocks.startIndex..<withoutBlocks.endIndex, in: withoutBlocks)
            withoutFirstH1 = h1Regex.stringByReplacingMatches(in: withoutBlocks, options: [], range: range, withTemplate: " ")
        } else {
            withoutFirstH1 = withoutBlocks
        }

        let plain = cleanHTMLText(withoutFirstH1)
        guard plain.count > maxLength else {
            return plain
        }
        let endIdx = plain.index(plain.startIndex, offsetBy: maxLength)
        return String(plain[..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    public static func cleanHTMLText(_ rawHTMLFragment: String) -> String {
        var text = rawHTMLFragment
        if let tagRegex = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: []) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = tagRegex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        text = decodeHTMLEntities(text)
        let components = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return components.joined(separator: " ")
    }

    public static func decodeHTMLEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var result = input
        let namedEntities: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&hellip;", "…"),
            ("&ldquo;", "“"),
            ("&rdquo;", "”"),
            ("&lsquo;", "‘"),
            ("&rsquo;", "’"),
            ("&copy;", "©"),
            ("&middot;", "·")
        ]
        for (entity, replacement) in namedEntities {
            result = result.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }

        // Numeric entities &#1234; and &#x1F600;
        if let numRegex = try? NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#, options: []) {
            let matches = numRegex.matches(
                in: result,
                options: [],
                range: NSRange(result.startIndex..<result.endIndex, in: result)
            )
            for match in matches.reversed() {
                guard match.numberOfRanges >= 2,
                      let fullRange = Range(match.range(at: 0), in: result),
                      let codeRange = Range(match.range(at: 1), in: result)
                else { continue }
                let token = String(result[codeRange])
                let codePoint: UInt32?
                if token.lowercased().hasPrefix("x") {
                    codePoint = UInt32(token.dropFirst(), radix: 16)
                } else {
                    codePoint = UInt32(token, radix: 10)
                }
                if let cp = codePoint, let scalar = UnicodeScalar(cp) {
                    result.replaceSubrange(fullRange, with: String(Character(scalar)))
                }
            }
        }
        return result
    }

    private static func stripNonVisibleBlocks(from html: String) -> String {
        var result = html
        let patterns = [
            #"<!--[\s\S]*?-->"#,
            #"<script\b[^>]*>[\s\S]*?</script>"#,
            #"<style\b[^>]*>[\s\S]*?</style>"#,
            #"<noscript\b[^>]*>[\s\S]*?</noscript>"#,
            #"<svg\b[^>]*>[\s\S]*?</svg>"#,
            #"<head\b[^>]*>[\s\S]*?</head>"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: " ")
            }
        }
        return result
    }

    private static func extractAttribute(named name: String, from attributes: String) -> String? {
        let pattern = "\\b\(NSRegularExpression.escapedPattern(for: name))\\s*=\\s*[\"']([^\"']+)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(attributes.startIndex..<attributes.endIndex, in: attributes)
        guard let match = regex.firstMatch(in: attributes, options: [], range: range),
              match.numberOfRanges >= 2,
              let valueRange = Range(match.range(at: 1), in: attributes)
        else {
            return nil
        }
        return String(attributes[valueRange])
    }

    /// Safely decodes a prefix slice even if the slice boundary cut a multi-byte UTF-8 or GB18030 sequence at the very end.
    private static func sampleDecode(_ slice: Data) -> CharsetDetector.DecodeResult {
        for trim in 0...min(4, slice.count) {
            let candidate = slice.dropLast(trim)
            if trim > 0 {
                if let str = String(data: candidate, encoding: .utf8) {
                    let declared = CharsetDetector.extractDeclaredCharset(fromHeaderBytes: candidate.prefix(8192))
                    return CharsetDetector.DecodeResult(
                        text: str,
                        charset: .utf8,
                        hadLegacyMetaCharset: declared != nil && declared != .utf8
                    )
                }
            } else {
                let res = CharsetDetector.decodeHTMLData(Data(candidate))
                // If decodeHTMLData fell back only because the last byte of a truncated UTF-8 chunk was cut, keep checking trim 1..3
                if res.charset == .utf8 || slice.count < 1024 {
                    return res
                }
            }
        }
        return CharsetDetector.decodeHTMLData(Data(slice.dropLast(min(3, slice.count))))
    }
}
