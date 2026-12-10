import Foundation

/// Who made a speech model, under what licence, and exactly which files the app downloads. The credits screen, the
/// main screen's footer and the model card all show this, so a new model is credited by filling in one of these.
public struct ModelCredit: Sendable {
    /// A repository the manifest downloads from, pinned so a relicence upstream cannot change what users get.
    public struct Source: Sendable, Hashable {
        public let repository: String
        public let revision: String
    }

    public struct Link: Sendable, Hashable {
        public let title: String
        public let url: URL

        init(_ title: String, _ address: String) {
            self.title = title
            self.url = URL(string: address)!
        }
    }

    public let title: String
    /// Short, for the footer and the model card.
    public let maker: String
    /// The SPDX identifier, or the licence's own short name.
    public let licence: String
    public let licenceURL: URL
    /// The credits screen's lead line when this model is in use.
    public let thanks: String
    /// One paragraph for the list of models.
    public let summary: String
    /// Label and value pairs for the credits screen's card about the model in use.
    public let facts: [(String, String)]
    public let links: [Link]
    public let sources: [Source]
    /// The notice of origin and licence the app shows in full. It names every source's revision.
    public let notice: Notice

    public var byline: String { "\(maker) · \(licence)" }
}

extension SpeechModel {
    public var credit: ModelCredit {
        switch self {
        case .typhoonEdge:
            ModelCredit(
                title: "Typhoon ASR Edge",
                maker: "Typhoon (typhoon-ai)",
                licence: "CC-BY-SA-4.0",
                licenceURL: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!,
                thanks: "ขอบคุณ Typhoon (typhoon-ai) ที่เปิดโมเดลถอดเสียงภาษาไทยขนาดเล็กให้ใช้ฟรี",
                summary: "โมเดลถอดเสียงเริ่มต้น ดาวน์โหลดจาก typhoon-ai โดยตรงตอนตั้งค่า ไม่ได้รวมไว้ในแอป แอปจัดเรียงไฟล์ใหม่บนเครื่องให้ตัวถอดเสียงอ่านได้ โดยไม่แก้ค่าในโมเดล ค่าตั้ง ตัวตัดคำ และตัวตรวจคำจากคลังคำศัพท์ ดัดแปลงจากโมเดลนี้โดย pongib (typhoon-asr-inference) ใช้สัญญาอนุญาตเดียวกัน",
                facts: [
                    ("ผู้พัฒนา", "Typhoon (typhoon-ai)"),
                    ("ดัดแปลง", "pongib (typhoon-asr-inference): ค่าตั้ง ตัวตัดคำ และตัวตรวจคำจากคลังคำศัพท์"),
                    ("ไฟล์ที่ใช้", "typhoon-ai/typhoon-asr-edge ดาวน์โหลดตอนตั้งค่า ไม่ได้รวมไว้ในแอป"),
                ],
                links: [
                    .init("Hugging Face · typhoon-asr-edge", "https://huggingface.co/typhoon-ai/typhoon-asr-edge"),
                    .init("GitHub · typhoon-asr-inference", "https://github.com/pongib/typhoon-asr-inference/tree/b22488108e9bd7123aa94327f377cf78fa41d2dc/models/typhoon-asr-edge"),
                    .init("CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"),
                ],
                sources: [
                    .init(repository: "typhoon-ai/typhoon-asr-edge", revision: "da33d5b3ddb219e9151baf2b4429dfe50cfdc0f8"),
                    .init(repository: "pongib/typhoon-asr-inference", revision: "b22488108e9bd7123aa94327f377cf78fa41d2dc"),
                ],
                notice: .typhoonASR)
        case .poopey:
            ModelCredit(
                title: "Paxa PoopeyASR-50M",
                maker: "Paxa Labs",
                licence: "CC-BY-SA-4.0",
                licenceURL: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!,
                thanks: "ขอบคุณ Paxa Labs ที่เปิดโมเดลถอดเสียงภาษาไทยและอังกฤษให้ใช้ฟรี",
                summary: "โมเดลถอดเสียงภาษาไทยและภาษาไทยปนอังกฤษ ขนาด 50 ล้านพารามิเตอร์ อ่านเสียงทีละพยางค์ ดาวน์โหลดไฟล์ int8 จาก Paxa Labs โดยตรงเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป และไม่ได้แก้ไขไฟล์ แอปมีแค่โครงข่ายที่ตัว export ของ Paxa เขียนออกมา ซึ่งอ่านค่าจากไฟล์ที่ดาวน์โหลดโดยตรง",
                facts: [
                    ("ผู้พัฒนา", "Paxa Labs"),
                    ("เครดิต", "Paxa PoopeyASR by Paxa Labs"),
                    ("ไฟล์ที่ใช้", "model.int8.safetensors จาก weights.paxalabs.com ดาวน์โหลดเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป"),
                ],
                links: [
                    .init("Hugging Face · paxa-poopeyasr-50m", "https://huggingface.co/paxalabs/paxa-poopeyasr-50m"),
                    .init("GitHub · paxa-poopeyasr", "https://github.com/paxalabs/paxa-poopeyasr"),
                    .init("CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"),
                ],
                sources: [
                    .init(repository: "paxalabs/paxa-poopeyasr-50m", revision: "8663a4bceb31ca0c7993a786dd1ea7fbb418c220"),
                    .init(repository: "paxalabs/paxa-poopeyasr", revision: "26d86bd5278c104311cfb3eba140cbf1915dd7aa"),
                ],
                notice: .poopey)
        case .openThaiEdge:
            ModelCredit(
                title: "OpenThai2.1 ASR Edge",
                maker: "iApp Technology",
                licence: "OpenThai Community License 1.0",
                licenceURL: URL(string: "https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205/blob/783ff111a86527de0997a4ab9293a4b5fec84096/LICENSE")!,
                thanks: "ขอบคุณ iApp Technology ที่เปิดโมเดลถอดเสียงภาษาไทยขนาดเล็กให้ใช้ฟรี",
                summary: "โมเดลถอดเสียงภาษาไทยขนาดเล็ก เทรนใหม่ทั้งหมดจากเสียงไทยราว 4,500 ชั่วโมง ดาวน์โหลดจาก iApp โดยตรงเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป แอปจัดเรียงไฟล์ใหม่บนเครื่องให้ตัวถอดเสียงอ่านได้ โดยไม่แก้ค่าในโมเดล",
                facts: [
                    ("ผู้พัฒนา", "iApp Technology (iApp)"),
                    ("โครงการ", "OpenThai (เดิมคือ OpenThaiGPT)"),
                    ("ไฟล์ที่ใช้", "iapp/OpenThai2.1-ASR-Edge-20261205 ดาวน์โหลดเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป"),
                ],
                links: [
                    .init("Hugging Face · OpenThai2.1-ASR-Edge", "https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205"),
                    .init("OpenThai Community License 1.0", "https://huggingface.co/iapp/OpenThai2.1-ASR-Edge-20261205/blob/783ff111a86527de0997a4ab9293a4b5fec84096/LICENSE"),
                ],
                sources: [
                    .init(repository: "iapp/OpenThai2.1-ASR-Edge-20261205", revision: "783ff111a86527de0997a4ab9293a4b5fec84096"),
                ],
                notice: .openThaiEdge)
        case .openThai:
            ModelCredit(
                title: "OpenThai2.0-ASR-Streaming",
                maker: "iApp Technology",
                licence: "OpenMDW-1.1",
                licenceURL: URL(string: "https://openmdw.ai/license/1-1/")!,
                thanks: "ขอบคุณ iApp Technology และ AIEAT ที่เปิดโมเดลถอดเสียงภาษาไทยให้ใช้ฟรี",
                summary: "โมเดลถอดเสียงภาษาไทยปนอังกฤษ รุ่น 2.0 ดาวน์โหลดไฟล์ ONNX (int8) ของ iApp โดยตรงเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป และไม่ได้แก้ไขไฟล์",
                facts: [
                    ("ผู้พัฒนา", "iApp Technology (iApp) เปิดตัวร่วมกับ AIEAT"),
                    ("โครงการ", "OpenThai (เดิมคือ OpenThaiGPT)"),
                    ("พื้นฐาน", "Nemotron ASR streaming ของ NVIDIA"),
                    ("ไฟล์ที่ใช้", "iapp/OpenThai2.0-ASR-Streaming-ONNX (int8) รุ่น 2.0 ดาวน์โหลดเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป"),
                ],
                links: [
                    .init("Hugging Face · ONNX", "https://huggingface.co/iapp/OpenThai2.0-ASR-Streaming-ONNX/tree/9f142a43e4d35a422c1c7dac40772ef707387ebc"),
                    .init("Hugging Face · NeMo (รุ่น 2.0)", "https://huggingface.co/iapp/OpenThai2.1-ASR-Streaming-20261202/tree/v2.0"),
                    .init("OpenMDW-1.1 · openmdw.ai", "https://openmdw.ai/license/1-1/"),
                ],
                sources: [
                    .init(repository: "iapp/OpenThai2.0-ASR-Streaming-ONNX", revision: "9f142a43e4d35a422c1c7dac40772ef707387ebc"),
                ],
                notice: .openThaiASR)
        case .lomasubOpen:
            ModelCredit(
                title: "Lomasub-open",
                maker: "lomasub",
                licence: "Apache-2.0",
                licenceURL: URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!,
                thanks: "ขอบคุณ lomasub และ Innovative Extremist ที่เปิดโมเดลถอดเสียงภาษาไทยให้ใช้ฟรี",
                summary: "โมเดลถอดเสียงภาษาไทย ปรับจาก Whisper small ของ OpenAI ดาวน์โหลดไฟล์ whisper.cpp ของ lomasub โดยตรงเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป และไม่ได้แก้ไขไฟล์",
                facts: [
                    ("ผู้พัฒนา", "Nawawit Kessaraphong (lomasub) ร่วมกับ Innovative Extremist Co., Ltd."),
                    ("พื้นฐาน", "Whisper small ของ OpenAI (Apache-2.0)"),
                    ("ไฟล์ที่ใช้", "lomasub/lomasub-open ไฟล์ 4 บิตสำหรับ whisper.cpp ดาวน์โหลดเมื่อเลือกใช้ ไม่ได้รวมไว้ในแอป"),
                ],
                links: [
                    .init("Hugging Face · lomasub-open", "https://huggingface.co/lomasub/lomasub-open"),
                    .init("Apache-2.0", "https://www.apache.org/licenses/LICENSE-2.0"),
                ],
                sources: [
                    .init(repository: "lomasub/lomasub-open", revision: "59c72dbddac3e4cb800b4503a88fc126d60b5a1a"),
                ],
                notice: .lomasubOpen)
        }
    }
}
