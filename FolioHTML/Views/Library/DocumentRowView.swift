import SwiftUI
import HTMLReaderCore

/// Clean iOS-aligned list row representing an HTML document in the library.
struct DocumentListRow: View {
    let record: DocumentRecord

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            documentIcon

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if record.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .rotationEffect(.degrees(45))
                    }

                    Text(record.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }

                if !record.excerpt.isEmpty {
                    Text(record.excerpt)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 8) {
                    Text(record.formattedFileSize)
                    Text("·")
                    Text(record.activityDate, format: .relative(presentation: .named))

                    if record.isFolderBundle {
                        Text("·")
                        Label("资源包", systemImage: "folder")
                            .labelStyle(.titleAndIcon)
                    }

                    Spacer(minLength: 4)

                    progressBadge
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var documentIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.accentColor.opacity(0.10))
                .frame(width: 42, height: 50)

            Image(systemName: record.isFolderBundle ? "doc.zipper" : "doc.richtext")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.accentColor)
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var progressBadge: some View {
        let pct = record.progressPercentage
        if pct >= 98 {
            Label("已读", systemImage: "checkmark.circle.fill")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        } else if pct > 0 {
            Text("\(pct)%")
                .font(.caption2.monospacedDigit().weight(.medium))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.10), in: Capsule())
        } else if record.lastOpenedAt == nil {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 7, height: 7)
                .accessibilityLabel("未读")
        }
    }
}

/// Elegant Apple Books-inspired card view used when the library is in grid mode.
struct DocumentGridCard: View {
    let record: DocumentRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: record.isFolderBundle ? "folder.fill" : "doc.richtext.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)

                Spacer()

                if record.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .rotationEffect(.degrees(45))
                }

                if record.progressPercentage > 0 {
                    Text(record.progressPercentage >= 98 ? "已读" : "\(record.progressPercentage)%")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                } else if record.lastOpenedAt == nil {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)
                }
            }

            Text(record.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Text(record.excerpt.isEmpty ? record.originalFileName : record.excerpt)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 4)

            HStack {
                Text(record.formattedFileSize)
                Spacer()
                Text(record.activityDate, format: .dateTime.month().day())
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
