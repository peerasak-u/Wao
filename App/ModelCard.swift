import SwiftUI
import WaoCore
import WaoInference

/// The speech models, installed ones first. A row's button installs or removes that model; tapping the row uses it,
/// and starts its download when it is not on the phone yet.
struct ModelCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var removing: SpeechModel?

    private var installed: [SpeechModel] { SpeechModel.allCases.filter { state($0).isReady } }
    private var available: [SpeechModel] { SpeechModel.allCases.filter { !state($0).isReady } }

    var body: some View {
        VStack(spacing: 16) {
            section("ติดตั้งแล้ว", installed)
            section("ยังไม่ติดตั้ง", available)
        }
        .animation(.snappy, value: installed)
        .animation(.snappy, value: model.speechModel)
        .confirmationDialog(
            "ลบ \(removing?.title ?? "") ออกจากเครื่อง?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { target in
            Button("ลบโมเดล", role: .destructive) { Task { await model.remove(target) } }
        } message: { target in
            Text("ดาวน์โหลดใหม่ได้ภายหลัง (\(target.size))")
        }
    }

    @ViewBuilder private func section(_ title: String, _ models: [SpeechModel]) -> some View {
        if !models.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.ink(13, .medium))
                    .foregroundStyle(Palette.tertiary)
                    .padding([.horizontal, .top], 18)
                ForEach(models, id: \.self) { choice in
                    if choice != models.first {
                        Divider().overlay(Palette.hairline).padding(.leading, 60)
                    }
                    row(choice)
                }
            }
            .card()
        }
    }

    private func state(_ choice: SpeechModel) -> ModelState { model.models[choice] ?? .missing }

    private func row(_ choice: SpeechModel) -> some View {
        let chosen = choice == model.speechModel
        let state = state(choice)
        return HStack(alignment: .center, spacing: 10) {
            Button { use(choice) } label: {
                HStack(alignment: .top, spacing: 14) {
                    RadioMark(on: chosen)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(choice.title)
                            .font(.ink(16, .medium))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            SizeTag(text: choice.size)
                            Text(choice.maker)
                                .font(.ink(13))
                                .foregroundStyle(Palette.secondary)
                                .lineLimit(1)
                        }
                        if let status = status(choice, state, chosen: chosen) {
                            Text(status)
                                .font(.ink(13, .medium))
                                .foregroundStyle(chosen && state.isReady ? Palette.ink : Palette.tertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canSwitchModel)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("model-\(choice.rawValue)")
            InstallButton(state: state) { install(choice, state) }
                .disabled(chosen && state.isReady && !model.canSwitchModel)
                .accessibilityIdentifier("model-install-\(choice.rawValue)")
        }
        .padding(18)
        .contextMenu {
            if state != .missing {
                Button(state.isReady ? "ลบออกจากเครื่อง" : "ยกเลิกและลบที่โหลดไว้", systemImage: "trash", role: .destructive) {
                    if state.isReady { removing = choice } else { Task { await model.remove(choice) } }
                }
            }
        }
    }

    private func use(_ choice: SpeechModel) {
        switch state(choice) {
        case .missing, .paused, .failed: model.download(choice)
        case .downloading, .ready: break
        }
        Task { await model.choose(choice) }
    }

    private func install(_ choice: SpeechModel, _ state: ModelState) {
        switch state {
        case .missing, .paused, .failed: model.download(choice)
        case .downloading: model.pauseDownload(choice)
        case .ready: removing = choice
        }
    }

    private func status(_ choice: SpeechModel, _ state: ModelState, chosen: Bool) -> String? {
        switch state {
        case .missing: chosen ? "เลือกไว้ · ยังไม่ได้ดาวน์โหลด" : nil
        case .downloading(let progress): "กำลังดาวน์โหลด · \(progress.megabytes)"
        case .paused(let progress): "หยุดไว้ · \(progress.megabytes)"
        case .failed: "ดาวน์โหลดไม่สำเร็จ"
        case .ready: chosen ? "ใช้อยู่" : "พร้อมใช้"
        }
    }
}

/// Download, stop, resume or retry, and a check once the model is on the phone.
private struct InstallButton: View {
    let state: ModelState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                switch state {
                case .missing:
                    Image(systemName: "arrow.down.circle").font(.system(size: 26, weight: .regular))
                case .downloading(let progress):
                    ring(progress.fraction)
                    RoundedRectangle(cornerRadius: 2).frame(width: 9, height: 9)
                case .paused(let progress):
                    ring(progress.fraction)
                    Image(systemName: "arrow.down").font(.system(size: 12, weight: .bold))
                case .failed:
                    Image(systemName: "arrow.clockwise.circle").font(.system(size: 26, weight: .regular))
                case .ready:
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 26, weight: .regular))
                }
            }
            .foregroundStyle(Palette.ink)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable(scale: 0.9))
        .accessibilityLabel(label)
    }

    private func ring(_ fraction: Double) -> some View {
        ZStack {
            Circle().stroke(Palette.hairline, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: max(0.02, fraction))
                .stroke(Palette.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut, value: fraction)
        }
        .frame(width: 24, height: 24)
    }

    private var label: String {
        switch state {
        case .missing: "ดาวน์โหลด"
        case .downloading: "หยุดดาวน์โหลด"
        case .paused: "ดาวน์โหลดต่อ"
        case .failed: "ลองดาวน์โหลดอีกครั้ง"
        case .ready: "ติดตั้งแล้ว แตะเพื่อลบ"
        }
    }
}

private struct SizeTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ink(12, .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.2))
    }
}

private struct RadioMark: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().strokeBorder(on ? Palette.ink : Palette.tertiary, lineWidth: 1.5)
            if on { Circle().fill(Palette.ink).padding(7) }
        }
        .frame(width: 28, height: 28)
    }
}

extension SpeechModel {
    var title: String { credit.title }
    var maker: String { credit.maker }

    var size: String {
        switch self {
        case .openThai: "1 GB"
        case .typhoonEdge: "150 MB"
        case .poopey: "57 MB"
        case .openThaiEdge: "130 MB"
        case .lomasubOpen: "100 MB"
        }
    }

    /// The main screen's footer line, for the model in use.
    var footerCredit: String { "ถอดเสียงด้วย \(credit.title) · \(credit.maker) · \(credit.licence)" }
}
