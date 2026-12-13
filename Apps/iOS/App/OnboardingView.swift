import SwiftUI
import WaoCore
import WaoInference

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var phase
    @StateObject private var guide = GuidePlayer()
    @State private var language = GuideLanguage.preferred
    private enum SettingsVisit { case idle, opening, away }
    @State private var visit = SettingsVisit.idle
    @State private var requestingMic = false
    @State private var alternative = false
    @State private var text = ""
    @State private var result = TrialResult()
    @FocusState private var focused: Bool

    private var step: OnboardingStep { model.onboarding }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack {
                    if step != .keyboard && step != .success {
                        Button { back() } label: {
                            Image(systemName: "chevron.left").frame(width: 44, height: 44)
                        }.accessibilityLabel("ย้อนกลับ")
                    }
                    Spacer()
                    Button("ข้ามไปก่อน") { finish() }.frame(minHeight: 44)
                }
                .font(.ink(15)).foregroundStyle(Palette.secondary)
                .overlay {
                    HStack(spacing: 5) {
                        ForEach(1...3, id: \.self) { i in
                            Capsule().fill(i <= step.number ? Palette.live : Palette.hairline)
                                .frame(width: 28, height: 4)
                        }
                    }.accessibilityLabel("ขั้นที่ \(step.number) จาก 3")
                }

                switch step {
                case .keyboard: keyboard
                case .verify: verify
                case .download: download
                case .trial: trial
                case .success: success
                case .replace: replace
                case .finished: EmptyView()
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24).padding(.bottom, 32)
            .frame(maxWidth: 460).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .disabled(requestingMic)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: phase) { _, phase in
            if phase == .background && visit == .opening { visit = .away }
            if phase == .background && guide.startup == .waitingForPiP { guide.stop() }
            if phase == .active && visit == .away {
                visit = .idle
                model.onboarding = .verify
            }
        }
        .onChange(of: step) { _, step in
            if step != .keyboard {
                visit = .idle
                guide.clear()
            }
        }
        .onChange(of: model.model.isReady) { _, ready in
            if step == .download && ready { model.onboarding = .trial }
        }
        .onDisappear { guide.clear() }
    }

    private func openGuideSettings() {
        visit = .opening
        GuidePlayer.openSettings()
    }

    @ViewBuilder private var settingsButton: some View {
        if guide.supported {
            switch guide.startup {
            case .preparing:
                ProgressView("กำลังเตรียมวิดีโอ…")
            case .waitingForPiP, .starting:
                ProgressView("กำลังเปิดคู่มือลอย…")
                Text("ถ้ามีหน้าต่างลอยอื่นอยู่ ให้ปิดก่อน หรือเปิดการตั้งค่าโดยไม่ใช้คู่มือลอย")
                    .font(.ink(14)).foregroundStyle(Palette.secondary)
            case .failed(let reason):
                Text(reason).font(.ink(14)).foregroundStyle(Palette.secondary)
                primary("ลองอีกครั้ง", icon: "pip.enter") {
                    if guide.ready { guide.start(didStart: openGuideSettings) }
                    else { Task { await guide.prepare(language) } }
                }
            case .idle:
                primary("เปิด \(language.settings)", icon: "gearshape.fill") {
                    guide.start(didStart: openGuideSettings)
                }
            }
            if guide.startup != .idle {
                Button("เปิด \(language.settings) โดยไม่ใช้คู่มือลอย") {
                    guide.stop()
                    openGuideSettings()
                }
            }
        } else {
            primary("เปิด \(language.settings)", icon: "gearshape.fill", action: openGuideSettings)
        }
    }

    @ViewBuilder private var keyboard: some View {
        heading("เพิ่มคีย์บอร์ดเว่า", "พิมพ์ไทยได้เหมือนเดิม อยากพูดแทนพิมพ์ก็แตะไมค์")
        ZStack {
            GuideVideo(guide: guide)
                .aspectRatio(9.0 / 7, contentMode: .fit)
                .background(Color(white: 0.1))
            if !guide.ready { KeyboardGuide(language: language).card() }
        }
        .clipShape(InkShape.card)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(language.settings) เว่า แตะ \(language.keyboards) เปิดเว่า เปิด \(language.access) แตะ \(language.allow) แล้วกลับเว่า \(language.rootHint)")
        .task(id: language) { await guide.prepare(language) }
        languagePicker
        Text(guide.supported ? "มีคู่มือลอยให้ดูระหว่างตั้งค่า" : "กลับมาดูวิธีตั้งค่าได้ทุกเมื่อ").font(.hand(21)).foregroundStyle(Palette.live)
        Text("เปิด \(language.access) เพื่อให้คีย์บอร์ดเชื่อมต่อกับเว่าตอนใช้ไมค์ เสียงจะถอดเป็นข้อความบนเครื่องนี้")
            .font(.ink(15)).foregroundStyle(Palette.secondary)
        settingsButton
        Button("ตั้งค่าแล้ว ลองสลับคีย์บอร์ด") { model.onboarding = .verify }
        help
    }

    private var languagePicker: some View {
        Menu {
            ForEach(GuideLanguage.allCases, id: \.self) { choice in
                Button(choice.name) { language = choice }
            }
        } label: {
            Label("ภาษาเมนูใน Settings · \(language.name)", systemImage: "globe")
                .font(.ink(15, .medium)).padding(.horizontal, 16).padding(.vertical, 10)
                .background(Palette.live.opacity(0.12), in: Capsule())
        }
    }

    private var help: some View {
        DisclosureGroup("หาเมนู \(language.keyboards) ไม่เจอ?", isExpanded: $alternative) {
            Text(language.manualPath)
                .padding(.top, 10)
        }.tint(Palette.ink).padding(16).card()
    }

    @ViewBuilder private var verify: some View {
        heading("เลือกคีย์บอร์ดเว่า", "กดปุ่มลูกโลกค้างไว้ แล้วเลือก เว่า\nเมื่อเชื่อมต่อได้จะไปขั้นถัดไปเอง")
        input
            .task(id: phase) {
                guard phase == .active else { return }
                let previous = KeyboardConnection.last
                focused = true
                while !Task.isCancelled {
                    if let current = KeyboardConnection.last, current != previous {
                        focused = false
                        text = ""
                        model.onboarding = model.model.isReady ? .trial : .download
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
        Button("ไม่เห็นไมค์? กลับไปเปิด \(language.access)") { back() }
        help
    }

    private var input: some View {
        TextField("แตะเพื่อเปิดคีย์บอร์ด", text: $text, axis: .vertical)
            .focused($focused).lineLimit(2...4).multilineTextAlignment(.leading)
            .padding(18).card().tint(Palette.live)
    }

    @ViewBuilder private var download: some View {
        heading("โหลดโมเดลภาษาไทย", "โหลดครั้งเดียว แล้วพูดแทนพิมพ์ได้แม้ออฟไลน์")
        Image(systemName: "waveform").font(.system(size: 68)).foregroundStyle(Palette.live).padding(32)
        Text(model.speechModel.title).font(.ink(20, .bold))
        switch model.model {
        case .missing: primary("ดาวน์โหลด \(model.speechModel.size)", icon: "arrow.down.circle") { model.download() }
        case .downloading(let progress):
            ProgressView(value: progress.fraction).tint(Palette.ready)
            Text(progress.megabytes)
            Button("พักการดาวน์โหลด") { model.pauseDownload() }
        case .paused(let progress):
            Text(progress.megabytes)
            primary("ดาวน์โหลดต่อ") { model.download() }
        case .failed(let reason, _):
            Text(reason).foregroundStyle(Palette.live)
            primary("ลองดาวน์โหลดอีกครั้ง") { model.download() }
        case .ready:
            primary("ลองพูด") { model.onboarding = .trial }
        }
    }

    @ViewBuilder private var trial: some View {
        if model.isKeyboardSessionOn {
            heading("แตะไมค์บนคีย์บอร์ดเว่า", "ลองพูดว่า “เดี๋ยวเจอกันที่ร้านเดิมนะ”\nพูดจบแล้วแตะเครื่องหมายถูก")
            input.task { focused = true }
                .onChange(of: text) { _, _ in checkResult() }
                .onChange(of: model.session) { _, _ in checkResult() }
            Label("กดลูกโลกค้างไว้เพื่อเลือกเว่า", systemImage: "globe")
            if case .failed(_, let reason) = model.session {
                Text(reason).foregroundStyle(Palette.live)
            } else if case .done(_, "") = model.session {
                Text("ไม่ได้ยินเสียงพูด แตะไมค์เพื่อลองอีกครั้ง").foregroundStyle(Palette.live)
            }
            Button("กลับไปตั้งค่าคีย์บอร์ด") { back() }
        } else {
            heading("ลองพูดประโยคแรก", "เปิดไมค์เพื่อให้คีย์บอร์ดเว่ารับเสียงจากคุณ")
            Image(systemName: "mic.fill").font(.system(size: 66)).padding(30).foregroundStyle(Palette.live)
            if model.micPermission == .denied {
                languagePicker
                Text("เปิดสิทธิ์ไมโครโฟนให้เว่า แล้วกลับมาลองอีกครั้ง")
                primary("เปิด \(language.settings)", icon: "gearshape.fill") { GuidePlayer.openSettings() }
            } else {
                Text("ไมค์จะเปิดค้างไว้ตามเวลาที่ตั้งไว้ แตะปุ่มที่หน้าหลักเพื่อปิดได้ทุกเมื่อ")
                primary(model.isLoading ? "กำลังเตรียมไมค์…" : "เปิดไมค์เพื่อลองพูด", icon: "mic.fill") {
                    requestingMic = true
                    Task {
                        await model.beginSession()
                        requestingMic = false
                    }
                }.disabled(model.isLoading)
            }
        }
    }

    private func checkResult() {
        guard case .done(let id, let spoken) = model.session,
              result.accept(id: id, transcript: spoken, field: text) else { return }
        focused = false
        model.onboarding = .success
    }

    @ViewBuilder private var success: some View {
        heading("เว่าได้แล้ว!", "ครั้งหน้าเลือกคีย์บอร์ดเว่า แล้วแตะไมค์เหมือนเมื่อกี้")
        if !result.spoken.isEmpty { Text(result.spoken).font(.ink(22)).padding(24).card() }
        Button("ลองพูดอีกครั้ง") { text = ""; model.onboarding = .trial }
        primary("ใช้เว่าแทนแป้นไทยเดิม") { model.onboarding = .replace }
        Button("เก็บทั้งสองแป้นไว้ แล้วเข้าใช้เว่า") { finish() }
    }

    @ViewBuilder private var replace: some View {
        heading("ใช้เว่าแทนแป้นไทย", "เก็บทั้งสองแป้นไว้ได้ ถ้ายังอยากใช้แป้นไทยเดิม")
        languagePicker
        Label(language.general, systemImage: "gearshape.fill")
        VStack(alignment: .leading, spacing: 20) {
            Label("แตะ \(language.edit)", systemImage: "pencil")
            Label("ลากเว่าไปไว้ตำแหน่งแป้นไทยเดิม", systemImage: "line.3.horizontal")
            Label("ถ้าไม่ใช้แป้นไทยเดิมแล้ว ลบเฉพาะแป้นนั้น แล้วแตะ \(language.done)", systemImage: "minus.circle")
        }.multilineTextAlignment(.leading).padding(20).card()
        primary("เข้าใช้เว่า") { finish() }
    }

    private func finish() {
        focused = false
        model.onboarding = .finished
    }

    private func back() {
        focused = false
        text = ""
        if step == .replace { model.onboarding = .success; return }
        Task {
            if model.isSessionLive { await model.endSession() }
            model.onboarding = .keyboard
        }
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.ink(28, .bold))
            Text(detail).foregroundStyle(Palette.secondary)
        }
    }

    private func primary(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if let icon { Image(systemName: icon) }
                Text(title)
            }.font(.ink(17, .semibold)).frame(maxWidth: .infinity, minHeight: 54).pill(prominent: true)
        }
    }
}
