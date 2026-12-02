import SwiftUI
import WaoCore
import WaoInference

/// Which speech model to use. Choosing one that is not on the phone downloads nothing by itself: the setup card
/// below then asks for it, with its size.
struct ModelCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmingRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("โมเดลที่ใช้")
                .font(.ink(13, .medium))
                .foregroundStyle(Palette.tertiary)
                .padding([.horizontal, .top], 18)
            ForEach(SpeechModel.allCases, id: \.self) { choice in
                if choice != SpeechModel.allCases.first {
                    Divider().overlay(Palette.hairline).padding(.leading, 60)
                }
                row(choice)
            }
        }
        .card()
        .animation(.snappy, value: model.speechModel)
        .confirmationDialog("ลบ \(model.speechModel.title) ออกจากเครื่อง?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("ลบโมเดล", role: .destructive) { Task { await model.removeModel() } }
        } message: {
            Text("ดาวน์โหลดใหม่ได้ภายหลัง (\(model.speechModel.size))")
        }
    }

    private func row(_ choice: SpeechModel) -> some View {
        let chosen = choice == model.speechModel
        return VStack(alignment: .leading, spacing: 10) {
            Button { Task { await model.choose(choice) } } label: {
                HStack(alignment: .top, spacing: 14) {
                    RadioMark(on: chosen)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(choice.title).font(.ink(16, .medium))
                        Text("\(choice.maker) · \(choice.size)\n\(choice.strength)")
                            .font(.ink(13))
                            .foregroundStyle(Palette.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(status(choice))
                            .font(.ink(13, .medium))
                            .foregroundStyle(chosen ? Palette.ink : Palette.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canSwitchModel)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("model-\(choice.rawValue)")
            if chosen { removal.padding(.leading, 28 + 14) }
        }
        .padding(18)
    }

    @ViewBuilder private var removal: some View {
        switch model.model {
        case .missing:
            EmptyView()
        case .downloading, .paused, .failed:
            removalButton("ยกเลิกและลบที่โหลดไว้") { Task { await model.removeModel() } }
        case .ready:
            removalButton("ลบโมเดล") { confirmingRemoval = true }
        }
    }

    private func removalButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.ink(13, .medium))
            .underline()
            .buttonStyle(.plain)
            .disabled(!model.canSwitchModel)
            .accessibilityIdentifier("model-remove")
    }

    private func status(_ choice: SpeechModel) -> String {
        switch model.models[choice] ?? .missing {
        case .missing: choice == model.speechModel ? "ยังไม่ได้ดาวน์โหลด · เริ่มได้ที่ขั้นที่ 1" : "ยังไม่ได้ดาวน์โหลด"
        case .downloading(let progress): "กำลังดาวน์โหลด · \(progress.megabytes)"
        case .paused(let progress): "หยุดไว้ · \(progress.megabytes)"
        case .failed: "ดาวน์โหลดไม่สำเร็จ"
        case .ready: "พร้อมใช้บนเครื่อง"
        }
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
    var title: String {
        switch self {
        case .openThai: "OpenThai2.0 ASR"
        case .typhoonEdge: "Typhoon ASR Edge"
        case .lomasubOpen: "Lomasub-open"
        }
    }

    var maker: String {
        switch self {
        case .openThai: "iApp Technology"
        case .typhoonEdge: "Typhoon (typhoon-ai)"
        case .lomasubOpen: "lomasub"
        }
    }

    var size: String {
        switch self {
        case .openThai: "ประมาณ 1 GB"
        case .typhoonEdge: "ประมาณ 150 MB"
        case .lomasubOpen: "ประมาณ 100 MB"
        }
    }

    var strength: String {
        switch self {
        case .openThai: "ไทยปนอังกฤษ"
        case .typhoonEdge: "แนะนำ · เล็กและเร็ว เน้นภาษาไทย คำอังกฤษเขียนตามคลังคำศัพท์ · CC-BY-SA-4.0"
        case .lomasubOpen: "Whisper small ปรับมาสำหรับภาษาไทย แม่นกับภาษาไทยล้วน ไม่ใช้คลังคำศัพท์ · Apache-2.0"
        }
    }

    var credit: String {
        switch self {
        case .openThai: "ถอดเสียงด้วย OpenThai2.0-ASR · iApp Technology"
        case .typhoonEdge: "ถอดเสียงด้วย Typhoon ASR Edge · typhoon-ai · CC-BY-SA-4.0"
        case .lomasubOpen: "ถอดเสียงด้วย Lomasub-open · lomasub · Apache-2.0"
        }
    }
}
