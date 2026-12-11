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

/// iOS shows a Live Activity on the Lock Screen whenever it shows one in the Dynamic Island, so the Lock Screen
/// gets one slim row: the app's icon, the phase, and a single way to close.
struct SessionActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WaoSessionAttributes.self) { context in
            SessionRow(phase: context.state.phase, iconSize: 38)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    SessionRow(phase: context.state.phase, iconSize: 42)
                        .padding(.horizontal, 4)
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

/// Tapping the row opens the mic again in the background, for an app iOS killed while the Live Activity stayed up;
/// the one button closes the session.
private struct SessionRow: View {
    let phase: WaoSessionAttributes.ContentState.Phase
    let iconSize: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Button(intent: StartSessionIntent()) {
                HStack(spacing: 12) {
                    WaoIcon(size: iconSize)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("เว่า").font(.headline)
                        Text(phase.title).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(intent: EndSessionIntent()) {
                Text("ปิด")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)
        }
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

/// Nothing while waiting: iOS puts its own orange dot beside the island while the mic is open.
private struct PhaseMark: View {
    let phase: WaoSessionAttributes.ContentState.Phase

    var body: some View {
        switch phase {
        case .ready:
            EmptyView()
        case .listening:
            Image(systemName: "ellipsis")
                .foregroundStyle(.white)
                .symbolEffect(.variableColor.iterative)
                .accessibilityLabel("กำลังฟัง")
        case .transcribing:
            ProgressView().tint(.white).controlSize(.mini)
        }
    }
}

private extension WaoSessionAttributes.ContentState.Phase {
    var title: String {
        switch self {
        case .ready: "พร้อมฟัง"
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
