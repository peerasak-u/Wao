import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct WaoWidgets: WidgetBundle {
    var body: some Widget {
        SessionActivityWidget()
        StartSessionControl()
    }
}

struct SessionActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WaoSessionAttributes.self) { context in
            HStack(spacing: 14) {
                WaoIcon(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("เว่า").font(.headline)
                    Text(context.state.phase.title).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                SessionButtons()
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.85))
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WaoIcon(size: 40).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text("เว่า").font(.headline)
                        Text(context.state.phase.title).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SessionButtons().padding(.top, 6)
                }
            } compactLeading: {
                WaoIcon(size: 22)
            } compactTrailing: {
                PhaseMark(phase: context.state.phase)
            } minimal: {
                WaoIcon(size: 22)
            }
            .keylineTint(.white)
        }
    }
}

/// "Open again" is always offered: the app may have been killed in the background, and only the Live Activity
/// is left to say so.
private struct SessionButtons: View {
    var body: some View {
        HStack(spacing: 10) {
            Button(intent: StartSessionIntent()) {
                Label("เปิดไมค์ใหม่", systemImage: "arrow.clockwise")
            }
            .tint(.white)
            Button(intent: EndSessionIntent()) {
                Label("ปิด", systemImage: "xmark")
            }
            .tint(.gray)
        }
        .font(.subheadline.weight(.medium))
        .buttonStyle(.bordered)
    }
}

private struct WaoIcon: View {
    let size: CGFloat

    var body: some View {
        Image("WaoIcon")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .accessibilityLabel("เว่า")
    }
}

private struct PhaseMark: View {
    let phase: WaoSessionAttributes.ContentState.Phase

    var body: some View {
        switch phase {
        case .ready:
            Circle().fill(.white.opacity(0.85)).frame(width: 7, height: 7)
        case .listening:
            Image(systemName: "waveform").foregroundStyle(.orange).symbolEffect(.variableColor.iterative)
        case .transcribing:
            ProgressView().tint(.white).controlSize(.mini)
        }
    }
}

private extension WaoSessionAttributes.ContentState.Phase {
    var title: String {
        switch self {
        case .ready: "พร้อมฟังจากคีย์บอร์ด"
        case .listening: "กำลังฟัง"
        case .transcribing: "กำลังถอดเสียง"
        }
    }
}

struct StartSessionControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.peerasak.wao.start-session") {
            ControlWidgetButton(action: StartSessionIntent()) {
                Label("เปิดไมค์เว่า", systemImage: "waveform")
            }
        }
        .displayName("เปิดไมค์เว่า")
        .description("เปิดเซสชันให้คีย์บอร์ดเว่าฟังได้ โดยไม่ต้องสลับแอป")
    }
}
