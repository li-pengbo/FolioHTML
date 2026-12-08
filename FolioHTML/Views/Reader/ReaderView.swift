import SwiftUI
import SafariServices
import HTMLReaderCore

/// Immersive HTML reader screen with auto-hiding translucent chrome, zero-flash themed canvas,
/// Table of Contents, Find-in-Page, Appearance sheet, and PDF/Print export.
struct ReaderView: View {
    @Bindable var appState: AppState
    let documentID: UUID

    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var webController = ReaderWebController()
    @State private var isChromeVisible: Bool = true
    @State private var showAppearanceSheet: Bool = false
    @State private var showTOCSheet: Bool = false
    @State private var showFindBar: Bool = false
    @State private var findQuery: String = ""
    @State private var exportedPDFURL: URL?
    @State private var isExportingPDF: Bool = false

    private var record: DocumentRecord? {
        appState.document(for: documentID)
    }

    private var effectiveSystemIsDark: Bool {
        systemColorScheme == .dark
    }

    private var activePalette: ReaderTheme.Palette {
        appState.preferences.theme.resolvedPalette(systemIsDark: effectiveSystemIsDark)
    }

    private var preferredSchemeOverride: ColorScheme? {
        switch appState.preferences.theme {
        case .system:
            return nil
        case .paper, .sepia:
            return .light
        case .night:
            return .dark
        }
    }

    var body: some View {
        Group {
            if let record {
                let resolved = appState.resolveLoadURLs(for: record)
                ZStack(alignment: .bottom) {
                    Color(hex: activePalette.backgroundHex)
                        .ignoresSafeArea()

                    HTMLWebView(
                        fileURL: resolved.fileURL,
                        readAccessDirectoryURL: resolved.readAccessDirectoryURL,
                        initialScrollProgress: record.readingProgress,
                        preferences: appState.preferences,
                        systemIsDark: effectiveSystemIsDark,
                        controller: webController
                    )
                    .ignoresSafeArea(edges: .bottom)

                    // Thin loading hairline at the very top
                    if webController.isLoading && webController.estimatedProgress < 1.0 {
                        VStack {
                            ProgressView(value: max(0.08, webController.estimatedProgress))
                                .progressViewStyle(.linear)
                                .tint(Color.accentColor)
                            Spacer()
                        }
                    }

                    // Bottom bar: either Find-in-Page bar or subtle reading progress & actions bar
                    if showFindBar {
                        FindInPageBar(
                            query: $findQuery,
                            matchCount: webController.findMatchCount,
                            activeIndex: webController.findActiveIndex,
                            onQuerySubmit: { webController.find(findQuery) },
                            onPrevious: { webController.findPrevious() },
                            onNext: { webController.findNext() },
                            onDismiss: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showFindBar = false
                                }
                                findQuery = ""
                                webController.clearFind()
                            }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if isChromeVisible {
                        bottomStatusBar(for: record)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .navigationTitle(record.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(isChromeVisible ? .visible : .hidden, for: .navigationBar)
                .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            showTOCSheet = true
                        } label: {
                            Image(systemName: "list.bullet")
                        }
                        .accessibilityLabel("目录")

                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isChromeVisible = true
                                showFindBar.toggle()
                            }
                            if !showFindBar {
                                webController.clearFind()
                            }
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .accessibilityLabel("页内查找")

                        Button {
                            showAppearanceSheet = true
                        } label: {
                            Image(systemName: "textformat.size")
                        }
                        .accessibilityLabel("外观与排版")
                    }
                }
                .preferredColorScheme(preferredSchemeOverride)
                .statusBarHidden(!isChromeVisible && !showFindBar)
                .onChange(of: findQuery) { _, newValue in
                    webController.find(newValue)
                }
                .onAppear {
                    wireWebControllerCallbacks(for: record.id)
                }
                .onDisappear {
                    appState.flushPendingProgress()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase != .active {
                        appState.flushPendingProgress()
                    }
                }
                .sheet(isPresented: $showAppearanceSheet) {
                    ReaderAppearanceSheet(appState: appState)
                        .presentationDetents([.height(460), .large])
                        .presentationDragIndicator(.visible)
                }
                .sheet(isPresented: $showTOCSheet) {
                    TableOfContentsSheet(
                        outline: webController.outline,
                        activeHeadingID: webController.activeHeadingID
                    ) { selected in
                        webController.scrollToHeading(selected.id)
                    }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
                .sheet(item: Binding(
                    get: { webController.pendingExternalURL.map(IdentifiableURL.init) },
                    set: { webController.pendingExternalURL = $0?.url }
                )) { item in
                    SafariViewWrapper(url: item.url)
                        .ignoresSafeArea()
                }
                .sheet(item: Binding(
                    get: { exportedPDFURL.map(IdentifiableURL.init) },
                    set: { exportedPDFURL = $0?.url }
                )) { item in
                    ActivityShareSheet(items: [item.url])
                        .presentationDetents([.medium, .large])
                }
            } else {
                ContentUnavailableView("无法加载文档", systemImage: "doc.questionmark")
            }
        }
    }

    // MARK: - Bottom Bar

    private func bottomStatusBar(for record: DocumentRecord) -> some View {
        HStack(spacing: 16) {
            if webController.canGoBackInBundle {
                Button {
                    webController.goBackInBundle()
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel("返回上一页")
            }

            Button {
                webController.scrollToTop()
            } label: {
                let pct = Int((min(max(webController.scrollProgress, 0), 1) * 100).rounded())
                Text(webController.outline.isEmpty ? "已读 \(pct)%" : "已读 \(pct)% · \(webController.outline.count) 节")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("回到顶部")

            Spacer()

            Button {
                appState.togglePin(id: record.id)
            } label: {
                Image(systemName: record.isPinned ? "pin.fill" : "pin")
                    .font(.subheadline)
                    .foregroundStyle(record.isPinned ? .orange : .secondary)
            }
            .accessibilityLabel(record.isPinned ? "取消置顶" : "置顶")

            Menu {
                ShareLink(item: appState.resolveOriginalFileURL(for: record)) {
                    Label("分享 HTML 原文件", systemImage: "doc")
                }

                Button {
                    Task {
                        isExportingPDF = true
                        defer { isExportingPDF = false }
                        if let pdfURL = try? await webController.exportPDF(title: record.title) {
                            exportedPDFURL = pdfURL
                        }
                    }
                } label: {
                    Label("导出为 PDF…", systemImage: "richtext.page")
                }
                .disabled(isExportingPDF)

                Button {
                    webController.printDocument(jobName: record.title)
                } label: {
                    Label("打印…", systemImage: "printer")
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("分享与导出")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }

    private func wireWebControllerCallbacks(for docID: UUID) {
        webController.onProgressUpdate = { progress in
            appState.updateReadingProgress(id: docID, progress: progress)
        }
        webController.onChromeVisibilityRequest = { action in
            guard !showFindBar else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                switch action {
                case .show:
                    isChromeVisible = true
                case .hide:
                    isChromeVisible = false
                case .toggle:
                    isChromeVisible.toggle()
                }
            }
        }
    }
}

// MARK: - Helper UIKit Sheet Wrappers

private struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct SafariViewWrapper: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
