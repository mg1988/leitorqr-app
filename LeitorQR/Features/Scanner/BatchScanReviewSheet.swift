import SwiftData
import SwiftUI
import UIKit

/// 连续扫描批次清单视图（Sheet）。
struct BatchScanReviewSheet: View {

    @Binding var entries: [BatchScanEntry]
    let onClear: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var shareURL: URL?
    @State private var showShareSheet = false
    /// 点行进入详情（复用结果页，展示完整内容与各类操作）。
    @State private var detailEntry: BatchScanEntry?

    /// 所有行的次数之和：合并后行数 ≠ 总次数。
    private var totalCount: Int {
        entries.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if entries.isEmpty {
                    emptyState
                } else {
                    recordsList
                    bottomActionBar
                }
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle(L10n.BatchScan.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !entries.isEmpty {
                        Button(L10n.BatchScan.clear, role: .destructive) {
                            onClear()
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.Common.done) {
                        dismiss()
                    }
                    .font(.body.weight(.semibold))
                }
            }
            .overlay(alignment: .bottom) {
                if let toastMessage {
                    FeedbackToast(systemImage: "checkmark.circle.fill", message: toastMessage)
                        .padding(.bottom, Theme.Spacing.l)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let shareURL {
                    ShareActivityView(activityItems: [shareURL])
                }
            }
            // 点行看详情：完全复用结果页，链接可打开、Wi-Fi 可连接、
            // 联系人可保存——这些操作在列表里都放不下。
            .sheet(item: $detailEntry) { entry in
                BatchEntryDetailSheet(entry: entry)
            }
            #if DEBUG
            .onAppear {
                // `LEITORQR_OPEN_BATCH_DETAIL=1`：simctl 点不了行，直接打开第一行详情。
                if DebugLaunchOptions.openBatchDetail, detailEntry == nil {
                    detailEntry = entries.first
                }
            }
            #endif
        }
    }

    private var emptyState: some View {
        VStack(spacing: Theme.Spacing.m) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(Theme.Palette.textSecondary)

            Text(L10n.BatchScan.emptyTitle)
                .font(Theme.Typography.sectionTitle)
                .foregroundStyle(Theme.Palette.textPrimary)

            Text(L10n.BatchScan.emptyMessage)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Theme.Spacing.pageMargin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var recordsList: some View {
        List {
            Section {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    row(entry, position: index + 1)
                }
                .onDelete { indices in
                    entries.remove(atOffsets: indices)
                }
            } header: {
                // 合并后行数与总次数不同，两个数都给出，否则用户会以为漏了。
                Text(entries.count == totalCount
                     ? L10n.BatchScan.countHeader(totalCount)
                     : L10n.BatchScan.countHeaderDetail(entries.count, totalCount))
            }
        }
        .listStyle(.insetGrouped)
        .animation(Theme.Motion.smooth, value: entries)
    }

    private func row(_ entry: BatchScanEntry, position: Int) -> some View {
        // 整行可点：列表里内容一律单行省略，完整内容与操作都在详情页。
        HStack(spacing: 10) {
            Button {
                detailEntry = entry
            } label: {
                HStack(spacing: 10) {
                    contentBody(entry, position: position)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)
            quantityControls(entry)

            Button {
                copyText(entry.rawValue)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.Palette.primary)
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
    }

    /// 行左侧：编号 + 类型图标 + 内容（单行省略）。
    private func contentBody(_ entry: BatchScanEntry, position: Int) -> some View {
        HStack(spacing: 10) {
            Text("#\(position)")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.Palette.textSecondary)
                .frame(width: 24, alignment: .leading)

            ContentTypeBadge(type: entry.content.type, size: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.rawValue)
                    .font(Theme.Typography.bodyEmphasis)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)

                Text(metadata(for: entry))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

        }
    }

    /// 次数徽标 + 加减：盘点的常见动作就是「少算了一个」，
    /// 但要能改就必须有改的入口，否则只能删整行重扫。
    private func quantityControls(_ entry: BatchScanEntry) -> some View {
        HStack(spacing: 0) {
            if entry.count > 1 {
                Button {
                    decrement(entry)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.Palette.textSecondary)
                .accessibilityLabel(Text(verbatim: "-1"))

                Text("\u{00D7}\(entry.count)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText(value: Double(entry.count)))
            }

            Button {
                increment(entry)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Palette.primary)
            .accessibilityLabel(Text(verbatim: "+1"))
        }
        .layoutPriority(1)
    }

    /// 「条形码 · EAN-13」这类元数据。超宽时整体省略，
    /// 不要折成两行——折行会把行高撑开、右侧按钮也跟着错位。
    private func metadata(for entry: BatchScanEntry) -> String {
        let type = entry.content.type.localizedName
        guard let format = entry.content.barcodeFormat else { return type }
        return "\(type) · \(format.displayName)"
    }

    private func increment(_ entry: BatchScanEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        withAnimation(Theme.Motion.snappy) { entries[index].count += 1 }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// 减到 1 就不再降：要清零用左滑删除整行，避免误触把整项弄丢。
    private func decrement(_ entry: BatchScanEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }),
              entries[index].count > 1 else { return }
        withAnimation(Theme.Motion.snappy) {
            if entries[index].count == 2 { entries[index].count = 1 } else { entries[index].count -= 1 }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private var bottomActionBar: some View {
        HStack(spacing: Theme.Spacing.m) {
            Button {
                copyAll()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.doc.fill")
                    Text(L10n.BatchScan.copyAll)
                }
                .font(.body.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.Palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    exportBatch(as: .csv)
                } label: {
                    Label(L10n.History.exportCSV, systemImage: "tablecells")
                }

                Button {
                    exportBatch(as: .txt)
                } label: {
                    Label(L10n.History.exportTXT, systemImage: "doc.plaintext")
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up.fill")
                    Text(L10n.BatchScan.export)
                }
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.Palette.primaryFill, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.vertical, Theme.Spacing.s)
        .background(.ultraThinMaterial)
    }

    private func copyText(_ text: String) {
        UIPasteboard.general.string = text
        showToast(L10n.Result.copied)
    }

    /// 合并后一行代表 N 个码：复制时按次数展开，粘到别处才是真实数量。
    private func copyAll() {
        let allText = entries
            .flatMap { entry in Array(repeating: entry.rawValue, count: entry.count) }
            .joined(separator: "\n")
        UIPasteboard.general.string = allText
        showToast(L10n.BatchScan.copiedAll(totalCount))
    }

    private func exportBatch(as format: HistoryTransferService.ExportFormat) {
        do {
            let url = try HistoryTransferService.createBatchExportFile(entries: entries, format: format)
            shareURL = url
            showShareSheet = true
        } catch {
            showToast(L10n.Common.error)
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(Theme.Motion.snappy) {
            toastMessage = message
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.fade) {
                toastMessage = nil
            }
        }
    }
}

/// 标准 UIActivityViewController 桥接封装。
struct ShareActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]
    var applicationActivities: [UIActivity]? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 批次里单条的详情。内容很长时列表只能省略，完整内容与操作都在这里。
private struct BatchEntryDetailSheet: View {

    let entry: BatchScanEntry

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScanResultContent(content: entry.content, canRescan: false, pinsActions: true)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .accessibilityLabel(L10n.Common.close)
                    }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
