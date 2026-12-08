import Foundation

/// Color theme aligned with Apple Books & Safari Reader aesthetics.
public enum ReaderTheme: String, Codable, CaseIterable, Sendable {
    case system
    case paper
    case sepia
    case night

    public struct Palette: Equatable, Sendable {
        public let backgroundHex: String
        public let textHex: String
        public let secondaryTextHex: String
        public let surfaceHex: String
        public let borderHex: String
        public let linkHex: String
        public let isDark: Bool

        public init(
            backgroundHex: String,
            textHex: String,
            secondaryTextHex: String,
            surfaceHex: String,
            borderHex: String,
            linkHex: String,
            isDark: Bool
        ) {
            self.backgroundHex = backgroundHex
            self.textHex = textHex
            self.secondaryTextHex = secondaryTextHex
            self.surfaceHex = surfaceHex
            self.borderHex = borderHex
            self.linkHex = linkHex
            self.isDark = isDark
        }
    }

    public func resolvedPalette(systemIsDark: Bool) -> Palette {
        switch self {
        case .system:
            return systemIsDark
                ? ReaderTheme.night.resolvedPalette(systemIsDark: true)
                : ReaderTheme.paper.resolvedPalette(systemIsDark: false)
        case .paper:
            return Palette(
                backgroundHex: "#FFFFFF",
                textHex: "#1C1C1E",
                secondaryTextHex: "#636366",
                surfaceHex: "#F2F2F7",
                borderHex: "#E5E5EA",
                linkHex: "#0066CC",
                isDark: false
            )
        case .sepia:
            return Palette(
                backgroundHex: "#F7F1E5",
                textHex: "#362E25",
                secondaryTextHex: "#7A6E5D",
                surfaceHex: "#EFE6D5",
                borderHex: "#DFD3BE",
                linkHex: "#8C4A1C",
                isDark: false
            )
        case .night:
            return Palette(
                backgroundHex: "#141416",
                textHex: "#E2E2E6",
                secondaryTextHex: "#98989F",
                surfaceHex: "#1F1F23",
                borderHex: "#2E2E34",
                linkHex: "#5EA8FF",
                isDark: true
            )
        }
    }
}

/// Controls whether the document preserves original CSS or applies clean reader typography.
public enum ReaderLayoutMode: String, Codable, CaseIterable, Sendable {
    /// Preserves the author's original CSS while optionally adapting viewport and font scale.
    case original
    /// Applies clean, Apple Books-inspired typography, line-height, and comfortable margins.
    case cleanReader
}

/// Font family choice used in clean reader mode (and fallback font preference).
public enum ReaderFontFamily: String, Codable, CaseIterable, Sendable {
    case sansSerif
    case serif
    case monospace

    public var cssStack: String {
        switch self {
        case .sansSerif:
            return "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Hiragino Sans GB', 'Helvetica Neue', sans-serif"
        case .serif:
            return "'New York', 'Songti SC', 'STSong', Georgia, 'Times New Roman', serif"
        case .monospace:
            return "'SF Mono', Menlo, Monaco, 'PingFang SC', monospace"
        }
    }
}

/// User-configurable reading preferences persisted across launches.
public struct ReadingPreferences: Codable, Equatable, Sendable {
    public static let minFontScale: Double = 0.75
    public static let maxFontScale: Double = 2.00
    public static let fontScaleStep: Double = 0.10

    public var theme: ReaderTheme
    public var layoutMode: ReaderLayoutMode
    public var fontFamily: ReaderFontFamily
    /// Multiplier from 0.75 (75%) to 2.00 (200%).
    public var fontScale: Double
    /// Injects responsive mobile viewport & prevents horizontal overflow on desktop HTML pages.
    public var mobileViewportFit: Bool
    /// Controls whether external HTTP/HTTPS subresources (images, scripts, styles) are allowed.
    public var allowRemoteResources: Bool

    public init(
        theme: ReaderTheme = .system,
        layoutMode: ReaderLayoutMode = .original,
        fontFamily: ReaderFontFamily = .sansSerif,
        fontScale: Double = 1.0,
        mobileViewportFit: Bool = true,
        allowRemoteResources: Bool = false
    ) {
        self.theme = theme
        self.layoutMode = layoutMode
        self.fontFamily = fontFamily
        self.fontScale = Self.clampScale(fontScale)
        self.mobileViewportFit = mobileViewportFit
        self.allowRemoteResources = allowRemoteResources
    }

    public var fontScalePercentage: Int {
        Int((fontScale * 100.0).rounded())
    }

    public mutating func increaseFontScale() {
        fontScale = Self.clampScale(fontScale + Self.fontScaleStep)
    }

    public mutating func decreaseFontScale() {
        fontScale = Self.clampScale(fontScale - Self.fontScaleStep)
    }

    public mutating func resetFontScale() {
        fontScale = 1.0
    }

    public static func clampScale(_ value: Double) -> Double {
        let clamped = min(max(value, minFontScale), maxFontScale)
        return (clamped * 20.0).rounded() / 20.0
    }
}
