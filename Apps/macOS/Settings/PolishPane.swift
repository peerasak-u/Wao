import SwiftUI
import WaoCore

/// เรียบเรียง: a second key that sends the text, never the sound, to a service the user already has, to fix words
/// misheard and turn a spoken list into a numbered one. The services are a list beside the chosen one's details; the
/// key itself is set in ปุ่มลัด.
struct PolishPane: View {
    @Environment(Polisher.self) private var polisher
    @Environment(SettingsModel.self) private var settings
    @Environment(Dictation.self) private var dictation

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { settings.pane = .keys } label: {
                Text("ปุ่มเรียบเรียงคือ \(dictation.title(of: .second)) เปลี่ยนได้ใน ปุ่มลัด ›")
                    .font(.ink(13))
                    .foregroundStyle(Palette.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 14)

            HStack(alignment: .firstTextBaseline) {
                Text("บริการ")
                    .font(.ink(13, .medium))
                    .foregroundStyle(Palette.tertiary)
                Spacer()
                CheckButton()
            }
            .padding(.top, 22)
            .padding(.bottom, 8)

            HStack(alignment: .top, spacing: 0) {
                ServiceList()
                    .frame(width: 230)
                    .frame(maxHeight: .infinity, alignment: .top)
                Rectangle().fill(Palette.hairline).frame(width: 1)
                Group {
                    if let provider = polisher.settings.provider {
                        ServiceDetail(provider: provider).id(provider)
                    } else {
                        NoServiceDetail()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))
        }
        .task { await polisher.checkAll() }
    }
}

private struct CheckButton: View {
    @Environment(Polisher.self) private var polisher

    var body: some View {
        Button {
            Task { await polisher.checkAll() }
        } label: {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
                    Text(label(now: context.date)).font(.ink(13))
                }
                .foregroundStyle(Palette.secondary)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(Pressable())
        .disabled(polisher.isChecking)
        .help("เช็กทุกบริการอีกครั้ง")
    }

    private func label(now: Date) -> String {
        if polisher.isChecking { return "กำลังเช็ก…" }
        guard let checked = polisher.checkedAt else { return "เช็ก" }
        let seconds = Int(now.timeIntervalSince(checked))
        if seconds < 60 { return "เช็กเมื่อสักครู่" }
        if seconds < 3600 { return "เช็กเมื่อ \(seconds / 60) นาทีที่แล้ว" }
        return "เช็กเมื่อ \(seconds / 3600) ชั่วโมงที่แล้ว"
    }
}

private struct ServiceList: View {
    @Environment(Polisher.self) private var polisher

    var body: some View {
        VStack(spacing: 0) {
            ServiceRow(title: "ไม่ใช้", version: nil, line: "ปุ่มเรียบเรียงจะวางข้อความเดิม", mark: .none,
                       selected: polisher.settings.provider == nil) { polisher.settings.provider = nil }
            ForEach(PolishProvider.allCases) { provider in
                let status = polisher.statuses[provider]
                Divider().overlay(Palette.hairline)
                ServiceRow(title: provider.spec.title, version: status?.version,
                           line: status?.line(for: provider) ?? "กำลังเช็ก…", mark: StatusMark(status?.readiness, chosen: polisher.settings.provider == provider),
                           selected: polisher.settings.provider == provider) { polisher.settings.provider = provider }
            }
        }
    }
}

/// The dot before a status: green when the service can run, the live colour when the user has something to fix.
/// A service not in use has nothing to fix, so its missing key or login stays quiet.
private enum StatusMark {
    case none, ready, problem

    init(_ readiness: ServiceStatus.Readiness?, chosen: Bool = true) {
        guard let readiness else { self = .none; return }
        if readiness.isProblem { self = chosen ? .problem : .none } else { self = .ready }
    }
}

private struct StatusText: View {
    let text: String
    let mark: StatusMark

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if mark == .ready {
                Circle().fill(Palette.ready).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0.height + 1 }
            }
            Text(text)
                .foregroundStyle(mark == .problem ? Palette.live : Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ServiceRow: View {
    let title: String
    let version: String?
    let line: String
    let mark: StatusMark
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .top, spacing: 10) {
                RadioDot(selected: selected).padding(.top, 3)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(title).font(.ink(14.5, .medium))
                        if let version {
                            Text(version).font(.ink(12)).foregroundStyle(Palette.tertiary)
                        }
                    }
                    StatusText(text: line, mark: mark).font(.ink(12.5))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(selected ? Palette.ink.opacity(0.05) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct RadioDot: View {
    let selected: Bool

    var body: some View {
        Circle()
            .strokeBorder(selected ? Palette.ink : Palette.tertiary, lineWidth: 1.5)
            .overlay { if selected { Circle().fill(Palette.ink).padding(3.5) } }
            .frame(width: 14, height: 14)
    }
}

private struct DetailField<Content: View>: View {
    let title: String
    var detail: String?
    var first = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !first { Divider().overlay(Palette.hairline) }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.ink(14, .medium))
                if let detail {
                    Text(detail)
                        .font(.ink(12.5))
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .padding(.vertical, 10)
        }
    }
}

