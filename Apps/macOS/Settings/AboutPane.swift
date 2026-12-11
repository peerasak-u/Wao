import SwiftUI
import WaoInference

struct AboutPane: View {
    @State private var reading: Notice?

    /// The emoji and CLDR data ship only with the iPhone keyboard.
    private let notices = Notice.allCases.filter { $0 != .unicode }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InkSection {
                VStack(alignment: .leading, spacing: 4) {
                    Text("เว่า").font(.ink(20, .semibold))
                    Text("ถอดเสียงพูดภาษาไทยเป็นข้อความบนเครื่องนี้ ไม่ส่งเสียงและข้อความออกนอกเครื่อง")
                        .font(.ink(14))
                        .foregroundStyle(Palette.secondary)
                    Text("เวอร์ชัน \(version)")
                        .font(.ink(13).monospacedDigit())
                        .foregroundStyle(Palette.tertiary)
                }
                .padding(.bottom, 8)
                LinkRow(title: "เว็บไซต์ wao.peerasak.com", url: URL(string: "https://wao.peerasak.com")!)
                LinkRow(title: "แจ้งปัญหาหรือเสนอไอเดียบน GitHub", url: URL(string: "https://github.com/peerasak-u/Wao/issues")!)
            }

            InkSection(title: "โมเดลถอดเสียง") {
                ForEach(SpeechModel.allCases, id: \.self) { model in
                    let credit = model.credit
                    InkRowBox {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(credit.title).font(.ink(15, .medium))
                            Text(credit.byline).font(.ink(13)).foregroundStyle(Palette.tertiary)
                            Text(credit.thanks).font(.ink(13)).foregroundStyle(Palette.secondary)
                            HStack(spacing: 12) {
                                ForEach(credit.links, id: \.self) { link in
                                    Link(link.title, destination: link.url)
                                        .font(.ink(13))
                                        .underline()
                                }
                            }
                        }
                    }
                }
            }

            InkSection(title: "สัญญาอนุญาต") {
                ForEach(notices, id: \.self) { notice in
                    InkRow(title: notice.title) {
                        PillButton(title: "อ่าน") { reading = notice }
                    }
                }
            }
        }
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
            Text(notice.title).font(.ink(20, .semibold))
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
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .background(Palette.canvas)
    }
}

/// A link as a row: its title, and an arrow out of the app.
private struct LinkRow: View {
    let title: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            InkRowBox {
                HStack {
                    Text(title).font(.ink(15))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.tertiary)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.ink)
    }
}
