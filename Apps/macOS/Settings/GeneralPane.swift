import AVFoundation
import Combine
import ServiceManagement
import SwiftUI
import WaoCore

struct GeneralPane: View {
    @Environment(Dictation.self) private var dictation
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var accessibility = Paster.isTrusted
    @State private var microphone = Recorder.permission
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        @Bindable var dictation = dictation
        VStack(alignment: .leading, spacing: 0) {
            InkSection(note: "ระหว่างฟัง กด esc เพื่อยกเลิก") {
                TalkKeyRow()
                InkRow(title: "วิธีกด", detail: dictation.activation.detail) {
                    Picker("วิธีกด", selection: $dictation.activation) {
                        ForEach(TalkActivation.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                InkRow(title: "ภาษาที่พูด") {
                    Picker("ภาษาที่พูด", selection: $dictation.language) {
                        ForEach(Language.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            InkSection {
                InkRow(title: "เปิดเว่าเมื่อเข้าสู่ระบบ") {
                    Toggle("เปิดเว่าเมื่อเข้าสู่ระบบ", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                        .toggleStyle(InkSwitch())
                        .labelsHidden()
                }
                if let loginError { InkNote(loginError, warning: true) }
            }

            InkSection(title: "สิทธิ์") {
                MicrophonePermission(status: $microphone)
                Permission(title: "การช่วยเหลือการเข้าถึง", detail: accessibilityDetail, granted: accessibility) {
                    Paster.askForAccessibility()
                    openPrivacy("Privacy_Accessibility")
                }
            }
        }
        .onReceive(poll) { _ in
            accessibility = Paster.isTrusted
            microphone = Recorder.permission
        }
    }

    private var accessibilityDetail: String {
        guard case .modifiers = dictation.binding else {
            return "ใช้วางข้อความลงในแอปที่ใช้อยู่ ถ้าไม่อนุญาต เว่าจะคัดลอกไว้ให้กด ⌘V เอง"
        }
        return "ใช้ฟังปุ่ม \(dictation.talkKeyTitle) และวางข้อความลงในแอปที่ใช้อยู่ ถ้าไม่อนุญาต ปุ่มนี้จะใช้ไม่ได้"
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private func openPrivacy(_ anchor: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
}

/// The microphone's permission row, in ทั่วไป and again in ไมโครโฟน until it is granted.
struct MicrophonePermission: View {
    @Binding var status: AVAuthorizationStatus

    var body: some View {
        Permission(title: "ไมโครโฟน", detail: "ใช้ฟังเสียงพูดบนเครื่องนี้เท่านั้น", granted: status == .authorized) {
            if status == .notDetermined {
                Task {
                    _ = await Recorder.requestPermission()
                    status = Recorder.permission
                }
            } else {
                openPrivacy("Privacy_Microphone")
            }
        }
    }
}

private struct Permission: View {
    let title: String
    let detail: String
    let granted: Bool
    let ask: () -> Void

    var body: some View {
        InkRow(title: title, detail: detail) {
            if granted {
                GrantedMark()
            } else {
                PillButton(title: "อนุญาต…", action: ask)
            }
        }
    }
}
