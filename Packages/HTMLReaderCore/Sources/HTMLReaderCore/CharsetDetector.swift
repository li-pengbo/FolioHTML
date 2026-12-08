import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif
#if canImport(Glibc)
import Glibc
#endif

/// Detected character encoding of an HTML document.
public enum DetectedCharset: String, Equatable, Sendable {
    case utf8 = "utf-8"
    case utf16LE = "utf-16le"
    case utf16BE = "utf-16be"
    case gb18030 = "gb18030"
    case big5 = "big5"
    case shiftJIS = "shift_jis"
    case windows1252 = "windows-1252"
    case isoLatin1 = "iso-8859-1"

    public var isUTF8Compatible: Bool {
        self == .utf8
    }
}

/// Inspects HTML byte streams to determine encoding and normalize legacy encodings to UTF-8.
public enum CharsetDetector {
    public struct DecodeResult: Equatable, Sendable {
        public let text: String
        public let charset: DetectedCharset
        public let hadLegacyMetaCharset: Bool

        public init(text: String, charset: DetectedCharset, hadLegacyMetaCharset: Bool) {
            self.text = text
            self.charset = charset
            self.hadLegacyMetaCharset = hadLegacyMetaCharset
        }
    }

    /// Inspects raw HTML data and decodes it reliably into a Swift `String`.
    public static func decodeHTMLData(_ data: Data) -> DecodeResult {
        if data.isEmpty {
            return DecodeResult(text: "", charset: .utf8, hadLegacyMetaCharset: false)
        }

        // 1. Check Byte Order Mark (BOM)
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            let body = data.dropFirst(3)
            if let str = String(data: body, encoding: .utf8) {
                let declared = extractDeclaredCharset(fromHeaderBytes: body.prefix(8192))
                let legacyMeta = declared != nil && declared != .utf8
                return DecodeResult(text: str, charset: .utf8, hadLegacyMetaCharset: legacyMeta)
            }
        }
        if data.starts(with: [0xFF, 0xFE]) {
            if let str = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) {
                return DecodeResult(text: str, charset: .utf16LE, hadLegacyMetaCharset: true)
            }
        }
        if data.starts(with: [0xFE, 0xFF]) {
            if let str = String(data: data.dropFirst(2), encoding: .utf16BigEndian) {
                return DecodeResult(text: str, charset: .utf16BE, hadLegacyMetaCharset: true)
            }
        }

        // 2. Inspect <meta charset="..."> in the first 8 KB (ASCII-compatible prefix)
        let headerSlice = data.prefix(8192)
        let declaredCharset = extractDeclaredCharset(fromHeaderBytes: headerSlice)

        // If declared charset is explicitly legacy (e.g. GBK / GB2312 / Big5), try it first,
        // unless the bytes are actually valid UTF-8 (some tools convert to UTF-8 without updating meta!).
        if let declared = declaredCharset, declared != .utf8 {
            if let utf8Str = String(data: data, encoding: .utf8) {
                // Valid UTF-8 bytes, but has a stale <meta charset="gbk"> tag that would confuse WKWebView!
                return DecodeResult(text: utf8Str, charset: .utf8, hadLegacyMetaCharset: true)
            }
            if let decoded = decode(data: data, using: declared) {
                return DecodeResult(text: decoded, charset: declared, hadLegacyMetaCharset: true)
            }
        }

        // 3. Try strict UTF-8 (covers 95%+ of modern HTML documents)
        if let utf8Str = String(data: data, encoding: .utf8) {
            return DecodeResult(text: utf8Str, charset: .utf8, hadLegacyMetaCharset: false)
        }

        // 4. Heuristic fallbacks prioritizing Chinese (GB18030 covers GBK & GB2312, then Big5), Japanese, and Western
        let fallbacks: [DetectedCharset] = [.gb18030, .big5, .shiftJIS, .windows1252, .isoLatin1]
        for candidate in fallbacks {
            if let decoded = decode(data: data, using: candidate) {
                return DecodeResult(text: decoded, charset: candidate, hadLegacyMetaCharset: true)
            }
        }

        let lossy = String(decoding: data, as: UTF8.self)
        return DecodeResult(text: lossy, charset: .utf8, hadLegacyMetaCharset: false)
    }

    /// Rewrites legacy `<meta charset="...">` or `content="text/html; charset=..."` declarations to `utf-8`,
    /// or injects `<meta charset="utf-8">` into `<head>` if none is present.
    public static func normalizeMetaCharsetToUTF8(_ html: String) -> String {
        var result = html

        // Replace <meta charset="xxx">
        if let metaCharsetRegex = try? NSRegularExpression(
            pattern: #"(<meta\b[^>]*?\bcharset\s*=\s*["']?)([A-Za-z0-9_\-]+)(["']?[^>]*>)"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            if metaCharsetRegex.firstMatch(in: result, options: [], range: range) != nil {
                result = metaCharsetRegex.stringByReplacingMatches(
                    in: result,
                    options: [],
                    range: range,
                    withTemplate: "$1utf-8$3"
                )
                return result
            }
        }

        // Inject <meta charset="utf-8"> right after <head...> if missing
        if let headRegex = try? NSRegularExpression(
            pattern: #"(<head\b[^>]*>)"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            if headRegex.firstMatch(in: result, options: [], range: range) != nil {
                return headRegex.stringByReplacingMatches(
                    in: result,
                    options: [],
                    range: range,
                    withTemplate: "$1<meta charset=\"utf-8\">"
                )
            }
        }

        return "<meta charset=\"utf-8\">\n" + result
    }

    /// Parses `<meta charset="...">` or `<meta http-equiv="content-type" content="...charset=...">`
    /// from the leading ASCII bytes of an HTML file.
    public static func extractDeclaredCharset(fromHeaderBytes bytes: Data) -> DetectedCharset? {
        let asciiBytes = bytes.map { ($0 >= 0x09 && $0 < 0x80) ? $0 : UInt8(0x20) }
        let asciiHeader = String(decoding: asciiBytes, as: UTF8.self)
        let pattern = #"<meta\b[^>]*?\bcharset\s*=\s*["']?\s*([A-Za-z0-9_\-]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(asciiHeader.startIndex..<asciiHeader.endIndex, in: asciiHeader)
        guard let match = regex.firstMatch(in: asciiHeader, options: [], range: nsRange),
              match.numberOfRanges >= 2,
              let captureRange = Range(match.range(at: 1), in: asciiHeader)
        else {
            return nil
        }
        let rawLabel = asciiHeader[captureRange].lowercased()
        return mapCharsetLabel(rawLabel)
    }

    public static func mapCharsetLabel(_ label: String) -> DetectedCharset? {
        let cleaned = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch cleaned {
        case "utf-8", "utf8":
            return .utf8
        case "utf-16le":
            return .utf16LE
        case "utf-16be", "utf-16":
            return .utf16BE
        case "gb18030", "gbk", "gb2312", "gb_2312", "gb_2312-80", "chinese", "csgb2312", "x-gbk":
            return .gb18030
        case "big5", "big5-hkscs", "cn-big5", "x-x-big5":
            return .big5
        case "shift_jis", "shift-jis", "sjis", "ms_kanji", "csshiftjis", "x-sjis":
            return .shiftJIS
        case "windows-1252", "cp1252", "x-cp1252":
            return .windows1252
        case "iso-8859-1", "latin1", "iso8859-1":
            return .isoLatin1
        default:
            return nil
        }
    }

    private static func decode(data: Data, using charset: DetectedCharset) -> String? {
        switch charset {
        case .utf8:
            return String(data: data, encoding: .utf8)
        case .utf16LE:
            return String(data: data, encoding: .utf16LittleEndian)
        case .utf16BE:
            return String(data: data, encoding: .utf16BigEndian)
        case .shiftJIS:
            return String(data: data, encoding: .shiftJIS)
        case .windows1252:
            return String(data: data, encoding: .windowsCP1252)
        case .isoLatin1:
            return String(data: data, encoding: .isoLatin1)
        case .gb18030:
            return decodeExtendedEncoding(data: data, iconvName: "GB18030", cfEncodingHex: 0x0632)
        case .big5:
            return decodeExtendedEncoding(data: data, iconvName: "BIG5", cfEncodingHex: 0x0A06)
        }
    }

    private static func decodeExtendedEncoding(data: Data, iconvName: String, cfEncodingHex: UInt32) -> String? {
        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
        let cfEnc = CFStringEncoding(cfEncodingHex)
        let nsEnc = CFStringConvertEncodingToNSStringEncoding(cfEnc)
        let encoding = String.Encoding(rawValue: nsEnc)
        return String(data: data, encoding: encoding)
        #elseif canImport(Glibc)
        return decodeWithIconv(data: data, fromEncoding: iconvName)
        #else
        return nil
        #endif
    }

    #if canImport(Glibc)
    private static func decodeWithIconv(data: Data, fromEncoding: String) -> String? {
        let cd = iconv_open("UTF-8", fromEncoding)
        if cd == iconv_t(bitPattern: -1) {
            return nil
        }
        defer { iconv_close(cd) }

        var outputBytes = [UInt8](repeating: 0, count: max(data.count * 4, 64))
        let convertedCount: Int? = data.withUnsafeBytes { rawBuffer -> Int? in
            guard let baseAddress = rawBuffer.baseAddress else { return 0 }
            var inPtr: UnsafeMutablePointer<CChar>? = UnsafeMutablePointer(
                mutating: baseAddress.assumingMemoryBound(to: CChar.self)
            )
            var inBytesLeft = rawBuffer.count

            return outputBytes.withUnsafeMutableBytes { outRaw -> Int? in
                guard let outBase = outRaw.baseAddress else { return nil }
                var outPtr: UnsafeMutablePointer<CChar>? = outBase.assumingMemoryBound(to: CChar.self)
                var outBytesLeft = outRaw.count

                let status = iconv(cd, &inPtr, &inBytesLeft, &outPtr, &outBytesLeft)
                if status == -1 || inBytesLeft != 0 {
                    return nil
                }
                return outRaw.count - outBytesLeft
            }
        }

        guard let finalCount = convertedCount else { return nil }
        return String(bytes: outputBytes.prefix(finalCount), encoding: .utf8)
    }
    #endif
}
