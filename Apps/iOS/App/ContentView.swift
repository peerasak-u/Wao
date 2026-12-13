import SwiftUI
import WaoCore
import WaoInference

@main
struct WaoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let bar = UINavigationBarAppearance()
        bar.configureWithTransparentBackground()
        bar.titleTextAttributes = [.font: InkFont.ui(17, .semibold, fallback: .semibold), .foregroundColor: Palette.Native.ink]
        bar.largeTitleTextAttributes = [.font: InkFont.ui(32, .bold, fallback: .bold), .foregroundColor: Palette.Native.ink]
        bar.backButtonAppearance.normal.titleTextAttributes = [.font: InkFont.ui(17)]
        let scrolled = bar.copy()
        scrolled.backgroundColor = Palette.Native.canvas(0.92)
        scrolled.shadowColor = Palette.Native.hairline
        UINavigationBar.appearance().scrollEdgeAppearance = bar
        UINavigationBar.appearance().standardAppearance = scrolled
        UINavigationBar.appearance().tintColor = Palette.Native.ink
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .onOpenURL { url in
                    guard url.scheme == "wao", url.host == "session" else { return }
                    if model.onboarding == .finished || model.onboarding == .trial {
                        Task { await model.beginSessionFromKeyboard() }
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background: model.commitVocabularyNow()
                    case .active:
                        model.refreshPermission()
                        if model.onboarding == .finished { Task { await model.beginSessionIfWanted() } }
                    default: break
                    }
                }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.onboarding != .finished {
                OnboardingView()
            } else {
                NavigationStack {
                    HomeScreen()
                        .navigationTitle("เว่า")
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationDestination(for: SettingsRoute.self) { $0.screen }
                        .navigationDestination(for: VocabularyRoute.self) { $0.screen }
                        .navigationDestination(for: CreditsRoute.self) { $0.screen }
                }
            }
        }
        .alert("เกิดข้อผิดพลาด", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("ตกลง") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }
}

