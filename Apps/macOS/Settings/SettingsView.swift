import Observation
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, keys, microphone, models, words, polish, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "ทั่วไป"
        case .keys: "ปุ่มลัด"
        case .microphone: "ไมโครโฟน"
        case .models: "โมเดล"
        case .words: "คำของฉัน"
        case .polish: "เรียบเรียง"
        case .about: "เกี่ยวกับ"
        }
    }
}

@MainActor @Observable
final class SettingsModel {
    var pane = SettingsPane.general
}

struct SettingsView: View {
    @Environment(SettingsModel.self) private var settings

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Palette.hairline).frame(width: 1).ignoresSafeArea()
            ScrollView { page }
                .screenBackground()
        }
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .frame(minWidth: 900, minHeight: 460)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(settings.pane.title).font(.ink(28, .bold))
            pane
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPane.allCases) { pane in
                SidebarItem(pane: pane, selected: settings.pane == pane) { settings.pane = pane }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .frame(width: 180)
    }

    @ViewBuilder private var pane: some View {
        switch settings.pane {
        case .general: GeneralPane()
        case .keys: KeysPane()
        case .microphone: MicrophonePane()
        case .models: ModelsPane()
        case .words: WordsPane()
        case .polish: PolishPane()
        case .about: AboutPane()
        }
    }
}

/// The pane in view carries a ไม้เอก beside its name.
private struct SidebarItem: View {
    let pane: SettingsPane
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 10) {
                Image(decorative: "MaiEk")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 16)
                    .opacity(selected ? 1 : 0)
                Text(pane.title)
                    .font(.ink(15, selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.ink : Palette.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
