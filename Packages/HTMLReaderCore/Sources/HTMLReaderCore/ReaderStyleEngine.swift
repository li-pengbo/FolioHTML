import Foundation

/// Generates dynamic CSS, JavaScript bridge scripts, and WebKit Content Blocker rules
/// for smooth, flicker-free reading inside `WKWebView`.
public enum ReaderStyleEngine {
    /// Generates the CSS injected into `<style id="__folio-reader-style">` based on current preferences.
    public static func generateCSS(preferences: ReadingPreferences, systemIsDark: Bool) -> String {
        let palette = preferences.theme.resolvedPalette(systemIsDark: systemIsDark)
        let scale = String(format: "%.2f", preferences.fontScale)
        let scalePercent = preferences.fontScalePercentage
        let colorScheme = palette.isDark ? "dark" : "light"

        var rules: [String] = []

        // Root variables & color-scheme hint so pages with native @media (prefers-color-scheme: dark) adapt automatically
        rules.append("""
        :root {
            color-scheme: \(colorScheme);
            --folio-bg: \(palette.backgroundHex);
            --folio-fg: \(palette.textHex);
            --folio-fg-muted: \(palette.secondaryTextHex);
            --folio-surface: \(palette.surfaceHex);
            --folio-border: \(palette.borderHex);
            --folio-link: \(palette.linkHex);
            --folio-scale: \(scale);
        }
        """)

        // Prevent horizontal page breakage when mobileViewportFit is active
        if preferences.mobileViewportFit {
            rules.append("""
            html {
                -webkit-text-size-adjust: \(scalePercent)% !important;
                text-size-adjust: \(scalePercent)% !important;
                overflow-x: hidden;
            }
            body {
                overflow-x: hidden;
                word-wrap: break-word;
                overflow-wrap: break-word;
                padding-bottom: max(76px, calc(env(safe-area-inset-bottom, 20px) + 52px));
            }
            img, video, canvas, svg, iframe {
                max-width: 100% !important;
                height: auto !important;
            }
            pre, table {
                max-width: 100% !important;
                overflow-x: auto !important;
                -webkit-overflow-scrolling: touch;
            }
            """)
        } else if preferences.fontScale != 1.0 {
            rules.append("""
            html {
                -webkit-text-size-adjust: \(scalePercent)% !important;
                text-size-adjust: \(scalePercent)% !important;
            }
            """)
        }

        switch preferences.layoutMode {
        case .original:
            // In original mode, keep light/paper HTML completely faithful to author styling,
            // and apply gentle surface & text adaptation only when Sepia or Night theme is active.
            if preferences.theme == .sepia || palette.isDark {
                rules.append("""
                html, body {
                    background-color: var(--folio-bg) !important;
                    color: var(--folio-fg) !important;
                }
                body :not(pre):not(code):not(a):not(mark.__folio-find-hit) {
                    border-color: var(--folio-border);
                }
                a, a:visited {
                    color: var(--folio-link) !important;
                }
                """)
            }
            if preferences.fontScale != 1.0 {
                rules.append("""
                body {
                    zoom: \(scale);
                }
                """)
            }

        case .cleanReader:
            rules.append("""
            html, body {
                background-color: var(--folio-bg) !important;
                color: var(--folio-fg) !important;
                font-family: \(preferences.fontFamily.cssStack) !important;
                font-size: calc(17px * var(--folio-scale)) !important;
                line-height: 1.78 !important;
                letter-spacing: 0.012em !important;
                margin: 0 !important;
                padding: 0 !important;
                -webkit-font-smoothing: antialiased;
            }
            body {
                max-width: 44rem !important;
                margin-left: auto !important;
                margin-right: auto !important;
                padding: 20px 20px 96px 20px !important;
                box-sizing: border-box !important;
            }
            p, li, dd, blockquote {
                font-family: inherit !important;
                line-height: 1.78 !important;
                color: var(--folio-fg) !important;
            }
            p {
                margin-top: 0 !important;
                margin-bottom: 1.15em !important;
            }
            h1, h2, h3, h4, h5, h6 {
                font-family: inherit !important;
                color: var(--folio-fg) !important;
                line-height: 1.35 !important;
                margin-top: 1.6em !important;
                margin-bottom: 0.65em !important;
                font-weight: 650 !important;
            }
            h1 { font-size: 1.65em !important; margin-top: 0.5em !important; }
            h2 { font-size: 1.38em !important; }
            h3 { font-size: 1.18em !important; }
            h4 { font-size: 1.05em !important; }
            a, a:visited {
                color: var(--folio-link) !important;
                text-decoration-thickness: 1px;
                text-underline-offset: 3px;
            }
            blockquote {
                margin: 1.25em 0 !important;
                padding: 0.6em 1em !important;
                border-left: 3px solid var(--folio-link) !important;
                background-color: var(--folio-surface) !important;
                border-radius: 0 8px 8px 0 !important;
                color: var(--folio-fg-muted) !important;
            }
            pre, code, kbd, samp {
                font-family: 'SF Mono', Menlo, Monaco, monospace !important;
                font-size: 0.9em !important;
            }
            pre {
                background-color: var(--folio-surface) !important;
                border: 1px solid var(--folio-border) !important;
                border-radius: 10px !important;
                padding: 14px 16px !important;
                line-height: 1.55 !important;
                overflow-x: auto !important;
            }
            :not(pre) > code {
                background-color: var(--folio-surface) !important;
                padding: 0.15em 0.4em !important;
                border-radius: 5px !important;
            }
            table {
                display: block !important;
                width: 100% !important;
                overflow-x: auto !important;
                border-collapse: collapse !important;
                margin: 1.25em 0 !important;
                font-size: 0.92em !important;
            }
            th, td {
                border: 1px solid var(--folio-border) !important;
                padding: 8px 12px !important;
                text-align: left;
            }
            th {
                background-color: var(--folio-surface) !important;
            }
            hr {
                border: none !important;
                border-top: 1px solid var(--folio-border) !important;
                margin: 2em 0 !important;
            }
            img {
                border-radius: 8px;
            }
            """)
        }

        // Find-in-page highlight styles (shared across all modes)
        rules.append("""
        mark.__folio-find-hit {
            background-color: rgba(255, 214, 10, 0.42) !important;
            color: inherit !important;
            padding: 1px 0 !important;
            border-radius: 3px !important;
        }
        mark.__folio-find-hit.__folio-find-active {
            background-color: #FF9F0A !important;
            color: #000000 !important;
            box-shadow: 0 0 0 2px rgba(255, 159, 10, 0.35) !important;
        }
        """)

        return rules.joined(separator: "\n")
    }

