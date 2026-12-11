import SwiftUI
import WaoInference

struct AboutPane: View {
    @State private var reading: Notice?

    /// The emoji and CLDR data ship only with the iPhone keyboard.
    private let notices = Notice.allCases.filter { $0 != .unicode }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("เว่า").font(.title2.weight(.semibold))
                    Text("ถอดเสียงพูดภาษาไทยเป็นข้อความบนเครื่องนี้ ไม่ส่งเสียงและข้อความออกนอกเครื่อง")
                        .foregroundStyle(.secondary)
                    Text("เวอร์ชัน \(version)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.vertical, 4)
                Link("เว็บไซต์ wao.peerasak.com", destination: URL(string: "https://wao.peerasak.com")!)
                Link("แจ้งปัญหาหรือเสนอไอเดียบน GitHub", destination: URL(string: "https://github.com/peerasak-u/Wao/issues")!)
            }

            Section("โมเดลถอดเสียง") {
                ForEach(SpeechModel.allCases, id: \.self) { model in
                    let credit = model.credit
                    VStack(alignment: .leading, spacing: 4) {
                        Text(credit.title).font(.headline)
                        Text(credit.byline).font(.callout).foregroundStyle(.secondary)
                        Text(credit.thanks).font(.callout)
                        HStack(spacing: 12) {
                            ForEach(credit.links, id: \.self) { link in
                                Link(link.title, destination: link.url).font(.callout)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("สัญญาอนุญาต") {
                ForEach(notices, id: \.self) { notice in
                    LabeledContent(notice.title) {
                        Button("อ่าน") { reading = notice }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $reading) { notice in
            NoticeSheet(notice: notice)
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

extension Notice: @retroactive Identifiable {
    public var id: Self { self }
}

private struct NoticeSheet: View {
    let notice: Notice
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(notice.title).font(.title3.weight(.semibold))
            ScrollView {
                Text(notice.text())
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 320)
            HStack {
                Spacer()
                Button("เสร็จ") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600, height: 480)
    }
}