/// One ไม้เอก says whether the keyboard can dictate. Tap it to open or close the session; the screen turns the
/// orange of iOS's mic dot while it is open. Everything else lives in Settings.
private struct HomeScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var keyboardReady = true

    private var on: Bool { model.isKeyboardSessionOn }
    private var ink: Color { on ? Palette.onLive : Palette.ink }

    /// What must happen before a session can open, first thing first.
    private enum Blocker { case model, mic }

    private var blocker: Blocker? {
        if on { return nil }
        if !model.model.isReady { return .model }
        if model.micPermission != .granted { return .mic }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 24)
            stroke
            words
                .padding(.top, 22)
            action
                .padding(.top, 18)
            Spacer(minLength: 24)
            length
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(remaining(at: context.date))
            }
                .font(.ink(14).monospacedDigit())
                .opacity(0.7)
                .frame(minHeight: 22)
                .padding(.top, 6)
            keyboardHint
                .padding(.top, 6)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .foregroundStyle(ink)
        .font(.ink(16))
        .background { background.ignoresSafeArea() }
        .animation(.easeInOut(duration: 0.6), value: on)
        .animation(.snappy, value: model.session.isBusy)
        .sensoryFeedback(trigger: on) { _, now in now ? .start : .stop }
        .onAppear(perform: refreshKeyboard)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshKeyboard() }
            if phase == .background { model.arrivedFromKeyboard = false }
        }
    }

    private var background: some View {
        ZStack {
            on ? Palette.live : Palette.canvas
            DotGrid(color: on ? Palette.onLive.opacity(0.18) : Palette.dot)
                .mask(LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .clear, location: 0.55),
                ], startPoint: .top, endPoint: .bottom))
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            if on && model.arrivedFromKeyboard {
                BackHint().transition(.opacity)
            }
            Spacer()
            NavigationLink(value: SettingsRoute.settings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.ink(16, .medium))
                    .frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(ink.opacity(0.3), lineWidth: 1.5))
                    .contentShape(Circle())
            }
            .buttonStyle(Pressable(scale: 0.92))
            .accessibilityLabel("ตั้งค่า")
            .accessibilityIdentifier("settings")
        }
        .frame(minHeight: 56, alignment: .top)
        .padding(.top, 4)
    }

    private var stroke: some View {
        Button(action: toggle) {
            ZStack {
                if on {
                    Circle()
                        .fill(RadialGradient(colors: [Palette.onLive.opacity(0.38), Palette.onLive.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: 120))
                        .frame(width: 240, height: 240)
                        .phaseAnimator([false, true]) { halo, wide in
                            halo.scaleEffect(wide ? 1.08 : 0.78).opacity(wide ? 1 : 0.6)
                        } animation: { _ in .easeInOut(duration: 1.3) }
                        .transition(.opacity)
                }
                switch model.session {
                case .listening where on:
                    StrokeWave(look: .live).scaleEffect(2.4)
                case .transcribing where on:
                    StrokeWave(look: .shimmer).scaleEffect(2.4)
                default:
                    Image(decorative: "MaiEk")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 160)
                        .opacity(on ? 1 : 0.24)
                        .rotationEffect(.degrees(on ? -3 : 0))
                        .scaleEffect(on ? 1.04 : 1)
                }
            }
            .frame(width: 220, height: 220)
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable(scale: 0.94))
        .disabled(blocker != nil || model.isLoading)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(on ? "ปิดเซสชัน" : "เปิดเซสชัน")
        .accessibilityIdentifier("session-toggle")
        .overlay(alignment: .trailing) {
            if blocker == nil, !model.session.isBusy {
                HandNote(pointing: .left) { Text(on ? "แตะเพื่อหยุด" : "แตะเพื่อเปิด") }
                    .fixedSize()
                    .opacity(0.75)
                    .offset(x: 70, y: -20)
                    .accessibilityHidden(true)
            }
        }
    }

    private var words: some View {
        let (title, note) = self.words(blocker)
        return VStack(spacing: 4) {
            Text(title)
                .font(.ink(28, .semibold))
            Text(note)
                .font(.hand(22))
                .opacity(0.7)
                .multilineTextAlignment(.center)
        }
        .contentTransition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("session-status")
    }

    private func words(_ blocker: Blocker?) -> (String, String) {
        switch blocker {
        case .model:
            switch model.model {
            case .downloading(let progress): return ("กำลังโหลดโมเดล", progress.megabytes)
            case .paused(let progress): return ("หยุดโหลดไว้", progress.megabytes)
            case .failed(let reason, _): return ("ยังเว่าไม่ได้", reason)
            case .missing, .ready: return ("ยังเว่าไม่ได้", "ขาดโมเดลถอดเสียง")
            }
        case .mic:
            return ("ยังเว่าไม่ได้", model.micPermission == .denied ? "ไมค์ถูกปิดไว้ในการตั้งค่า" : "ยังไม่ได้อนุญาตไมค์")
        case nil:
            if !on { return ("ยังไม่พร้อมฟัง", model.isLoading ? "กำลังเตรียมไมค์…" : "อย่าเพิ่งเว่า") }
            switch model.session {
            case .listening: return ("กำลังฟัง", "เว่ามาเลย")
            case .transcribing: return ("กำลังถอดเสียง", "แป๊บนึง")
            default: return ("พร้อมฟัง", "เว่าเลย!")
            }
        }
    }

    @ViewBuilder private var action: some View {
        switch blocker {
        case .model:
            VStack(spacing: 14) {
                switch model.model {
                case .downloading(let progress), .paused(let progress):
                    StrokeProgress(value: progress.fraction).frame(width: 240)
                case .failed(_, let progress) where progress.received > 0:
                    StrokeProgress(value: progress.fraction).frame(width: 240)
                default:
                    EmptyView()
                }
                switch model.model {
                case .missing: PillButton(title: "โหลดโมเดล \(model.speechModel.size)", prominent: true, action: { model.download() })
                case .downloading: PillButton(title: "หยุด", action: { model.pauseDownload() })
                case .paused: PillButton(title: "โหลดต่อ", prominent: true, action: { model.download() })
                case .failed: PillButton(title: "ลองอีกครั้ง", prominent: true, action: { model.download() })
                case .ready: EmptyView()
                }
            }
        case .mic:
            if model.micPermission == .denied {
                PillButton(title: "เปิดการตั้งค่า", prominent: true, action: openSettings)
            } else {
                PillButton(title: "อนุญาตไมค์", prominent: true) { Task { await model.requestMicrophone() } }
            }
        case nil:
            EmptyView()
        }
    }

    private var length: some View {
        HStack(spacing: 8) {
            Text("เว่า").font(.ink(19))
            Menu {
                Picker("ปิดเองเมื่อไม่ได้ใช้", selection: $model.sessionLength) {
                    ForEach(SessionLength.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.sessionLength.short).font(.hand(24))
                    Image(systemName: "chevron.down").font(.ink(12, .semibold)).opacity(0.6)
                }
                .overlay(alignment: .bottom) {
                    Capsule().frame(height: 2).offset(y: 3)
                }
                .foregroundStyle(ink)
            }
            .accessibilityLabel("ปิดเองเมื่อไม่ได้ใช้: \(model.sessionLength.label)")
            .accessibilityIdentifier("session-length")
        }
        .opacity(blocker == nil ? 1 : 0.4)
    }

    /// After an utterance the state holds its result for the keyboard and no deadline, so the line waits for the
    /// session to go back to idle.
    private func remaining(at now: Date) -> String {
        guard on, case .idle(let expiresAt) = model.session else { return "" }
        if expiresAt == .distantFuture { return "เปิดค้างไว้จนกว่าจะแตะหยุด" }
        let seconds = max(0, Int(expiresAt.timeIntervalSince(now).rounded(.up)))
        return "ปิดเองถ้าไม่ได้ใช้ใน \(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    @ViewBuilder private var keyboardHint: some View {
        if !keyboardReady, blocker == nil {
            NavigationLink(value: SettingsRoute.setup) {
                Text("ยังไม่ได้เพิ่มคีย์บอร์ดเว่า · วิธีเพิ่ม")
                    .font(.ink(13))
                    .underline()
                    .opacity(0.7)
            }
            .buttonStyle(.plain)
        }
    }

    private func toggle() {
        model.arrivedFromKeyboard = false
        Task { on ? await model.endSession() : await model.beginSession() }
    }

    private func refreshKeyboard() {
        keyboardReady = KeyboardConnection.hasConnected
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

/// Points at the "◀ app" link iOS puts in the status bar after the keyboard opened this app.
private struct BackHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(decorative: "InkArrow")
                .resizable()
                .scaledToFit()
                .frame(width: 40)
                .rotationEffect(.degrees(-100))
                .frame(width: 40, height: 40)
            Text("แตะเพื่อกลับไปเว่าต่อ")
                .font(.hand(18))
        }
        .opacity(0.85)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("back-hint")
    }
}

private extension SessionLength {
    var label: String {
        switch self {
        case .fiveMinutes: "ปิดเองหลังไม่ได้ใช้ 5 นาที"
        case .quarterHour: "ปิดเองหลังไม่ได้ใช้ 15 นาที"
        case .hour: "ปิดเองหลังไม่ได้ใช้ 1 ชั่วโมง"
        case .never: "เปิดค้างไว้จนกว่าจะหยุดเอง"
        }
    }

    var short: String {
        switch self {
        case .fiveMinutes: "5 นาที"
        case .quarterHour: "15 นาที"
        case .hour: "1 ชั่วโมง"
        case .never: "จนกว่าจะหยุด"
        }
    }
}

extension SessionState {
    var isBusy: Bool {
        switch self {
        case .listening, .transcribing: true
        default: false
        }
    }
}

