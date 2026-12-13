import SwiftUI

enum GuideLanguage: String, CaseIterable {
    case thai, english

    static var preferred: Self {
        for identifier in Locale.preferredLanguages {
            switch Locale.Language(identifier: identifier).languageCode?.identifier {
            case "th": return .thai
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    var name: String { self == .thai ? "ไทย" : "English" }
    var settings: String { self == .thai ? "การตั้งค่า" : "Settings" }
    var keyboards: String { self == .thai ? "แป้นพิมพ์" : "Keyboards" }
    var access: String { self == .thai ? "อนุญาตการเข้าถึงแบบเต็ม" : "Allow Full Access" }
    var allow: String { self == .thai ? "อนุญาต" : "Allow" }
    var general: String {
        self == .thai ? "การตั้งค่า › ทั่วไป › แป้นพิมพ์ › แป้นพิมพ์" : "Settings › General › Keyboard › Keyboards"
    }
    var add: String { self == .thai ? "เพิ่มแป้นพิมพ์ใหม่…" : "Add New Keyboard…" }
    var rootHint: String {
        if #available(iOS 18, *) {
            return self == .thai ? "ถ้าเจอหน้าหลัก เปิด แอป › เว่า" : "ถ้าเจอหน้าหลัก เปิด Apps › เว่า"
        }
        return "ถ้าเจอหน้าหลัก เลื่อนลงแล้วแตะ เว่า"
    }
    var manualPath: String { "\(general) › \(add) › เว่า\nแตะ เว่า แล้วเปิด \(access)" }
    var edit: String { self == .thai ? "แก้ไข" : "Edit" }
    var done: String { self == .thai ? "เสร็จสิ้น" : "Done" }
}

struct KeyboardGuide: View {
    let language: GuideLanguage
    var highlight: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("\(language.settings) › เว่า", systemImage: "gearshape.fill")
                .font(.ink(19, .bold))
                .padding(.horizontal, 12)
                .frame(height: 46)
            Divider()
            row(1) {
                Text("แตะ")
                Image(systemName: "keyboard")
                Text(language.keyboards)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            row(2) { Text("เปิด เว่า"); toggle }
            row(3) { Text("เปิด \(language.access)"); toggle }
            row(4) { Text("แตะ \(language.allow) แล้วกลับเว่า") }
            Divider()
            Text(language.rootHint)
                .font(.ink(15, .medium)).padding(.horizontal, 12).frame(height: 38)
        }
        .font(.ink(16, .medium))
        .multilineTextAlignment(.leading)
        .padding(8)
    }

    private func row(_ index: Int, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 7) {
            Text("\(index)").font(.ink(17, .bold)).foregroundStyle(Palette.live).frame(width: 18)
            content()
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(highlight == index ? Palette.live.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var toggle: some View {
        Spacer(minLength: 2)
        Capsule().fill(.green).frame(width: 36, height: 22)
            .overlay(alignment: .trailing) { Circle().fill(.white).padding(2) }
            .accessibilityHidden(true)
    }
}
