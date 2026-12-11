import AVFoundation
import Combine
import SwiftUI
import WaoCore

/// The microphones in the user's order: dictation records from the first one connected.
struct MicrophonePane: View {
    @Environment(Microphones.self) private var microphones
    @State private var test = MicrophoneTest()
    @State private var permission = Recorder.permission
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let entries = microphones.order.entries
        let choice = microphones.choice
        // A List rather than a Form, so rows drag to reorder.
        List {
            if permission != .authorized {
                Section {
                    MicrophonePermission(status: $permission)
                }
            }

            Section {
                ForEach(Array(entries.enumerated()), id: \.element.key) { index, entry in
                    Row(
                        number: index + 1, entry: entry,
                        detail: entry == .systemDefault ? microphones.systemDefaultName : nil,
                        status: status(of: entry, choice: choice),
                        isFirst: index == 0, isLast: index == entries.count - 1,
                        moveUp: { microphones.moveUp(at: index) },
                        moveDown: { microphones.moveDown(at: index) },
                        forget: entry.microphone.map { microphone in { microphones.forget(id: microphone.id) } })
                }
                .onMove { microphones.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("เว่าใช้ไมโครโฟนตัวแรกในรายการที่เชื่อมต่ออยู่")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                TestRow(test: test, allowed: permission == .authorized) {
                    test.record(from: microphones.deviceToRecord)
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .onReceive(poll) { _ in permission = Recorder.permission }
        .onDisappear { test.cancel() }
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
        HStack(spacing: 10) {
            Text("\(number)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 16, alignment: .trailing)
            Text(entry.microphone?.name ?? "ค่าเริ่มต้นของระบบ")
                .lineLimit(1)
                .foregroundStyle(status == .disconnected ? .secondary : .primary)
            if let detail {
                Text(detail).lineLimit(1).foregroundStyle(.secondary)
            }
            switch status {
            case .inUse:
                Text("กำลังใช้")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.green.opacity(0.15), in: Capsule())
            case .disconnected:
                Text("ไม่ได้เชื่อมต่อ").font(.caption).foregroundStyle(.secondary)
            case nil:
                EmptyView()
            }
            Spacer(minLength: 8)
            Grip().help("ลากเพื่อจัดลำดับ")
            Button(action: moveUp) { Label("เลื่อนขึ้น", systemImage: "arrow.up") }
                .disabled(isFirst)
                .help("เลื่อนขึ้น")
            Button(action: moveDown) { Label("เลื่อนลง", systemImage: "arrow.down") }
                .disabled(isLast)
                .help("เลื่อนลง")
            Button { forget?() } label: { Label("ลบออกจากรายการ", systemImage: "xmark") }
                .help("ลบออกจากรายการ")
                .opacity(forget == nil ? 0 : 1)
                .disabled(forget == nil)
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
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
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }
}

private struct TestRow: View {
    let test: MicrophoneTest
    let allowed: Bool
    let record: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("ทดสอบไมโครโฟน")
                Text("อัดเสียง \(Int(MicrophoneTest.length)) วินาทีแล้วเล่นให้ฟัง เสียงอยู่บนเครื่องนี้เท่านั้น")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if test.phase == .idle {
                Button(action: record) { Label("อัดเสียง", systemImage: "mic") }
                    .disabled(!allowed)
            } else {
                Button(action: test.stop) { Label("หยุด", systemImage: "stop.fill") }
            }
        }
        switch test.phase {
        case .recording(let since):
            HStack {
                ProgressView(value: Double(test.level))
                Text(timerInterval: since...since.addingTimeInterval(MicrophoneTest.length), countsDown: true)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        case .playing:
            Label("กำลังเล่นเสียงที่อัดไว้…", systemImage: "speaker.wave.2")
                .foregroundStyle(.secondary)
        case .idle:
            EmptyView()
        }
        if let error = test.error {
            Text(error).font(.callout).foregroundStyle(.red)
        }
    }
}
