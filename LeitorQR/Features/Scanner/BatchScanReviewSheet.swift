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
                    // 操作栏用结果页那套 `safeAreaBar`：列表从按钮下面滚过去时
                    // 由系统自己做 scroll edge 柔化，不用再垫一整条材质底。
                    recordsList.modifier(BottomActionBar { bottomActionBar })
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
                        // 操作栏现在钉在安全区里，浮条要让开它，否则会压在胶囊按钮上。
                        .padding(.bottom, Theme.Spacing.l + 56)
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
                    // 次要动作用灰、把蓝色留给「+1」和底部主按钮：
                    // 每行都挂一个蓝图标，整张列表会显得比实际更吵。
                    .foregroundStyle(Theme.Palette.textSecondary)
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
                    // 圆环图标而不是裸 `−` 字形：11pt 的加减号压在这一行里
                    // 更像正文里的符号，看不出是可点的控件。
                    Image(systemName: "minus.circle")
                        .font(.system(size: 18, weight: .regular))
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.Palette.textSecondary)
                .accessibilityLabel(Text(verbatim: "-1"))

                Text("\u{00D7}\(entry.count)")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText(value: Double(entry.count)))
            }

            Button {
                increment(entry)
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 18, weight: .regular))
                    .frame(width: 30, height: 32)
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

    /// 底部操作栏。和结果页共用同一套语言：一枚不染色的玻璃胶囊 + 一枚 `.glassProminent` 主按钮。
    ///
    /// 原来这两枚是手拼的：`surface` 填充 + 1pt 描边 + 14pt 圆角，右边直接一块
    /// `primaryFill` 实心方角块。圆角矩形和全 App 的胶囊语言对不上，蓝块又比
    /// 结果页的主按钮更"平"，所以整条栏一眼就是 demo。
    /// 现在次按钮走 `GlassCapsuleStyle`、主按钮走 `MainActionStyle`（`.glassProminent`），
    /// `Menu` 的 label 也吃这套样式（实测能渲染出胶囊），所以导出的交互不用改。
    private var bottomActionBar: some View {
        GlassGroup(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                Button {
                    copyAll()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.on.doc")
                        Text(L10n.BatchScan.copyAll)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.Palette.primary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Capsule())
                }
                .modifier(GlassCapsuleStyle())
                .accessibilityLabel(L10n.BatchScan.copyAll)

                Menu {
                    Button { exportBatch(as: .csv) } label: {
                        Label(L10n.History.exportCSV, systemImage: "tablecells")
                    }
                    Button { exportBatch(as: .txt) } label: {
                        Label(L10n.History.exportTXT, systemImage: "doc.plaintext")
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.up")
                        Text(L10n.BatchScan.export)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .contentShape(Capsule())
                }
                .modifier(MainActionStyle())
                .accessibilityLabel(L10n.BatchScan.export)
            }
        }
        .padding(.horizontal, Theme.Spacing.pageMargin)
        .padding(.vertical, Theme.Spacing.s)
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
