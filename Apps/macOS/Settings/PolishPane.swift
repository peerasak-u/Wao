import KeyboardShortcuts
import SwiftUI
import WaoCore

/// เรียบเรียง: a second key that sends the text, never the sound, to a service the user already has, to fix words
/// misheard and turn a spoken list into a numbered one.
struct PolishPane: View {
    @Environment(Polisher.self) private var polisher

    var body: some View {
        @Bindable var polisher = polisher
        VStack(alignment: .leading, spacing: 0) {
            InkSection(note: "ระหว่างเรียบเรียง กด esc เพื่อวางข้อความเดิมทันที") {
                InkRow(title: "ปุ่มเรียบเรียง", detail: "พูดแล้วเรียบเรียงก่อนวาง หรือแตะตอนจบเพื่อเรียบเรียงครั้งนี้") {
                    KeyboardShortcuts.Recorder(for: .polish)
                }
                InkRow(title: "เรียบเรียงทุกครั้ง", detail: "ปุ่มพูดจะเรียบเรียงทุกครั้ง ส่วนปุ่มเรียบเรียงจะวางทันทีโดยไม่เรียบเรียง") {
                    Toggle("เรียบเรียงทุกครั้ง", isOn: $polisher.settings.alwaysPolish)
                        .toggleStyle(InkSwitch())
                        .labelsHidden()
                }
            }

            InkSection(title: "บริการ", note: note) {
                InkRow(title: "ใช้บริการ") {
                    Picker("ใช้บริการ", selection: $polisher.settings.provider) {
                        Text("ไม่ใช้").tag(PolishProvider?.none)
                        ForEach(PolishProvider.allCases) { Text($0.spec.title).tag(Optional($0)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if let provider = polisher.settings.provider {
                    switch provider.spec.transport {
                    case .api(let api):
                        InkRow(title: "คีย์ API", detail: polisher.readiness.statusLine) {
                            HStack(spacing: 10) {
                                Link("รับคีย์…", destination: api.keyPage).font(.ink(13))
                                SecureField("คีย์ API", text: $polisher.apiKey, prompt: Text("วางคีย์ที่นี่"))
                                    .labelsHidden()
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 220)
                            }
                        }
                    case .cli:
                        InkRow(title: provider.spec.title, detail: provider.spec.speedNote) {
                            Text(polisher.readiness.statusLine)
                                .font(.ink(14))
                                .foregroundStyle(polisher.readiness.isProblem ? Palette.live : Palette.ink)
                        }
                    }
                    InkRow(title: "โมเดล") {
                        TextField("โมเดล", text: $polisher.model, prompt: Text(provider.spec.defaultModel))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                    }
                    TrialRow(trial: polisher.trial) { polisher.tryIt() }
                }
            }
        }
        .task(id: polisher.settings.provider) { await polisher.refreshReadiness() }
    }

    private var note: String {
        guard let provider = polisher.settings.provider else {
            return "เลือกบริการที่มีอยู่แล้ว ใช้คีย์ API หรือโปรแกรม Claude Code, Codex, Antigravity ที่ติดตั้งและเข้าสู่ระบบไว้ในเครื่อง"
        }
        return "ส่งเฉพาะข้อความ ไม่ส่งเสียง ไปที่ \(provider.spec.title) เพื่อแก้คำที่ฟังผิดและจัดรูปแบบ เช่น ทำเป็นข้อ ๆ"
    }
}

/// ลองดู: the sample list through the chosen service, with what came back and how long it took.
private struct TrialRow: View {
    let trial: Polisher.Trial?
    let run: () -> Void

    var body: some View {
        InkRowBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ลองดู").font(.ink(15))
                        Text("“\(Polisher.sample)”")
                            .font(.ink(13))
                            .foregroundStyle(Palette.tertiary)
                    }
                    Spacer(minLength: 12)
                    PillButton(title: running ? "กำลังลอง…" : "ลองดู", action: run)
                        .disabled(running)
                }
                if let trial, let outcome = trial.outcome {
                    result(outcome, seconds: trial.seconds)
                }
            }
        }
    }

    /// The notice without "วางข้อความเดิมแล้ว": a trial pastes nothing.
    private func failure(_ outcome: PolishOutcome) -> String {
        switch outcome.notice {
        case .failed(let reason): "เรียบเรียงไม่สำเร็จ: \(reason)"
        case .timedOut: "เรียบเรียงไม่ทัน"
        case .needsSetup, nil: PolishNotice.needsSetup.text
        }
    }

    private var running: Bool { trial != nil && trial?.outcome == nil }

    @ViewBuilder private func result(_ outcome: PolishOutcome, seconds: Double) -> some View {
        let time = Text(String(format: "%.1f วินาที", seconds)).font(.ink(12).monospacedDigit()).foregroundStyle(Palette.tertiary)
        if case .polished(let text) = outcome {
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.ink(14))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                time
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        } else {
            VStack(alignment: .leading, spacing: 4) {
                InkNote(failure(outcome), warning: true)
                time
            }
        }
    }
}
