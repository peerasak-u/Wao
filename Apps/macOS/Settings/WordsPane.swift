import SwiftUI
import UniformTypeIdentifiers
import WaoCore
import WaoInference

/// The user's own words, in groups that can be switched off without losing them.
struct WordsPane: View {
    @Environment(Vocabulary.self) private var vocabulary
    @Environment(ModelLibrary.self) private var library
    @State private var naming = false
    @State private var newGroup = ""
    @State private var importing = false

    var body: some View {
        @Bindable var vocabulary = vocabulary
        VStack(alignment: .leading, spacing: 0) {
            InkSection {
                InkRow(title: "\(vocabulary.book.effectiveWords.count) คำ · เปิด \(enabledGroups) จาก \(vocabulary.book.groups.count) กลุ่ม") {
                    HStack(spacing: 8) {
                        PillButton(title: "นำเข้า…") { importing = true }
                            .disabled(vocabulary.book.groups.isEmpty)
                            .opacity(vocabulary.book.groups.isEmpty ? 0.35 : 1)
                        PillButton(title: "กลุ่มใหม่…") { naming = true }
                    }
                }
                InkNote(note)
                if let error = vocabulary.error {
                    InkNote(error, warning: true)
                }
            }
            ForEach($vocabulary.book.groups) { $group in
                GroupSection(group: $group) {
                    vocabulary.book.importWords($0, into: group.id)
                } delete: {
                    vocabulary.book.groups.removeAll { $0.id == group.id }
                }
            }
        }
        .alert("กลุ่มใหม่", isPresented: $naming) {
            TextField("ชื่อกลุ่ม", text: $newGroup)
            Button("เพิ่ม") {
                let name = newGroup.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { vocabulary.book.groups.insert(VocabularyGroup(name: name), at: 0) }
                newGroup = ""
            }
            Button("ยกเลิก", role: .cancel) { newGroup = "" }
        }
        .sheet(isPresented: $importing) {
            ImportSheet(book: $vocabulary.book)
        }
    }

    private var enabledGroups: Int { vocabulary.book.groups.filter(\.isEnabled).count }

    private var note: String {
        let model = library.chosen
        if model.supportsVocabulary {
            return "\(model.title) ฟังหาคำเหล่านี้ และเขียนลงในข้อความตามที่สะกดไว้ เหมาะกับชื่อคน ชื่อสินค้า และศัพท์เฉพาะทาง"
        }
        return "\(model.title) ใช้คำเหล่านี้แค่สะกดให้ตรง ถ้าอยากให้ฟังหาคำเหล่านี้ด้วย ให้เลือก \(SpeechModel.typhoonEdge.title) ในโมเดล"
    }
}

private struct GroupSection: View {
    @Binding var group: VocabularyGroup
    let add: (String) -> Void
    let delete: () -> Void
    @State private var draft = ""

    var body: some View {
        InkSection {
            HStack(spacing: 10) {
                Text(group.name).font(.ink(15, .semibold))
                Spacer()
                Text("\(group.words.count) คำ")
                    .font(.ink(13))
                    .foregroundStyle(Palette.tertiary)
                Toggle(group.name, isOn: $group.isEnabled)
                    .toggleStyle(InkSwitch())
                    .labelsHidden()
                Menu {
                    Button("ลบกลุ่ม", role: .destructive, action: delete)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.bottom, 6)
            InkRowBox {
                VStack(alignment: .leading, spacing: 10) {
                    if !group.words.isEmpty {
                        Flow(spacing: 6) {
                            ForEach(group.words, id: \.self) { word in
                                Chip(word: word) { group.words.removeAll { $0 == word } }
                            }
                        }
                        .opacity(group.isEnabled ? 1 : 0.5)
                    }
                    TextField("เพิ่มคำ", text: $draft, prompt: Text("เพิ่มคำ คั่นหลายคำด้วยจุลภาค"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            add(draft)
                            draft = ""
                        }
                }
            }
        }
    }
}

private struct Chip: View {
    let word: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(word).font(.ink(14))
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Palette.tertiary)
            .accessibilityLabel("ลบ \(word)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
        .background(Palette.canvas, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.tertiary, lineWidth: 1))
    }
}

/// Words pasted or read from a text file, previewed before they join a group.
private struct ImportSheet: View {
    @Binding var book: VocabularyBook
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var target: VocabularyGroup.ID?
    @State private var choosingFile = false

    var body: some View {
        let preview = book.previewImport(text)
        VStack(alignment: .leading, spacing: 12) {
            Text("นำเข้าคำ").font(.ink(20, .semibold))
            Text("วางคำทีละบรรทัด หรือคั่นด้วยจุลภาค บรรทัดที่ขึ้นต้นด้วย # จะถูกข้าม")
                .font(.ink(13))
                .foregroundStyle(Palette.tertiary)
            TextEditor(text: $text)
                .font(.ink(14))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 180)
                .card()
            Picker("เพิ่มลงในกลุ่ม", selection: $target) {
                ForEach(book.groups) { Text($0.name).tag(Optional($0.id)) }
            }
            HStack {
                Button("เลือกไฟล์…") { choosingFile = true }
                Text("เพิ่ม \(preview.added.count) คำ · ซ้ำ \(preview.duplicates.count) คำ")
                    .font(.ink(13).monospacedDigit())
                    .foregroundStyle(Palette.tertiary)
                Spacer()
                Button("ยกเลิก", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("นำเข้า") {
                    if let target { book.importWords(text, into: target) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(preview.added.isEmpty || target == nil)
            }
        }
        .padding(20)
        .frame(width: 460)
        .font(.ink(14))
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .background(Palette.canvas)
        .onAppear { target = book.groups.first?.id }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.plainText]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let read = try? String(contentsOf: url, encoding: .utf8) { text = read }
        }
    }
}

/// Lays its children out in rows, wrapping at the width it is offered.
private struct Flow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
