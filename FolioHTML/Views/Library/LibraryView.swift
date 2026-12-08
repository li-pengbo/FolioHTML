import SwiftUI
import UniformTypeIdentifiers
import HTMLReaderCore

/// Primary library screen following native iOS NavigationStack, inset grouped list, and toolbar conventions.
struct LibraryView: View {
    @Bindable var appState: AppState

    private enum ImportPickerKind: Identifiable {
        case htmlFiles
        case htmlFolder

        var id: Int { self == .htmlFiles ? 0 : 1 }
    }

    @State private var activeImportPicker: ImportPickerKind?
    @State private var renamingDocument: DocumentRecord?
    @State private var renameDraftTitle: String = ""

    private var supportedHTMLTypes: [UTType] {
        var types: [UTType] = [.html]
        if let xhtml = UTType(filenameExtension: "xhtml") {
            types.append(xhtml)
        }
        if let webArchive = UTType(filenameExtension: "webarchive") {
            types.append(webArchive)
        }
        return types
    }

    var body: some View {
        NavigationStack(path: $appState.navigationPath) {
            Group {
                if appState.documents.isEmpty {
                    emptyLibraryView
                } else if appState.displayedDocuments.isEmpty {
                    ContentUnavailableView.search(text: appState.searchQuery)
                } else {
                    switch appState.layoutStyle {
                    case .list:
                        documentListView
                    case .grid:
                        documentGridView
                    }
                }
            }
            .navigationTitle("文库")
            .searchable(
                text: $appState.searchQuery,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: "搜索标题、文件名或摘要"
            )
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    importMenu
                    moreOptionsMenu
                }
            }
            .navigationDestination(for: UUID.self) { documentID in
                if let record = appState.document(for: documentID) {
                    ReaderView(appState: appState, documentID: record.id)
                        .id(record.id)
                } else {
                    ContentUnavailableView("文档不存在", systemImage: "exclamationmark.triangle")
                }
            }
        }
        .fileImporter(
            isPresented: Binding(
                get: { activeImportPicker != nil },
                set: { if !$0 { activeImportPicker = nil } }
            ),
            allowedContentTypes: activeImportPicker == .htmlFolder ? [.folder] : supportedHTMLTypes,
            allowsMultipleSelection: activeImportPicker == .htmlFiles
        ) { result in
            switch result {
            case .success(let urls):
                appState.importURLs(urls, openFirstImported: urls.count == 1)
            case .failure(let error):
                appState.activeAlertMessage = error.localizedDescription
            }
        }
        .dropDestination(for: URL.self) { droppedURLs, _ in
            guard !droppedURLs.isEmpty else { return false }
            appState.importURLs(droppedURLs, openFirstImported: droppedURLs.count == 1)
            return true
        }
        .alert("重命名文档", isPresented: Binding(
            get: { renamingDocument != nil },
            set: { if !$0 { renamingDocument = nil } }
        )) {
            TextField("文档标题", text: $renameDraftTitle)
            Button("取消", role: .cancel) {
                renamingDocument = nil
            }
            Button("保存") {
                if let doc = renamingDocument {
                    appState.renameDocument(id: doc.id, newTitle: renameDraftTitle)
                }
                renamingDocument = nil
            }
        }
        .alert("无法打开文档", isPresented: Binding(
            get: { appState.activeAlertMessage != nil },
            set: { if !$0 { appState.activeAlertMessage = nil } }
        )) {
            Button("好", role: .cancel) {
                appState.activeAlertMessage = nil
            }
        } message: {
            Text(appState.activeAlertMessage ?? "")
        }
    }

    // MARK: - Subviews

    private var documentListView: some View {
        List {
            Section {
                ForEach(appState.displayedDocuments) { record in
                    Button {
                        appState.openDocument(id: record.id)
                    } label: {
                        DocumentListRow(record: record)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            appState.togglePin(id: record.id)
                        } label: {
                            Label(
                                record.isPinned ? "取消置顶" : "置顶",
                                systemImage: record.isPinned ? "pin.slash" : "pin"
                            )
                        }
                        .tint(.orange)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            appState.deleteDocument(id: record.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }

                        Button {
                            beginRename(record)
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }
                        .tint(.indigo)
                    }
                    .contextMenu {
                        documentContextMenu(for: record)
                    }
                }
            } footer: {
                Text("共 \(appState.displayedDocuments.count) 篇本地文档 · 支持从“文件”或隔空投送直接打开")
                    .font(.footnote)
            }
        }
        .listStyle(.insetGrouped)
    }

    private var documentGridView: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 14)],
                spacing: 14
            ) {
                ForEach(appState.displayedDocuments) { record in
                    Button {
                        appState.openDocument(id: record.id)
                    } label: {
                        DocumentGridCard(record: record)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        documentContextMenu(for: record)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var emptyLibraryView: some View {
        ContentUnavailableView {
            Label("暂无 HTML 文档", systemImage: "doc.richtext")
        } description: {
            Text("导入浏览器保存的本地 HTML 网页、单文件归档或带图片资源的 HTML 文件夹，享受纯净流畅的原生阅读体验。")
        } actions: {
            VStack(spacing: 12) {
                Button {
                    activeImportPicker = .htmlFiles
                } label: {
                    Label("导入 HTML 文件", systemImage: "plus")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)

                HStack(spacing: 16) {
                    Button("导入文件夹") {
                        activeImportPicker = .htmlFolder
                    }
                    .font(.subheadline)

                    Text("·")
                        .foregroundStyle(.tertiary)

                    Button("查看示例指南") {
                        appState.restoreWelcomeGuide()
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    // MARK: - Menus

    private var importMenu: some View {
        Menu {
            Button {
                activeImportPicker = .htmlFiles
            } label: {
                Label("导入 HTML 文件…", systemImage: "doc.badge.plus")
            }

            Button {
                activeImportPicker = .htmlFolder
            } label: {
                Label("导入 HTML 文件夹…", systemImage: "folder.badge.plus")
            }
        } label: {
            Image(systemName: "plus")
                .font(.body.weight(.semibold))
        }
        .accessibilityLabel("导入文档")
    }

    private var moreOptionsMenu: some View {
        Menu {
            Section("显示方式") {
                Picker("视图", selection: Binding(
                    get: { appState.layoutStyle },
                    set: { appState.setLayoutStyle($0) }
                )) {
                    Label("列表视图", systemImage: "list.bullet").tag(LibraryLayoutStyle.list)
                    Label("卡片视图", systemImage: "square.grid.2x2").tag(LibraryLayoutStyle.grid)
                }
            }

            Section("排序依据") {
                Picker("排序", selection: Binding(
                    get: { appState.sortOrder },
                    set: { appState.setSortOrder($0) }
                )) {
                    Label("最近阅读", systemImage: "clock").tag(LibrarySortOrder.recent)
                    Label("标题名称", systemImage: "textformat.abc").tag(LibrarySortOrder.title)
                    Label("文件大小", systemImage: "internaldrive").tag(LibrarySortOrder.size)
                }
            }

            Divider()

            Button {
                appState.restoreWelcomeGuide()
            } label: {
                Label("打开使用指南", systemImage: "book")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("视图与排序选项")
    }

    @ViewBuilder
    private func documentContextMenu(for record: DocumentRecord) -> some View {
        Button {
            appState.togglePin(id: record.id)
        } label: {
            Label(
                record.isPinned ? "取消置顶" : "置顶文档",
                systemImage: record.isPinned ? "pin.slash" : "pin"
            )
        }

        Button {
            beginRename(record)
        } label: {
            Label("重命名", systemImage: "pencil")
        }

        ShareLink(item: appState.resolveOriginalFileURL(for: record)) {
            Label("分享原文件", systemImage: "square.and.arrow.up")
        }

        if record.progressPercentage > 0 {
            Button {
                appState.resetReadingProgress(id: record.id)
            } label: {
                Label("重置阅读进度", systemImage: "arrow.counterclockwise")
            }
        }

        Divider()

        Button(role: .destructive) {
            appState.deleteDocument(id: record.id)
        } label: {
            Label("删除文档", systemImage: "trash")
        }
    }

    private func beginRename(_ record: DocumentRecord) {
        renamingDocument = record
        renameDraftTitle = record.title
    }
}