    /// Generates a JavaScript call expression to update CSS and viewport settings live without reloading the page.
    public static func liveStyleUpdateJS(preferences: ReadingPreferences, systemIsDark: Bool) -> String {
        let css = generateCSS(preferences: preferences, systemIsDark: systemIsDark)
        let encodedCSS = jsonQuotedString(css)
        let mobileFit = preferences.mobileViewportFit ? "true" : "false"
        return "window.__folioReader && window.__folioReader.applyStyle(\(encodedCSS), \(mobileFit));"
    }

    /// JavaScript user script injected at document end to wire TOC extraction, scroll progress,
    /// mobile viewport fitting, tap/chrome gestures, and in-page search.
    public static func bootstrapUserScript(initialCSS: String, mobileViewportFit: Bool) -> String {
        let encodedCSS = jsonQuotedString(initialCSS)
        let mobileFitLiteral = mobileViewportFit ? "true" : "false"

        return """
        (function() {
            if (window.__folioReader) {
                window.__folioReader.applyStyle(\(encodedCSS), \(mobileFitLiteral));
                return;
            }

            function post(type, payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.folioBridge) {
                        window.webkit.messageHandlers.folioBridge.postMessage(Object.assign({ type: type }, payload || {}));
                    }
                } catch (_) {}
            }

            function ensureViewport(enableFit) {
                var head = document.head || document.documentElement;
                if (!head) return;
                var existing = document.querySelector('meta[name="viewport"]');
                if (enableFit) {
                    if (!existing) {
                        var meta = document.createElement('meta');
                        meta.name = 'viewport';
                        meta.id = '__folio-viewport';
                        meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=5.0';
                        head.appendChild(meta);
                    }
                } else {
                    var injected = document.getElementById('__folio-viewport');
                    if (injected && injected.parentNode) {
                        injected.parentNode.removeChild(injected);
                    }
                }
            }

            function applyStyle(cssText, enableFit) {
                ensureViewport(enableFit);
                var head = document.head || document.documentElement;
                if (!head) return;
                var styleEl = document.getElementById('__folio-reader-style');
                if (!styleEl) {
                    styleEl = document.createElement('style');
                    styleEl.id = '__folio-reader-style';
                    head.appendChild(styleEl);
                }
                styleEl.textContent = cssText;
            }

            function maxScrollableY() {
                var doc = document.documentElement;
                var body = document.body;
                var scrollHeight = Math.max(
                    doc ? doc.scrollHeight : 0,
                    body ? body.scrollHeight : 0
                );
                return Math.max(1, scrollHeight - window.innerHeight);
            }

            function currentScrollRatio() {
                var maxY = maxScrollableY();
                if (maxY <= 1) return 0;
                return Math.min(1, Math.max(0, window.scrollY / maxY));
            }

            var cachedHeadings = [];

            function extractOutline() {
                var nodes = document.querySelectorAll('h1, h2, h3, h4');
                var items = [];
                var maxY = maxScrollableY();
                cachedHeadings = [];
                for (var i = 0; i < nodes.length && items.length < 200; i++) {
                    var el = nodes[i];
                    var title = (el.innerText || el.textContent || '').replace(/\\s+/g, ' ').trim();
                    if (!title) continue;
                    if (!el.id) {
                        el.id = 'folio-heading-' + i;
                    }
                    var level = parseInt(el.tagName.substring(1), 10) || 1;
                    var rect = el.getBoundingClientRect();
                    var absTop = rect.top + window.scrollY;
                    var ratio = Math.min(1, Math.max(0, absTop / maxY));
                    items.push({
                        id: el.id,
                        title: title,
                        level: level,
                        offsetRatio: ratio
                    });
                    cachedHeadings.push(el);
                }
                return items;
            }

            function activeHeadingID() {
                if (!cachedHeadings.length) return null;
                var threshold = window.scrollY + 96;
                var active = cachedHeadings[0].id;
                for (var i = 0; i < cachedHeadings.length; i++) {
                    var top = cachedHeadings[i].getBoundingClientRect().top + window.scrollY;
                    if (top <= threshold) {
                        active = cachedHeadings[i].id;
                    } else {
                        break;
                    }
                }
                return active;
            }

            function scrollToHeading(id) {
                var target = document.getElementById(id);
                if (!target) return false;
                var y = target.getBoundingClientRect().top + window.scrollY - 24;
                window.scrollTo({ top: Math.max(0, y), behavior: 'smooth' });
                return true;
            }

            function restoreScrollProgress(ratio) {
                var clamped = Math.min(1, Math.max(0, Number(ratio) || 0));
                if (clamped <= 0.001) return;
                var apply = function() {
                    var y = clamped * maxScrollableY();
                    window.scrollTo(0, y);
                };
                apply();
                setTimeout(apply, 120);
            }

            // Lightweight DOM text highlighter for Find-in-Page
            var findHits = [];
            var findIndex = -1;

            function clearFind() {
                for (var i = 0; i < findHits.length; i++) {
                    var mark = findHits[i];
                    var parent = mark.parentNode;
                    if (parent) {
                        parent.replaceChild(document.createTextNode(mark.textContent), mark);
                        parent.normalize();
                    }
                }
                findHits = [];
                findIndex = -1;
                post('findResult', { count: 0, activeIndex: 0 });
            }

            function activateFindHit(idx) {
                if (!findHits.length) {
                    post('findResult', { count: 0, activeIndex: 0 });
                    return;
                }
                for (var i = 0; i < findHits.length; i++) {
                    findHits[i].classList.remove('__folio-find-active');
                }
                findIndex = ((idx % findHits.length) + findHits.length) % findHits.length;
                var active = findHits[findIndex];
                active.classList.add('__folio-find-active');
                active.scrollIntoView({ behavior: 'smooth', block: 'center' });
                post('findResult', { count: findHits.length, activeIndex: findIndex + 1 });
            }

            function findInPage(query) {
                clearFind();
                var q = (query || '').trim();
                if (!q || !document.body) return;
                var qLower = q.toLowerCase();
                var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
                    acceptNode: function(node) {
                        if (!node.nodeValue || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
                        var p = node.parentElement;
                        if (!p) return NodeFilter.FILTER_REJECT;
                        var tag = p.tagName;
                        if (tag === 'SCRIPT' || tag === 'STYLE' || tag === 'NOSCRIPT' || tag === 'MARK') {
                            return NodeFilter.FILTER_REJECT;
                        }
                        return NodeFilter.FILTER_ACCEPT;
                    }
                });

                var textNodes = [];
                while (walker.nextNode()) {
                    textNodes.push(walker.currentNode);
                }

                for (var i = 0; i < textNodes.length && findHits.length < 500; i++) {
                    var node = textNodes[i];
                    var text = node.nodeValue;
                    var lower = text.toLowerCase();
                    var pos = lower.indexOf(qLower);
                    if (pos === -1) continue;

                    var frag = document.createDocumentFragment();
                    var lastIdx = 0;
                    while (pos !== -1 && findHits.length < 500) {
                        if (pos > lastIdx) {
                            frag.appendChild(document.createTextNode(text.slice(lastIdx, pos)));
                        }
                        var mark = document.createElement('mark');
                        mark.className = '__folio-find-hit';
                        mark.textContent = text.slice(pos, pos + q.length);
                        frag.appendChild(mark);
                        findHits.push(mark);
                        lastIdx = pos + q.length;
                        pos = lower.indexOf(qLower, lastIdx);
                    }
                    if (lastIdx < text.length) {
                        frag.appendChild(document.createTextNode(text.slice(lastIdx)));
                    }
                    if (node.parentNode) {
                        node.parentNode.replaceChild(frag, node);
                    }
                }

                if (findHits.length > 0) {
                    activateFindHit(0);
                } else {
                    post('findResult', { count: 0, activeIndex: 0 });
                }
            }

            var lastReportedY = window.scrollY;
            var scrollTicking = false;

            window.addEventListener('scroll', function() {
                if (scrollTicking) return;
                scrollTicking = true;
                window.requestAnimationFrame(function() {
                    scrollTicking = false;
                    var y = window.scrollY;
                    var delta = y - lastReportedY;
                    var direction = 'none';
                    if (delta > 14 && y > 48) direction = 'down';
                    else if (delta < -14 || y <= 16) direction = 'up';
                    if (direction !== 'none') {
                        lastReportedY = y;
                    }
                    post('scroll', {
                        progress: currentScrollRatio(),
                        direction: direction,
                        activeHeadingID: activeHeadingID()
                    });
                });
            }, { passive: true });

            // Tap on non-interactive empty reading area toggles chrome bars cleanly
            document.addEventListener('click', function(e) {
                var sel = window.getSelection();
                if (sel && sel.toString().length > 0) return;
                var interactive = e.target && e.target.closest
                    ? e.target.closest('a, button, input, textarea, select, summary, details, video, audio, [onclick]')
                    : null;
                if (!interactive) {
                    post('toggleChrome', {});
                }
            }, false);

            window.__folioReader = {
                applyStyle: applyStyle,
                extractOutline: extractOutline,
                scrollToHeading: scrollToHeading,
                restoreScrollProgress: restoreScrollProgress,
                findInPage: findInPage,
                findNext: function() { activateFindHit(findIndex + 1); },
                findPrevious: function() { activateFindHit(findIndex - 1); },
                clearFind: clearFind
            };

            applyStyle(\(encodedCSS), \(mobileFitLiteral));

            function reportReady() {
                var outline = extractOutline();
                post('ready', {
                    title: document.title || '',
                    outline: outline,
                    progress: currentScrollRatio()
                });
            }

            if (document.readyState === 'complete' || document.readyState === 'interactive') {
                setTimeout(reportReady, 30);
            } else {
                document.addEventListener('DOMContentLoaded', reportReady, { once: true });
            }
            window.addEventListener('load', reportReady, { once: true });
        })();
        """
    }

    /// Native WebKit `WKContentRuleList` JSON blocking external HTTP/HTTPS loads
    /// when Offline Pure Mode (`allowRemoteResources == false`) is enabled, preventing
    /// unreachable third-party scripts/CDNs from stalling local HTML rendering.
    public static var offlineContentBlockerJSON: String {
        """
        [
            {
                "trigger": {
                    "url-filter": "^https?://",
                    "resource-type": ["script", "style-sheet", "image", "font", "media", "raw", "svg-document"]
                },
                "action": {
                    "type": "block"
                }
            }
        ]
        """
    }

    private static func jsonQuotedString(_ value: String) -> String {
        if let data = try? JSONEncoder().encode(value),
           let encoded = String(data: data, encoding: .utf8) {
            return encoded
        }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "")
        return "\"\(escaped)\""
    }
}