private struct ServiceDetail: View {
    @Environment(Polisher.self) private var polisher
    let provider: PolishProvider

    var body: some View {
        let status = polisher.statuses[provider]
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(provider.spec.title).font(.ink(18, .semibold))
                Spacer()
                if let version = status?.version {
                    Text("v\(version)").font(.ink(12.5)).foregroundStyle(Palette.tertiary)
                }
            }
            .padding(.bottom, 4)

            DetailField(title: "สถานะ", first: true) {
                VStack(alignment: .leading, spacing: 2) {
                    StatusText(text: status?.readiness.summary ?? "กำลังเช็ก…", mark: StatusMark(status?.readiness))
                    if let remedy = status?.readiness.remedy {
                        Text(remedy).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let email = status?.email {
                        Text("เข้าสู่ระบบเป็น \(email)").foregroundStyle(Palette.secondary)
                    }
                    if let speed = provider.spec.speedNote {
                        Text(speed).foregroundStyle(Palette.secondary)
                    }
                }
                .font(.ink(12.5))
            }

            switch provider.spec.transport {
            case .api(let api):
                DetailField(title: "คีย์ API") {
                    KeyField(provider: provider, keyPage: api.keyPage)
                }
            case .cli(let tool):
                DetailField(title: "โปรแกรม", detail: "หาเจอเองในเครื่อง เปลี่ยนได้ถ้าติดตั้งไว้ที่อื่น") {
                    ProgramField(tool: tool, found: status.map { $0.path ?? "ไม่พบในเครื่อง" } ?? "กำลังหา…")
                }
            }

            DetailField(title: "โมเดล") {
                ModelChoice(provider: provider)
            }

            if provider == .codex, let model = polisher.codexModels.first(where: { $0.id == polisher.settings.model(for: .codex) }),
               let effort = polisher.settings.codexEffort(in: polisher.codexModels) {
                DetailField(title: "Thinking Effort", detail: "จำระดับแยกตามโมเดล ระดับสูงอาจใช้เวลานานขึ้น") {
                    Picker("Thinking Effort", selection: Binding(get: { effort }, set: {
                        polisher.settings.codexEfforts[model.id] = $0
                    })) {
                        ForEach(model.efforts, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    .labelsHidden()
                }
            }

            DetailField(title: "prompt", detail: "แต่ละโมเดลเลือก prompt ของตัวเองได้ คำของฉันยังต่อท้ายทุก prompt และถ้าคำตอบย้าย ตัด หรือเพิ่มคำ เว่าจะวางข้อความเดิมแทน") {
                PromptChoice(provider: provider)
            }

            TrialField(trial: polisher.trial) { polisher.tryIt() }

            Text("ส่งเฉพาะข้อความ ไม่ส่งเสียง ไปที่ \(provider.spec.title)")
                .font(.ink(12.5))
                .foregroundStyle(Palette.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
    }
}

private struct NoServiceDetail: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("เรียบเรียงคืออะไร").font(.ink(18, .semibold))
            paragraph("เว่าส่งข้อความที่ถอดได้ ไม่ส่งเสียง ไปให้บริการที่เลือก เพื่อแก้คำที่ฟังผิดและจัดเป็นข้อ ๆ ก่อนวาง")
            paragraph("บริการทางซ้ายอาจมีอยู่แล้ว: คีย์ API ของ \(titles(api: true)) หรือโปรแกรม \(titles(api: false)) ที่เข้าสู่ระบบไว้ในเครื่อง เลือกได้เลย")
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .font(.ink(14))
            .foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func titles(api: Bool) -> String {
        let titles = PolishProvider.allCases.filter { provider in
            if case .api = provider.spec.transport { api } else { !api }
        }.map(\.spec.title)
        guard titles.count > 1 else { return titles.joined() }
        return titles.dropLast().joined(separator: ", ") + " หรือ " + titles[titles.count - 1]
    }
}

/// A field that saves on return, on leaving it, or once typing pauses: a click on ลองดู does not take the focus, so
/// waiting for the field to lose it would try the old value.
private struct CommitField: View {
    let placeholder: String
    var secure = false
    let saved: String
    let commit: (String) -> Void
    @State private var draft: String
    @FocusState private var focused: Bool

    init(placeholder: String, secure: Bool = false, saved: String, commit: @escaping (String) -> Void) {
        self.placeholder = placeholder
        self.secure = secure
        self.saved = saved
        self.commit = commit
        _draft = State(initialValue: saved)
    }

    var body: some View {
        Group {
            if secure {
                SecureField(placeholder, text: $draft, prompt: Text(placeholder))
            } else {
                TextField(placeholder, text: $draft, prompt: Text(placeholder))
            }
        }
        .labelsHidden()
        .textFieldStyle(.plain)
        // Monospaced Thai spreads its letters apart, so the Thai placeholder keeps the app's font.
        .font(draft.isEmpty ? .ink(13) : .system(size: 12.5, design: .monospaced))
        .focused($focused)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(focused ? Palette.ink : Palette.hairline))
        .onChange(of: saved) { draft = saved }
        .onSubmit(save)
        .onChange(of: focused) { if !focused { save() } }
        .onDisappear(perform: save)
        .task(id: draft) {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { save() }
        }
    }

    private func save() {
        if draft != saved { commit(draft) }
    }
}

private struct KeyField: View {
    @Environment(Polisher.self) private var polisher
    let provider: PolishProvider
    let keyPage: URL

