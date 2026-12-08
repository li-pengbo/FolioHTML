import SwiftUI
import HTMLReaderCore

/// Native sheet displaying the extracted `H1`–`H4` heading hierarchy of the current HTML document.
struct TableOfContentsSheet: View {
    let outline: [OutlineItem]
    let activeHeadingID: String?
    let onSelectHeading: (OutlineItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var filterText: String = ""

    private var filteredOutline: [OutlineItem] {
        let trimmed = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return outline }
        return outline.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if outline.isEmpty {
                    ContentUnavailableView(
                        "未检测到章节标题",
                        systemImage: "list.bullet.indent",
                        description: Text("当前 HTML 文档不包含 H1–H4 标题标签。")
                    )
                } else if filteredOutline.isEmpty {
                    ContentUnavailableView.search(text: filterText)
                } else {
                    ScrollViewReader { proxy in
                        List(filteredOutline) { item in
                            let isCurrent = item.id == activeHeadingID
                            Button {
                                onSelectHeading(item)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    Text(item.title)
                                        .font(item.level <= 2 ? .body.weight(isCurrent ? .semibold : .medium) : .subheadline)
                                        .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                                        .padding(.leading, CGFloat(max(0, item.level - 1)) * 14)
                                        .lineLimit(2)

                                    Spacer(minLength: 8)

                                    if isCurrent {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.accentColor)
                                    } else {
                                        Text("\(Int((item.offsetRatio * 100).rounded()))%")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                        }
                        .listStyle(.plain)
                        .onAppear {
                            if let activeHeadingID {
                                proxy.scrollTo(activeHeadingID, anchor: .center)
                            }
                        }
                    }
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $filterText,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: "筛选章节"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
