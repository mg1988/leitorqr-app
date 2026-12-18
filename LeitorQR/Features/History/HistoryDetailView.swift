import SwiftData
import SwiftUI
import UIKit

/// 历史详情：码图 + 备注 + 内容操作 + 记录删除。
struct HistoryDetailView: View {

    let record: ScanRecord

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var noteText = ""
    /// 供保存/分享用的完整成品图（含氛围海报或模板外框）。
    @State private var codeImage: UIImage?
    /// 供动态舞台卡片与全屏出示用的纯净码图（不重复套外框）。
    @State private var stageCodeImage: UIImage?
    @State private var isShowcasing = false
    @State private var didSavePhoto = false
    @State private var message: String?
    @State private var showDeleteConfirm = false
    /// 备注是边打边存的，用任务把连续输入合并成一次写库。
    @State private var noteSaveTask: Task<Void, Never>?
    /// 删除后 onDisappear 不能再对已删除的 @Model 写备注。
    @State private var didDelete = false

    // 矢量导出与打印
    @State private var exportURL: URL?
    @State private var showExportSheet = false
    @State private var printPDF: Data?
    @State private var showPrintOptions = false
    @State private var printLayout: BarcodePrintService.Layout = .label40x30
    @State private var printWithCaption = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                codeCard
                noteCard
                ScanResultContent(content: record.asContent, canRescan: false)
                deleteButton
            }
            .padding(.horizontal, Theme.Spacing.pageMargin)
            .padding(.vertical, Theme.Spacing.m)
        }
        .screenBackground()
        .dismissKeyboardOnTap()
        .keyboardDoneButton()
        .navigationTitle(L10n.History.detailTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Theme.Palette.error)
                }
                .accessibilityLabel(L10n.Common.delete)
            }
        }
        .alert(L10n.History.deleteConfirmTitle, isPresented: $showDeleteConfirm) {
            Button(L10n.Common.cancel, role: .cancel) {}
            Button(L10n.Common.delete, role: .destructive) {
                didDelete = true
                noteSaveTask?.cancel()
                HistoryStore.delete(record, in: modelContext)
                dismiss()
            }
        } message: {
            Text(L10n.History.deleteConfirmMessage)
        }
        .sheet(isPresented: $showExportSheet) {
            if let exportURL {
                ShareActivityView(activityItems: [exportURL])
            }
        }
        // 打印版式先选，再弹系统打印面板（面板里能选打印机和份数）。
        .confirmationDialog(L10n.Print.title, isPresented: $showPrintOptions, titleVisibility: .visible) {
            Picker(L10n.Print.title, selection: $printLayout) {
                ForEach(BarcodePrintService.Layout.allCases) { layout in
                    Text(layout.localizedTitle).tag(layout)
                }
            }
            Toggle(L10n.Print.caption, isOn: $printWithCaption)
            Button(L10n.Print.title) { preparePrint() }
            Button(L10n.Common.cancel, role: .cancel) {}
        }
        .sheet(item: Binding(
            get: { printPDF.map(PrintPayload.init(data:)) },
            set: { if $0 == nil { printPDF = nil } }
        )) { payload in
            AirPrintView(data: payload.data) { showPrintOptions = false }
        }
        .onAppear {
            noteText = record.note ?? ""
            codeImage = record.regeneratedImage
            if let kind = record.regenerableKind {
                let style = record.savedStyle
                let includeOuter = (style.template != nil)
                stageCodeImage = try? BarcodeImageGenerator.render(
                    value: record.rawValue,
                    kind: kind,
                    style: style,
                    logo: record.savedLogo,
                    includeOuterCanvas: includeOuter
                )
            }
        }
        .fullScreenCover(isPresented: $isShowcasing) {
            if let img = stageCodeImage ?? codeImage, let kind = record.regenerableKind {
                StudioQRShowcaseView(
                    image: img,
                    style: record.savedStyle,
                    kind: kind,
                    caption: record.trimmedNote ?? record.displayTitle
                )
            }
        }
        .onDisappear {
            noteSaveTask?.cancel()
            guard !didDelete else { return }
            HistoryStore.updateNote(noteText, on: record, in: modelContext)
        }
    }

    // MARK: - 码图

    @ViewBuilder
    private var codeCard: some View {
        if let codeImage {
            let style = record.savedStyle
            let kind = record.regenerableKind ?? .qr
            let showLivePoster = (kind == .qr && style.hasAmbientPoster && style.template == nil)

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if showLivePoster, let stageImg = stageCodeImage {
                    // 完整还原 Telegram 动态背景表情 + 悬浮圆角白卡！轻点直接全屏高亮出示。
                    Button {
                        isShowcasing = true
                    } label: {
                        ZStack {
                            QRWallpaperCanvasView(style: style, ignoresSafeAreaEdges: false)

                            let cardCorner = style.resolvedCardCorner.previewRadius * 0.78
                            let cardShape = RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                            ZStack {
                                cardShape.fill(style.background)
                                Image(uiImage: stageImg)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(14)
                                    .clipShape(cardShape)
                            }
                            .aspectRatio(1, contentMode: .fit)
                            .frame(width: 206, height: 206)
                            .clipShape(cardShape)
                            .overlay {
                                switch style.resolvedBorder {
                                case .none:
                                    EmptyView()
                                case .subtle:
                                    cardShape.strokeBorder(Color(hex: style.resolvedEyeHex).opacity(0.32), lineWidth: 2)
                                case .framed:
                                    cardShape.strokeBorder(Color(hex: style.resolvedEyeHex).opacity(0.88), lineWidth: 4.5)
                                }
                            }
                            .shadow(color: .black.opacity(0.24), radius: 22, y: 12)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 11, weight: .bold))
                                Text(L10n.Create.present)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.38), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
                            .padding(12)
                        }
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.98))
                    .accessibilityLabel(L10n.Create.present)
                } else {
                    sectionTitle(L10n.History.codeTitle)

                    Button {
                        isShowcasing = true
                    } label: {
                        Image(uiImage: codeImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: record.barcodeFormat?.isTwoDimensional == false ? .infinity : 220)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.98))
                    .accessibilityLabel(L10n.Create.present)
                }

                HStack(spacing: Theme.Spacing.s) {
                    Button {
                        savePhoto(codeImage)
                    } label: {
                        Label(
                            L10n.Result.save,
                            systemImage: didSavePhoto ? "checkmark" : "square.and.arrow.down"
                        )
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    ShareLink(
                        item: Image(uiImage: codeImage),
                        preview: SharePreview(record.displayTitle, image: Image(uiImage: codeImage))
                    ) {
                        Label(L10n.Result.share, systemImage: "square.and.arrow.up")
                            .font(Theme.Typography.button)
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                                    .fill(Theme.Palette.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
                            )
                    }

                    // 位图缩放会糊，印刷场景走矢量导出或直接打印。
                    Menu {
                        Button {
                            exportVector(as: .pdf)
                        } label: {
                            Label(L10n.Export.pdf, systemImage: "doc.richtext")
                        }
                        Button {
                            exportVector(as: .svg)
                        } label: {
                            Label(L10n.Export.svg, systemImage: "square.on.circle")
                        }
                        Divider()
                        Button {
                            showPrintOptions = true
                        } label: {
                            Label(L10n.Print.title, systemImage: "printer")
                        }
                    } label: {
                        Label(L10n.Export.options, systemImage: "ellipsis.circle")
                            .font(Theme.Typography.button)
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                                    .fill(Theme.Palette.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
                            )
                    }
                }

                if let message {
                    Text(message)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        } else {
            HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                InfoCircleMark(size: 15)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text(L10n.History.noCodeImage)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.s)
            .background(
                Theme.Palette.border.opacity(0.25),
                in: RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous)
            )
        }
    }

    // MARK: - 备注

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(L10n.History.noteLabel)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)

            TextField(L10n.History.notePlaceholder, text: $noteText, axis: .vertical)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.Palette.textPrimary)
                .lineLimit(1...4)
                .onChange(of: noteText) { _, value in
                    scheduleNoteSave(value)
                }

            Text(L10n.History.noteHint)
                .font(.caption2)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: - 删除按钮

    private var deleteButton: some View {
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "trash")
                Text(L10n.History.deleteRecord)
            }
            .font(Theme.Typography.button)
            .foregroundStyle(Theme.Palette.error)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                    .fill(Theme.Palette.error.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                    .strokeBorder(Theme.Palette.error.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(PressScaleStyle())
        .padding(.top, Theme.Spacing.xs)
    }

    private func scheduleNoteSave(_ value: String) {
        guard !didDelete else { return }
        noteSaveTask?.cancel()
        noteSaveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            HistoryStore.updateNote(value, on: record, in: modelContext)
        }
    }

    // MARK: - 矢量导出与打印

    private enum VectorFormat {
        case pdf, svg
    }

    /// 导出 PDF / SVG。两者都复用渲染器的模块矩阵，保证和屏幕上看到的是同一张码。
    private func exportVector(as format: VectorFormat) {
        do {
            let url: URL
            switch format {
            case .pdf:
                url = try BarcodeVectorExporter.exportPDF(
                    value: record.rawValue,
                    style: record.savedStyle,
                    logo: record.savedLogo,
                    label: record.trimmedNote
                )
            case .svg:
                let svg = try BarcodeVectorExporter.exportSVG(value: record.rawValue, style: record.savedStyle)
                let name = "LeitorQR_\(record.id.uuidString.prefix(8)).svg"
                url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                try svg.write(to: url, atomically: true, encoding: .utf8)
            }
            exportURL = url
            showExportSheet = true
        } catch {
            message = L10n.Common.error
        }
    }

    /// 按所选版式生成 PDF，再交给系统打印面板。
    private func preparePrint() {
        do {
            printPDF = try BarcodePrintService.renderPDF(
                items: [.init(value: record.rawValue, style: record.savedStyle, caption: record.trimmedNote ?? record.displayTitle)],
                layout: printLayout,
                showCaption: printWithCaption
            )
        } catch {
            message = L10n.Common.error
        }
    }

    private func savePhoto(_ image: UIImage) {
        message = nil
        PhotoLibrary.save(image) { success in
            if success {
                didSavePhoto = true
            } else {
                message = L10n.Create.saveFailed
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.caption.weight(.semibold))
            .foregroundStyle(Theme.Palette.textSecondary)
            .textCase(.uppercase)
            .tracking(0.6)
    }
}


/// 包一层让 `printPDF` 能直接当 `.sheet(item:)` 用（Data 本身不满足 Identifiable）。
private struct PrintPayload: Identifiable {
    let data: Data
    var id: Int { data.hashValue }
}

/// `UIPrintInteractionController` 的 SwiftUI 包装。AirPrint 面板是 UIKit 控制器，
/// 用 `.sheet` 承载比自己拼 UI 稳妥，也保留了系统提供的全部打印选项。
private struct AirPrintView: UIViewControllerRepresentable {
    let data: Data
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIPrintInteractionControllerHost {
        UIPrintInteractionControllerHost(data: data, onFinish: onFinish)
    }

    func updateUIViewController(_ controller: UIPrintInteractionControllerHost, context: Context) {}
}

final class UIPrintInteractionControllerHost: UIViewController {
    private let data: Data
    private let onFinish: () -> Void
    private var didPresent = false

    init(data: Data, onFinish: @escaping () -> Void) {
        self.data = data
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didPresent else { return }
        didPresent = true

        let info = UIPrintInfo.printInfo()
        info.outputType = .grayscale
        info.jobName = "Leitor QR"

        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true) { [weak self] _, _, _ in
            self?.onFinish()
            self?.dismiss(animated: true)
        }
    }
}
