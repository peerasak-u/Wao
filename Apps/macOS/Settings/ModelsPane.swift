import SwiftUI
import WaoCore
import WaoInference

/// Every model, with its download. The radio picks the model in use; choosing one not on the Mac downloads it.
struct ModelsPane: View {
    @Environment(ModelLibrary.self) private var library
    @State private var removing: SpeechModel?

    var body: some View {
        InkSection(note: "ถอดเสียงบนเครื่องนี้ทั้งหมด ดาวน์โหลดโมเดลครั้งเดียว เสียงและข้อความไม่ออกนอกเครื่อง") {
            ForEach(SpeechModel.allCases, id: \.self) { model in
                ModelRow(model: model, state: library.state(model), chosen: library.chosen == model,
                         choose: { library.choose(model) },
                         download: { library.download(model) },
                         pause: { library.pause(model) },
                         cancel: { library.remove(model) },
                         delete: { removing = model })
            }
        }
        .alert(
            "ลบ \(removing?.title ?? "") ออกจากเครื่อง?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { model in
            Button("ลบโมเดล", role: .destructive) { library.remove(model) }
            Button("ยกเลิก", role: .cancel) {}
        } message: { model in
            Text("ดาวน์โหลดใหม่ได้ภายหลัง (\(model.size))")
        }
    }
}

private struct ModelRow: View {
    let model: SpeechModel
    let state: ModelState
    let chosen: Bool
    let choose: () -> Void
    let download: () -> Void
    let pause: () -> Void
    let cancel: () -> Void
    let delete: () -> Void

    var body: some View {
        InkRowBox {
            HStack(alignment: .top, spacing: 12) {
                Button(action: choose) {
                    ZStack {
                        Circle().strokeBorder(chosen ? Palette.ink : Palette.tertiary, lineWidth: 1.5)
                        if chosen { Circle().fill(Palette.ink).padding(4.5) }
                    }
                    .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .accessibilityLabel(chosen ? "ใช้อยู่" : "ใช้โมเดลนี้")

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(model.title).font(.ink(15, .medium))
                        if model == .standard { Badge(text: "แนะนำ") }
                        if model.supportsVocabulary { Badge(text: "คำของฉัน") }
                    }
                    Text("\(model.maker) · \(model.size)")
                        .font(.ink(13))
                        .foregroundStyle(Palette.tertiary)
                    Text(model.summary)
                        .font(.ink(13))
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    progress
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: choose)

                actions
            }
        }
    }

    @ViewBuilder private var progress: some View {
        switch state {
        case .downloading(let progress), .paused(let progress):
            StrokeProgress(value: progress.fraction)
                .padding(.top, 4)
            Text("\(state.isPaused ? "หยุดไว้" : "กำลังดาวน์โหลด") · \(progress.megabytes)")
                .font(.ink(12).monospacedDigit())
                .foregroundStyle(Palette.tertiary)
        case .failed(let reason, _):
            Text("ดาวน์โหลดไม่สำเร็จ: \(reason)")
                .font(.ink(12))
                .foregroundStyle(Palette.live)
                .lineLimit(2)
        case .missing, .ready:
            EmptyView()
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 8) {
            switch state {
            case .missing:
                PillButton(title: "ดาวน์โหลด", action: download)
            case .downloading:
                icon("pause.circle", "หยุดไว้ก่อน", pause)
                icon("xmark.circle", "ยกเลิกและลบที่โหลดไว้", cancel)
            case .paused:
                PillButton(title: "ดาวน์โหลดต่อ", action: download)
                icon("xmark.circle", "ยกเลิกและลบที่โหลดไว้", cancel)
            case .failed:
                PillButton(title: "ลองอีกครั้ง", action: download)
                icon("xmark.circle", "ยกเลิกและลบที่โหลดไว้", cancel)
            case .ready:
                icon("trash", "ลบออกจากเครื่อง", delete)
            }
        }
    }

    private func icon(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .foregroundStyle(Palette.ink)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct Badge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ink(11, .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1))
    }
}

private extension ModelState {
    var isPaused: Bool {
        if case .paused = self { true } else { false }
    }
}
