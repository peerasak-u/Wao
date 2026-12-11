import AVFoundation
import Combine
import SwiftUI
import WaoCore

/// The microphones in the user's order: dictation records from the first one connected.
struct MicrophonePane: View {
    @Environment(Microphones.self) private var microphones
    @State private var test = MicrophoneTest()
    @State private var permission = Recorder.permission
    @State private var target: Int?
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let entries = microphones.order.entries
        let choice = microphones.choice
        VStack(alignment: .leading, spacing: 0) {
            if permission != .authorized {
                InkSection {
                    MicrophonePermission(status: $permission)
                }
            }

            InkSection(note: "เว่าใช้ไมโครโฟนตัวแรกในรายการที่เชื่อมต่ออยู่ ลากหรือกดลูกศรเพื่อเรียงลำดับ") {
                ForEach(Array(entries.enumerated()), id: \.element.key) { index, entry in
                    Row(
                        number: index + 1, entry: entry,
                        detail: entry == .systemDefault ? microphones.systemDefaultName : nil,
                        status: status(of: entry, choice: choice),
                        isFirst: index == 0, isLast: index == entries.count - 1,
                        moveUp: { microphones.moveUp(at: index) },
                        moveDown: { microphones.moveDown(at: index) },
                        forget: entry.microphone.map { microphone in { microphones.forget(id: microphone.id) } })
                        .overlay(alignment: .top) {
                            if target == index { Rectangle().fill(Palette.ink).frame(height: 2) }
                        }
                        .draggable(Self.dragPrefix + String(index)) {
                            Text(entry.microphone?.name ?? "ค่าเริ่มต้นของระบบ").font(.ink(15))
                        }
                        .dropDestination(for: String.self) { items, _ in
                            drop(items, onto: index)
                        } isTargeted: { over in
                            if over { target = index } else if target == index { target = nil }
                        }
                }
            }

            InkSection {
                TestRow(test: test, allowed: permission == .authorized) {
                    test.record(from: microphones.deviceToRecord)
                }
            }
        }
        .onReceive(poll) { _ in permission = Recorder.permission }
        .onDisappear { test.cancel() }
    }

    /// Marks a row being dragged, so text dropped from elsewhere never reorders the list.
    private static let dragPrefix = "wao-microphone:"

    /// The dragged row takes the place of the row it is dropped on.
    private func drop(_ items: [String], onto index: Int) -> Bool {
        target = nil
        guard let item = items.first, item.hasPrefix(Self.dragPrefix),
              let from = Int(item.dropFirst(Self.dragPrefix.count)), from != index,
              microphones.order.entries.indices.contains(from) else { return false }
        microphones.move(fromOffsets: [from], toOffset: from < index ? index + 1 : index)
        return true
    }

    private func status(of entry: MicrophoneOrder.Entry, choice: MicrophoneOrder.Entry) -> Row.Status? {
        if entry == choice { return .inUse }
        guard let microphone = entry.microphone, microphones.connected[microphone.id] == nil else { return nil }
        return .disconnected
    }
}

private extension MicrophoneOrder.Entry {
    var key: String { microphone?.id ?? "" }
}

private struct Row: View {
    enum Status { case inUse, disconnected }

    let number: Int
    let entry: MicrophoneOrder.Entry
    let detail: String?
    let status: Status?
    let isFirst: Bool
    let isLast: Bool
    let moveUp: () -> Void
    let moveDown: () -> Void
    let forget: (() -> Void)?

    var body: some View {
        InkRowBox {
            HStack(spacing: 10) {
                Text("\(number)")
                    .font(.ink(13).monospacedDigit())
                    .foregroundStyle(Palette.tertiary)
                    .frame(minWidth: 16, alignment: .trailing)
                Text(entry.microphone?.name ?? "ค่าเริ่มต้นของระบบ")
                    .font(.ink(15))
                    .lineLimit(1)
                    .foregroundStyle(status == .disconnected ? Palette.tertiary : Palette.ink)
                if let detail {
                    Text(detail).font(.ink(13)).lineLimit(1).foregroundStyle(Palette.tertiary)
                }
                switch status {
                case .inUse:
                    InkBadge(text: "กำลังใช้")
                case .disconnected:
                    Text("ไม่ได้เชื่อมต่อ").font(.ink(13)).foregroundStyle(Palette.tertiary)
                case nil:
                    EmptyView()
                }
                Spacer(minLength: 8)
                Grip().help("ลากเพื่อเรียงลำดับ")
                InkIconButton(symbol: "arrow.up", help: "เลื่อนขึ้น", action: moveUp)
                    .disabled(isFirst)
                InkIconButton(symbol: "arrow.down", help: "เลื่อนลง", action: moveDown)
                    .disabled(isLast)
                InkIconButton(symbol: "xmark", help: "ลบออกจากรายการ") { forget?() }
                    .opacity(forget == nil ? 0 : 1)
                    .disabled(forget == nil)
            }
        }
        .contentShape(Rectangle())
    }
}

/// ⋮⋮, the handle a row drags by.
private struct Grip: View {
    var body: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                GridRow {
                    Circle().frame(width: 3, height: 3)
                    Circle().frame(width: 3, height: 3)
                }
            }
        }
        .foregroundStyle(Palette.tertiary)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }
}

private struct TestRow: View {
    let test: MicrophoneTest
    let allowed: Bool
    let record: () -> Void

    var body: some View {
        InkRow(title: "ทดสอบไมโครโฟน",
               detail: "อัดเสียง \(Int(MicrophoneTest.length)) วินาทีแล้วเล่นให้ฟัง เสียงอยู่บนเครื่องนี้เท่านั้น") {
            if test.phase == .idle {
                PillButton(title: "อัดเสียง", action: record)
                    .disabled(!allowed)
                    .opacity(allowed ? 1 : 0.4)
            } else {
                PillButton(title: "หยุด", action: test.stop)
            }
        }
        switch test.phase {
        case .recording(let since):
            HStack(spacing: 12) {
                StrokeProgress(value: Double(test.level))
                Text(timerInterval: since...since.addingTimeInterval(MicrophoneTest.length), countsDown: true)
                    .font(.ink(13).monospacedDigit())
                    .foregroundStyle(Palette.tertiary)
            }
            .padding(.top, 10)
        case .playing:
            InkNote("กำลังเล่นเสียงที่อัดไว้…")
        case .idle:
            EmptyView()
        }
        if let error = test.error { InkNote(error, warning: true) }
    }
}
