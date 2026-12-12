import SwiftUI
import WaoCore

/// ปุ่มลัด: the two kinds of press, one that pastes what was heard and one that polishes it first.
struct KeysPane: View {
    @Environment(Dictation.self) private var dictation
    @Environment(Polisher.self) private var polisher

    var body: some View {
        @Bindable var dictation = dictation
        @Bindable var polisher = polisher
        VStack(alignment: .leading, spacing: 0) {
            InkSection(title: "พูด", note: "ระหว่างฟัง กด esc เพื่อยกเลิก") {
                TalkKeyRow(key: .main)
                InkRow(title: "วิธีกด", detail: dictation.activation.detail) {
                    Picker("วิธีกด", selection: $dictation.activation) {
                        ForEach(TalkActivation.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if usesFn {
                    InkNote("ถ้ากด 🌐 แล้วเปลี่ยนภาษา ให้ตั้ง “กดปุ่ม 🌐 เพื่อ” เป็น “ไม่ต้องทำอะไร” ในการตั้งค่าระบบ › แป้นพิมพ์ แล้วเปลี่ยนภาษาด้วย ⌃Space")
                }
            }

            InkSection(title: "เรียบเรียง") {
                TalkKeyRow(key: .second, detail: "พูดแล้วเรียบเรียงก่อนวาง กด esc ระหว่างรอเพื่อวางข้อความเดิม")
                InkRow(title: "เรียบเรียงทุกครั้ง", detail: "ปุ่มพูดจะเรียบเรียง ส่วนปุ่มเรียบเรียงจะวางทันที") {
                    Toggle("เรียบเรียงทุกครั้ง", isOn: $polisher.settings.alwaysPolish)
                        .toggleStyle(InkSwitch())
                        .labelsHidden()
                }
            }
        }
    }

    private var usesFn: Bool {
        dictation.bindings.chords.values.contains { $0.contains(.fn) }
    }
}