    var body: some View {
        HStack(spacing: 10) {
            CommitField(placeholder: "วางคีย์ที่นี่", secure: true, saved: polisher.key(for: provider)) {
                polisher.setKey($0, for: provider)
            }
            Link("รับคีย์…", destination: keyPage).font(.ink(13))
        }
    }
}

private struct ProgramField: View {
    @Environment(Polisher.self) private var polisher
    let tool: CLITool
    let found: String

    var body: some View {
        CommitField(placeholder: found, saved: polisher.settings.programs[tool] ?? "") {
            polisher.setProgram($0, for: tool)
        }
    }
}

private struct ModelChoice: View {
    @Environment(Polisher.self) private var polisher
    let provider: PolishProvider
    @State private var typing = false

    var body: some View {
        let chosen = polisher.settings.model(for: provider)
        let suggested = provider.spec.models
        VStack(alignment: .leading, spacing: 2) {
            if provider == .codex, !polisher.codexModels.isEmpty {
                Picker("โมเดล", selection: Binding(get: { chosen }, set: {
                    typing = false
                    polisher.settings.setModel($0, for: provider)
                })) {
                    if !polisher.codexModels.contains(where: { $0.id == chosen }) {
                        Text(chosen).tag(chosen)
                    }
                    ForEach(polisher.codexModels) { Text($0.title).tag($0.id) }
                }
                .labelsHidden()
            } else {
                ForEach(suggested) { model in
                    ModelRow(title: model.title, id: model.id, note: model.note, selected: chosen == model.id) {
                        typing = false
                        polisher.settings.setModel(model.id, for: provider)
                    }
                }
                if !suggested.contains(where: { $0.id == chosen }) {
                    ModelRow(title: chosen, id: nil, note: "ใส่เอง", selected: true) { typing = true }
                }
                if provider == .codex && !polisher.isChecking {
                    Text("โหลดรายการจาก Codex ไม่ได้ เลือกโมเดลแนะนำหรือใส่ชื่อเองได้")
                        .font(.ink(12))
                        .foregroundStyle(Palette.secondary)
                }
            }
            if typing {
                CommitField(placeholder: "ชื่อโมเดล เช่น \(provider.spec.defaultModel)", saved: custom(chosen)) {
                    polisher.settings.setModel($0, for: provider)
                }
                .padding(.top, 4)
            } else {
                Button { typing = true } label: {
                    Text("＋ ใส่ชื่อโมเดลเอง")
                        .font(.ink(13))
                        .foregroundStyle(Palette.secondary)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func custom(_ chosen: String) -> String {
        provider.spec.models.contains { $0.id == chosen } ? "" : chosen
    }
}

private struct ModelRow: View {
    let title: String
    let id: String?
    let note: String?
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .center, spacing: 9) {
                RadioDot(selected: selected)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.ink(14))
                    if let id {
                        Text(id).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Palette.tertiary)
                    }
                }
                Spacer(minLength: 8)
                if let note {
                    Text(note).font(.ink(12)).foregroundStyle(Palette.secondary)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The prompt the chosen model uses: มาตรฐาน or one the user wrote. มาตรฐาน cannot be changed, so editing it starts a
/// new prompt from its text.
private struct PromptChoice: View {
    @Environment(Polisher.self) private var polisher
    let provider: PolishProvider
    @State private var editing: PromptPreset?

    var body: some View {
        let chosen = polisher.settings.preset(for: provider)
        VStack(alignment: .leading, spacing: 2) {
            ForEach([PromptPreset.standard] + polisher.settings.presets) { preset in
                ModelRow(title: preset.name, id: nil, note: preset.isStandard ? "ค่าเริ่มต้น" : nil,
                         selected: chosen.id == preset.id) {
                    polisher.settings.setPreset(preset.id, for: provider)
                }
            }
            HStack(spacing: 14) {
                textButton("แก้ prompt…") {
                    editing = chosen.isStandard ? PromptPreset(name: newName, text: chosen.text) : chosen
                }
                if !chosen.isStandard {
                    textButton("คืนค่าเดิม") { polisher.settings.setPreset(PromptPreset.standard.id, for: provider) }
                }
            }
        }
        .sheet(item: $editing) { draft in
            PromptEditor(draft: draft, isNew: !polisher.settings.presets.contains { $0.id == draft.id }) { saved in
                if polisher.settings.savePreset(saved) { polisher.settings.setPreset(saved.id, for: provider) }
            } delete: {
                polisher.settings.deletePreset(draft.id)
            }
        }
    }

    private var newName: String {
        let names = Set(polisher.settings.presets.map(\.name))
        return (1...).lazy.map { $0 == 1 ? "prompt ของฉัน" : "prompt ของฉัน \($0)" }.first { !names.contains($0) }!
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.ink(13))
                .foregroundStyle(Palette.secondary)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A prompt's name and text. Saving a blank one is not allowed: there would be nothing to tell the model.
private struct PromptEditor: View {
    let isNew: Bool
    let save: (PromptPreset) -> Void
    let delete: () -> Void
    @State private var draft: PromptPreset
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    init(draft: PromptPreset, isNew: Bool, save: @escaping (PromptPreset) -> Void, delete: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        self.isNew = isNew
        self.save = save
        self.delete = delete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "prompt ใหม่" : "แก้ prompt").font(.ink(20, .semibold))
            Text(isNew
                 ? "เริ่มจากมาตรฐาน ซึ่งแก้ไม่ได้ บันทึกแล้วจะเป็น prompt ของคุณ ใช้กับโมเดลอื่นได้ด้วย"
                 : "ทุกโมเดลที่เลือก prompt นี้จะใช้ข้อความที่แก้")
                .font(.ink(13))
                .foregroundStyle(Palette.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("ชื่อ", text: $draft.name, prompt: Text("ชื่อ"))
                .textFieldStyle(.plain)
                .font(.ink(14))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline))
            TextEditor(text: $draft.text)
                .font(.ink(13))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 320)
                .card()
            Text("เว่าส่งข้อความที่ถอดได้ใน <transcript> ต่อจาก prompt นี้ และต่อคำของฉันท้าย prompt ให้เอง")
                .font(.ink(12.5))
                .foregroundStyle(Palette.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !isNew {
                    Button("ลบ", role: .destructive) { confirmingDelete = true }
                }
                Spacer()
                Button("ยกเลิก", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("บันทึก") {
                    save(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.isUsable || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
        .font(.ink(14))
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .background(Palette.canvas)
        .alert("ลบ \(draft.name)?", isPresented: $confirmingDelete) {
            Button("ลบ", role: .destructive) {
                delete()
                dismiss()
            }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text("โมเดลที่ใช้ prompt นี้จะกลับไปใช้มาตรฐาน")
        }
    }
}

/// ลองดู: the sample list through the chosen service, with what came back and how long it took.
private struct TrialField: View {
    let trial: Polisher.Trial?
    let run: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().overlay(Palette.hairline)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ลองดู").font(.ink(14, .medium))
                        Text("“\(Polisher.sample)”")
                            .font(.ink(12.5))
                            .foregroundStyle(Palette.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    PillButton(title: running ? "กำลังลอง…" : "ลองดู", action: run)
                        .disabled(running)
                }
                if let trial, let outcome = trial.outcome {
                    result(outcome, seconds: trial.seconds)
                }
            }
            .padding(.vertical, 10)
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
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                InkNote(failure(outcome), warning: true)
                time
            }
        }
    }
}
