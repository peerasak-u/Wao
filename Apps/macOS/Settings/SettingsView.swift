import Observation
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, microphone, models, words, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "ทั่วไป"
        case .microphone: "ไมโครโฟน"
        case .models: "โมเดล"
        case .words: "คำของฉัน"
        case .about: "เกี่ยวกับ"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .microphone: "mic"
        case .models: "square.stack.3d.up"
        case .words: "text.book.closed"
        case .about: "info.circle"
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
        @Bindable var settings = settings
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $settings.pane) { pane in
                Label(pane.title, systemImage: pane.symbol).tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 180, max: 220)
        } detail: {
            Group {
                switch settings.pane {
                case .general: GeneralPane()
                case .microphone: MicrophonePane()
                case .models: ModelsPane()
                case .words: WordsPane()
                case .about: AboutPane()
                }
            }
            .navigationTitle(settings.pane.title)
        }
        .frame(minWidth: 680, minHeight: 460)
    }
}
