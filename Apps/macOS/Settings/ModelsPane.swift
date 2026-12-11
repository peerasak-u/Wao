import SwiftUI
import WaoCore
import WaoInference

/// Every model, with its download. The radio picks the model in use; choosing one not on the Mac downloads it.
struct ModelsPane: View {
    @Environment(ModelLibrary.self) private var library
    @State private var removing: SpeechModel?

    var body: some View {
        Form {
            Section {
                ForEach(SpeechModel.allCases, id: \.self) { model in
                    ModelRow(model: model, state: library.state(model), chosen: library.chosen == model,
                             choose: { library.choose(model) },
                             download: { library.download(model) },
                             pause: { library.pause(model) },
                             cancel: { library.remove(model) },
                             delete: { removing = model })
                }
            } footer: {
                Text("ถอดเสียงบนเครื่องนี้ทั้งหมด ดาวน์โหลดโมเดลครั้งเดียว เสียงและข้อความไม่ออกนอกเครื่อง")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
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
        HStack(alignment: .top, spacing: 12) {
            Button(action: choose) {
                Image(systemName: chosen ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(chosen ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
            .accessibilityLabel(chosen ? "ใช้อยู่" : "ใช้โมเดลนี้")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(model.title).font(.headline)
                    if model == .standard { Badge(text: "แนะนำ", tint: .accentColor) }
                    if model.supportsVocabulary { Badge(text: "คำของฉัน", tint: .purple) }
                }
                Text("\(model.maker) · \(model.size)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(model.summary)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                progress
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: choose)

            actions
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var progress: some View {
        switch state {
        case .downloading(let progress), .paused(let progress):
            ProgressView(value: progress.fraction)
                .progressViewStyle(.linear)
                .padding(.top, 2)
            Text("\(state.isPaused ? "หยุดไว้" : "กำลังดาวน์โหลด") · \(progress.megabytes)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        case .failed(let reason, _):
            Text("ดาวน์โหลดไม่สำเร็จ: \(reason)")
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
        case .missing, .ready:
            EmptyView()
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 6) {
            switch state {
            case .missing:
                Button("ดาวน์โหลด", action: download)
            case .downloading:
                icon("pause.circle", "หยุดไว้ก่อน", pause)
                icon("xmark.circle", "ยกเลิกและลบที่โหลดไว้", cancel)
            case .paused:
                Button("ดาวน์โหลดต่อ", action: download)
                icon("xmark.circle", "ยกเลิกและลบที่โหลดไว้", cancel)
            case .failed:
                Button("ลองอีกครั้ง", action: download)
                icon("xmark.circle", "ยกเลิกและลบที่โหลดไว้", cancel)
            case .ready:
                icon("trash", "ลบออกจากเครื่อง", delete)
            }
        }
        .controlSize(.small)
    }

    private func icon(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15))
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct Badge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(tint)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

private extension ModelState {
    var isPaused: Bool {
        if case .paused = self { true } else { false }
    }
}
