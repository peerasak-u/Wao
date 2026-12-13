#!/usr/bin/env python3
"""Synthetic training text for spoken Thai lists. Standard library only, no network.

    from generate import rows
    for category, text in rows("train", seed=0): ...      # 20,000 unique rows; "dev" gives 2,000
    python3 tools/spoken_lists/generate.py                # checks every seed and prints samples

Labels sit inline. [..] wraps a spoken number marker, {..} a bullet (empty when nothing was said for it), and one |
comes before closing words that follow the last item. Text without labels is not a list.

What counts as a list, so that the same words never get two answers:
- numbered: a run that opens with an explicit first marker ("ข้อแรก", "หนึ่ง", "1") and gives each marker its own item.
  Later markers may drop the noun or change number style ("ข้อแรก ... สอง ... ข้อสุดท้าย", "ข้อหนึ่ง ... 2 ... ข้อสาม").
- bullet: a spoken dash or bullet, or items after an announcement ("มีดังนี้"). Items merely strung together are prose.
- words that only join a marker to its item ("ข้อแรกคือ", "แล้วก็ข้อสอง") belong to the marker, because leaving them
  would print "1. คือซื้อไข่".
- "ก่อนอื่น ... จากนั้น ...", and ordinals whose noun carries meaning ("วันแรก", "ห้อง 2"), are prose.
- numbers that share one predicate ("ข้อแรก สอง สาม ทำเสร็จแล้ว") or count something ("1 ชิ้น 20 บาท 2 ชิ้น ...") are prose.
- "ข้อแรกตอบ ก ข้อสองตอบ ข" could be either, so neither split contains it.

Train and dev share this grammar and the closed class of number words. Everything else (items, headings, frames,
closings, names, fillers, negative sentences) comes from BANKS[split], and check() fails if the two banks share an entry.
"""
import collections
import random
import re

COUNTS = {
    "train": {"numbered": 5000, "bullet": 3000, "hard": 5000, "plain": 5000, "disfluent": 2000},
    "dev": {"numbered": 500, "bullet": 300, "hard": 500, "plain": 500, "disfluent": 200},
}

# "/" separates alternatives. <slot> is filled by Speaker.slot. "_" is a pause that ASR may or may not print as a space.
# ACTS, CLAIMS and THINGS map a domain to (headings, items). ACTS are imperatives, so they also fit after "ให้".
TRAIN_ACTS = {
    "errand": ("ธุระวันนี้/เรื่องที่ต้องจัดการ/สิ่งที่ต้องทำ<day>",
               "ซื้อไข่<n>แผง/ซื้อนม/ไปรับพัสดุที่ป้อม/จ่ายค่าไฟ/จ่ายค่าน้ำก่อน<time>/เติมน้ำมันรถ/ไปถอนเงิน<n>พัน/"
               "รับเสื้อที่ร้านซักรีด/พาแมวไปหาหมอ/โอนเงินให้<who>/ซื้อข้าวให้หมา/แวะร้านขายยา/ต่อทะเบียนรถ/"
               "โทรบอกแม่ว่ากลับดึก/เอารถไปล้าง/ซื้อน้ำดื่ม<n>แพ็ค/คืนหนังสือห้องสมุด/ไปรับลูกตอน<time>"),
    "office": ("งานของทีม/งานที่ต้องเคลียร์/สิ่งที่ต้องตามต่อ/หัวข้อประชุม<day>",
               "ส่งรายงานให้<who>/นัดประชุมกับลูกค้า/เช็กงบเดือนนี้/แก้สไลด์หน้า<c1>/ตอบอีเมลซัพพลายเออร์/"
               "ตามใบเสนอราคา/อัปเดต timeline ของโปรเจกต์/จองห้องประชุมตอน<time>/สรุปยอดขายไตรมาสแรก/ขอลายเซ็น<who>/"
               "ส่งใบแจ้งหนี้รอบสอง/เตรียม presentation ให้ลูกค้า/review งานของ<who>/ส่งการ์ดขอบคุณลูกค้า/"
               "แก้สัญญาข้อ<c2>/เช็ก feedback จากลูกค้า/ทำใบเบิกค่าเดินทาง/คุยกับฝ่ายบัญชีเรื่องภาษี"),
    "cook": ("วิธีทำ/ขั้นตอนทำแกง/สูตรนี้",
             "ล้างผักให้สะอาด/หั่นหมูเป็นชิ้นเล็ก/ตั้งกระทะให้ร้อน/ใส่กระเทียมลงไปเจียว/ใส่น้ำปลา<n>ช้อน/"
             "ตอกไข่<n>ฟอง/ต้มน้ำให้เดือด/ปิดไฟแล้วพักไว้/โรยต้นหอม/ชิมรสก่อนตักเสิร์ฟ/เคี่ยวไฟอ่อน<n>นาที/"
             "หมักไก่ไว้<n>ชั่วโมง/ใส่กะทิทีละน้อย/คนไปเรื่อยๆ อย่าให้ไหม้/บีบมะนาวลงไป"),
    "dev": ("งาน sprint นี้/สิ่งที่ต้องแก้ก่อน release/ticket ที่เหลือ",
            "แก้ bug หน้า login/เขียน unit test เพิ่ม/merge branch ของ<who>/deploy ขึ้น staging/อัปเดต dependency/"
            "เพิ่มปุ่ม logout/ย้าย database ไปเครื่องใหม่/เช็ก error log เมื่อคืน/ลบ code เก่าออก/ทำ dark mode/"
            "เพิ่ม cache ให้ API/เขียน README ใหม่/ส่ง build ให้ QA ตอน<time>/เปลี่ยน API key/ทดสอบบน iPhone 16/"
            "refactor หน้า setting/ปรับ query ให้เร็วขึ้น"),
    "home": ("งานบ้าน/สิ่งที่ฝากแม่บ้านทำ/งานบ้าน<day>",
             "กวาดบ้าน/ถูพื้นชั้นสอง/ล้างจาน/รดน้ำต้นไม้/เปลี่ยนผ้าปูที่นอน/ซักผ้า<n>รอบ/เอาขยะไปทิ้ง/ล้างห้องน้ำ/"
             "เช็ดกระจก/จัดตู้เย็น/เปลี่ยนหลอดไฟห้องครัว/ให้อาหารปลา/ดูดฝุ่นใต้เตียง/พับผ้าที่ตากไว้"),
    "trip": ("แผนเที่ยว/สิ่งที่ต้องทำก่อนเดินทาง/เรื่องทริปญี่ปุ่น",
             "จองตั๋วเครื่องบิน/จองโรงแรม<n>คืน/แลกเงินเยน/ทำประกันการเดินทาง/ซื้อ sim ต่างประเทศ/เช็กอายุ passport/"
             "จัดกระเป๋าใบเล็ก/โหลดแผนที่ไว้/ฝากหมาไว้กับ<who>/เช็กพยากรณ์อากาศ/ถ่ายสำเนา passport/"
             "ชาร์จแบตสำรองให้เต็ม/จองรถไปสนามบินตอน<time>"),
    "study": ("การบ้าน/สิ่งที่ต้องอ่านก่อนสอบ/งานที่ครูสั่ง",
              "อ่านบทที่<c1>/ทำแบบฝึกหัดหน้า<c2>/ทบทวนข้อสอบข้อ<c1>/ส่งรายงานกลุ่ม/ท่องศัพท์<c1>คำ/"
              "ทำสไลด์วิชาสังคม/จดสรุปคาบเช้า/ถามครูเรื่องคะแนนเก็บ/ยืมสมุดของ<who>/ติวเลขกับเพื่อน/ดูคลิปย้อนหลัง/"
              "ปรินต์ชีตก่อน<time>/ทำแล็บเคมีให้เสร็จ"),
    "health": ("คำแนะนำจากหมอ/วิธีดูแลตัวเอง/สิ่งที่หมอสั่ง",
               "กินยาหลังอาหาร/นอนให้พอ/พกน้ำไปด้วย/ออกกำลังกายครึ่งชั่วโมง/ลดของหวาน/งดกาแฟช่วงเย็น/"
               "วัดความดันทุกเช้า/มาตรวจอีกที<day>/พักสายตาบ่อยๆ/ประคบเย็น<n>รอบ/เลี่ยงของทอด/ยืดหลังก่อนนอน"),
    "event": ("งานที่ต้องเตรียม/เรื่องงานแต่ง/เช็กลิสต์งานเลี้ยง",
              "จองสถานที่/ส่งการ์ดเชิญ/คอนเฟิร์มจำนวนแขก/เลือกเมนูอาหาร/เช่าเครื่องเสียง/ติดต่อช่างภาพ/จัดโต๊ะ<n>ตัว/"
              "ทำป้ายชื่อ/ซ้อมคิวกับพิธีกร/เตรียมของชำร่วย/เช็กไฟบนเวที/สั่งเค้ก<n>ปอนด์/จ่ายมัดจำก่อน<time>"),
}
TRAIN_CLAIMS = {
    "problem": ("ปัญหาที่เจอ/เรื่องที่อยากแจ้ง/feedback จากลูกค้า",
                "แอร์ไม่เย็น/น้ำรั่วตรงอ่างล้างหน้า/เน็ตหลุดบ่อยมาก/แอปเปิดช้า/ส่งของช้ากว่ากำหนด<n>วัน/ราคาไม่ตรงกับหน้าเว็บ/"
                "พนักงานไม่รับสาย/ปุ่มกดไม่ติด/เสียงดังตอนกลางคืน/ที่จอดรถไม่พอ/หน้าจอค้างตอนจ่ายเงิน/ของที่ได้ไม่ครบ/"
                "login แล้วเด้งออก"),
    "reason": ("เหตุผลที่เลือกที่นี่/สิ่งที่ผมคิด/ข้อดีของแบบนี้/เหตุผลที่ไม่ซื้อ",
               "ราคาไม่แพง/เดินทางสะดวก/ประหยัดเวลาไปได้เยอะ/ทีมงานคุยง่าย/ใช้งานไม่ซับซ้อน/เรายังไม่มีคนพอ/"
               "งบปีนี้จำกัดมาก/ลูกค้าคุ้นกับแบบเดิม/ดูแลง่ายกว่าเดิม/ความเสี่ยงมันต่ำ/ตลาดกำลังโต/คู่แข่งยังไม่มีใครทำ/"
               "มันปลอดภัยกับข้อมูลลูกค้า/สามารถผ่อนได้<n>เดือน/สามารถยกเลิกได้ทุกเมื่อ/สองสาขานี้อยู่ใกล้กัน"),
    "rule": ("กติกา/ข้อตกลงของบ้าน/กฎการใช้ห้อง",
             "ห้ามส่งเสียงดังหลัง<time>/ทุกคนต้องลงชื่อก่อนเข้า/ห้ามนำอาหารเข้ามา/ใช้เสร็จแล้วปิดไฟ/มาสายเกิน<n>รอบตัดสิทธิ์/"
             "ของหายต้องแจ้งทันที/จองล่วงหน้าอย่างน้อย<n>วัน/ห้ามสูบบุหรี่/ใครทำเสียต้องซ่อมเอง/เก็บของเข้าที่ทุกครั้ง"),
}
TRAIN_THINGS = {
    "grocery": ("ของที่ต้องซื้อ/ของเข้าบ้าน/รายการซื้อของ",
                "ไข่/นม/ขนมปัง/ไข่ไก่<n>แผง/น้ำปลา/ข้าวสาร<n>ถุง/กระดาษทิชชู/ผงซักฟอก/หมูสับ/กล้วยหอม/ผักบุ้ง/ซอสมะเขือเทศ/"
                "น้ำมันพืช/ยาสระผม/ชีส/โยเกิร์ต/ปลากระป๋อง<n>กระป๋อง/มาม่า/เนยจืด"),
    "documents": ("เอกสารที่ต้องใช้/เอกสารสมัครงาน/เอกสารที่ขาด",
                  "สำเนาบัตรประชาชน/ทะเบียนบ้าน/รูปถ่าย<n>ใบ/สเตทเมนต์ย้อนหลัง<n>เดือน/ใบรับรองเงินเดือน/resume/portfolio/"
                  "ใบขับขี่/ใบรับรองแพทย์/หนังสือมอบอำนาจ/transcript/หน้าสมุดบัญชี"),
    "people": ("คนที่จะมา/รายชื่อทีม/คนที่ยังไม่จ่าย",
               "พี่หนึ่ง/น้องสอง/สมชาย/พี่แอน/คุณวิชัย/น้ำฝน/บอส/ป้าแดง/Mark/พี่ต้น/ครูอ้อย/เจน/ลุงพล"),
    "gear": ("ของที่ต้องเอาไปแคมป์/อุปกรณ์ที่ใช้/ของในกระเป๋า",
             "เต็นท์/ถุงนอน<n>ใบ/ไฟฉาย/ยากันยุง/เตาแก๊ส/เชือก/เสื้อกันฝน/powerbank/มีดพับ/เก้าอี้สนาม/ถังน้ำแข็ง/หมวก/"
             "รองเท้าแตะ/ผ้าเช็ดตัว"),
    "menu": ("อาหารที่จะสั่ง/ออเดอร์โต๊ะ<c1>/เมนูมื้อเย็น",
             "ข้าวผัดปู/ต้มยำกุ้ง/ส้มตำไทย/ไก่ย่าง<n>ตัว/ข้าวเหนียว<n>ห่อ/ลาบหมู/ผัดไทย/น้ำเปล่า<n>ขวด/กะเพราไข่ดาว/ปลาทอด/"
             "แกงเขียวหวาน/ชาเย็น/pizza <n>ถาด"),
    "feature": ("ฟีเจอร์ใหม่/สิ่งที่เพิ่มในเวอร์ชันนี้/feature ที่ลูกค้าขอ",
                "dark mode/ระบบแจ้งเตือน/export เป็น PDF/widget หน้าจอ/ค้นหาด้วยเสียง/sync กับ iPad/ล็อกด้วย Face ID/"
                "แชร์ลิงก์/ปฏิทิน/สำรองข้อมูลอัตโนมัติ/multi language/รายงานรายเดือน"),
    "budget": ("ค่าใช้จ่าย<day>/ยอดที่ต้องโอน/งบซ่อมรถ",
               "ค่าแท็กซี่<price>บาท/ค่าเน็ต<price>บาท/ค่าอะไหล่<price>บาท/ยาง<n>เส้น/ค่ากาแฟทีม<n>แก้ว/ค่าแรงช่าง<n>คน/"
               "ค่าทางด่วน<price>บาท/ค่าที่พัก<n>คืน/ค่าส่งของ<price>บาท/เงินสำรอง<n>พัน"),
}
TRAIN_WORDS = {
    "who": "พี่เอก/คุณนัท/น้องมิ้นต์/หัวหน้า/พี่จอย/คุณสมศรี/แม่/ต้อม/HR",
    "day": "วันนี้/พรุ่งนี้/เย็นนี้/วันจันทร์/วันพุธ/วันศุกร์/อาทิตย์หน้า/สิ้นเดือน",
    "time": "เที่ยง/บ่ายสอง/เก้าโมงเช้า/หกโมงเย็น/สี่ทุ่ม/10 โมง/บ่ายสาม",
    "place": "ออฟฟิศ/เซ็นทรัล/สีลม/เชียงใหม่/คอนโด/โรงพยาบาล/หน้าปากซอย/ขอนแก่น/ตลาดนัด",
    "topic": "งบการตลาด/สัญญาเช่า/โปรเจกต์ใหม่/แผนปีหน้า/ตารางกะ/app ตัวใหม่/ระบบจองคิว/ค่าส่วนกลาง",
    # Frames put a heading (<H>) into the sentence before a numbered list, or announce a bullet list.
    "frame": "<H>มี<count>ข้อ/<H>มีดังนี้/<H>/<H>มี<count>อย่าง<np>/เดี๋ยวสรุป<H>ให้<np>/ขอพูดถึง<H>หน่อย/<H>ก็จะมี/"
             "สวัสดี<p>_<H>มีดังนี้/จดให้หน่อย_<H>/<me>ขอลิสต์<H>ไว้ก่อน/วันนี้มี<count>เรื่อง/โอเค_<H>นะ/มีเรื่องฝาก<who><count>เรื่อง",
    "announce": "<H>มีดังนี้/<H>มีดังนี้<np>/<H>มีดังต่อไปนี้/<H>ตามนี้เลย/<H>มีตามนี้<np>/สรุป<H>ได้ดังนี้/ขอแจ้ง<H>ดังนี้/"
                "<who>ฝากมาบอกว่า<H>มีดังนี้",
    "close": "ฝากด้วย<np>/ขอบคุณ<p>/แค่นี้ก่อน<np>/แค่นี้แหละ/หมดแล้ว<p>/ถ้าติดอะไรทักมาได้เลย<np>/ทั้งหมดนี้ขอภายใน<day><np>/"
             "ขอบคุณมาก<p>_แล้วเจอกัน<day>/เท่านี้<p>/ใครสะดวกช่วยตอบในกลุ่มหน่อย<np>/ข้อแรกด่วนสุด<np>/รบกวนด้วย<np>/"
             "ที่เหลือเดี๋ยว<me>จัดการเอง/ไม่แน่ใจตรงไหนถาม<who>ได้เลย/โอเคไหม<kha>/ถ้าทำข้อสองไม่ทันบอก<me>ด้วย<np>",
    "tail": "ด้วย/ก่อน<time>/ให้เรียบร้อย/ภายใน<day>/ถ้าทัน/ด่วนเลย/ที่<place>/เหมือนเดิม",
    "filler": "เอ่อ/อืม/อ่า/แบบว่า/เอ้อ/คือว่า/อะไรนะ",
    "oops": "เอ้ย/เอ้ยไม่ใช่/ไม่ใช่สิ",
    "noun": "ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/อย่าง/อย่าง/อัน/เรื่อง/เรื่อง/ประเด็น/ขั้นตอน/ขั้น/ประการ/สเต็ป",
    "bulletword": "ขีด/ขีด/ขีด/บุลเล็ต/บูลเล็ต/bullet/dash/แดช/จุด/ดอกจัน",
    "plain": "<day>ประชุมกับ<who>ที่<place>นะ/<me>ถึง<place>แล้ว_รออยู่ข้างหน้า/ฝนตกหนักมาก_น่าจะถึงช้าหน่อย/"
             "เมื่อกี้<who>โทรมาถามเรื่อง<topic>/เย็นนี้กินอะไรดี/<me>ว่า<menu>ร้านนี้อร่อยกว่าที่<place>อีก/"
             "เดี๋ยว<me><act>แล้วจะรีบกลับ/<act>หรือยัง<kha>/ช่วย<act>ให้หน่อยได้ไหม<kha>/ลืม<act>อีกแล้ว/"
             "<who>บอกว่า<day>ไม่ว่าง_ขอเลื่อนไปก่อน/ส่ง file มาทาง email ได้เลย<np>/ขอโทษ<p>_เมื่อกี้ประชุมอยู่/"
             "รู้สึกว่า<topic>ยังไม่ค่อยชัดเจน/ราคา<n>ร้อยบาทรวมค่าส่งแล้ว/เจอกัน<time>ที่<place><np>/"
             "ไปกับ<who>มาเมื่อวาน_สนุกดี/อยากให้<who>ช่วยดู<topic>อีกรอบ/คิดถึงนะ_ดูแลตัวเองด้วย/รถติดมากเลยแถว<place>/"
             "ถ้า<day>ว่างก็<act>ให้ด้วย/<act>เสร็จแล้ว<np>/<me>กำลังจะ<act>พอดี/ไม่ต้อง<act>แล้วนะ_<who>ทำไปแล้ว/"
             "วันก่อนซื้อ<grocery>มาแต่หมดอายุแล้ว/ตอนนี้อยู่<place>_สัญญาณไม่ค่อยดี/<topic>ไว้คุยกัน<day>ดีกว่า/"
             "ขอเบอร์<who>หน่อย<p>/เบอร์ <phone> โทรได้ถึง<time>/<who>ฝากถามว่า<topic>ไปถึงไหนแล้ว/meeting <day>ยัง confirm อยู่ไหม/"
             "เมื่อคืนนอนน้อย_ง่วงมาก/ขอบคุณสำหรับ<topic><np>/พอ<act>เสร็จก็ออกมา<place>เลย/สั่ง<menu>ไปแล้วรอประมาณ<c1>นาที/"
             "ดูหนังเรื่องนั้นจบแล้ว_ตอนจบเศร้ามาก/ที่<place>คนเยอะมาก<day>/ทำไม<topic>ถึงยังไม่เสร็จ",
    "link": "_/_/_แล้ว_/_แต่_/_เพราะงั้น_",
    "hard": "ข้อสอบ<r1>ง่ายกว่า<r2>เยอะ/<r1>กับ<r2>ตอบเหมือนกันเลย/<r1>ทำได้แต่<r2>ทำไม่ทัน/<me>ติดอยู่<r1>_ส่วน<r2>ข้ามไปก่อน/"
            "ครูบอกว่า<r1>กับ<r2>เฉลยผิด/ใครทำ<r1>ได้บ้าง_<me>ได้แค่<r2>/<who>ถามว่า<r1>กับ<r2>ต่างกันยังไง/"
            "ตามสัญญา<r1>และ<r2>ผู้เช่าต้องจ่ายค่าซ่อมเอง/ผิดมาตรา<c1>และมาตรา<c2>ของกฎหมายแรงงาน/"
            "ขอแก้สัญญา<r1>ให้ตรงกับ<r2><np>/ระเบียบ<r1>ขัดกับ<r2>อยู่/อ้างตาม<r1>วรรคสองและ<r2>วรรคแรก/"
            "ถ้าผิด<r1>หรือ<r2>สัญญาเป็นโมฆะทันที/แบบ<o1>สวยกว่าแบบ<o2>แต่แพงกว่า/ตัวเลือก<o1>กับตัวเลือก<o2>ราคาต่างกัน<n>ร้อย/"
            "<me>ชอบอัน<o1>มากกว่าอัน<o2>/แผน<o1>ไม่ผ่านเลยใช้แผน<o2>แทน/ระหว่าง<r1>กับ<r2>เลือกอันไหนดี/"
            "ช่วยลบ<r1>แล้วย้าย<r2>ขึ้นมาแทน/สลับ<r1>กับ<r2>ให้หน่อย/<r1>ซ้ำกับ<r2>_ตัดออกได้เลย/ขอเพิ่มรูปตรง<r1>ด้วย_<r2>ไม่ต้อง/"
            "<act>ตาม<r1>แล้วค่อยดู<r2>/<r1>ที่บอกให้<act>กับ<r2>ที่บอกให้<act>ยกเลิกไปแล้ว/ถ้าเลือก<r1>ต้อง<act>แต่ถ้าเลือก<r2>ไม่ต้องทำอะไร/"
            "<r1>เรื่อง<act>เสร็จแล้ว_เหลือ<r2>อย่างเดียว/<who>ทำ<r1>อยู่_<r2>ยังไม่มีคนทำ/<r1>ถึง<r2>เป็นของ<who>/"
            "ข้อแรกที่อยากบอกคือใจเย็นๆ/อย่างแรกเลยขอโทษด้วย<np>/เรื่องแรกที่จะคุยคือ<topic>/สิ่งแรกที่ทำตอนตื่นคือ<act>/"
            "ก่อนอื่น<act>แล้วจากนั้นค่อย<act>/ตอนแรกจะ<act>แต่สุดท้ายก็ไม่ได้ทำ/ทีแรกว่าจะไป<place>_ต่อมาฝนตกเลยกลับบ้าน/"
            "วันแรกไป<place>_วันที่สองไป<place>/รอบแรกแพ้_รอบสองชนะ<n>ต่อหนึ่ง/ปีแรกขาดทุน_ปีที่สองเริ่มมีกำไร/"
            "ลูกคน<o1>อยู่<place>_คน<o2>อยู่<place>/บท<o1>สนุกแต่บท<o2>น่าเบื่อ/ห้อง<c1>ว่างแต่ห้อง<c2>มีคนจองแล้ว/"
            "นั่งรถสาย<c1>แล้วต่อสาย<c2>ไปลง<place>/ตั้งแต่วันที่<d1>ถึงวันที่<d2>ออฟฟิศปิด/ชั้นหนึ่งเต็ม_ชั้นสองยังว่าง/"
            "ตอนนับหนึ่งสองสามแล้วค่อยถ่าย/หนึ่งในสองคนนี้ต้องไป<place>/เบอร์หนึ่งของตลาดยังเป็นเจ้าเดิม_เบอร์สองตามมาติดๆ/"
            "ไข่หนึ่งแผงกับนมสองขวดรวมร้อยสามสิบ/เอา<menu>หนึ่ง_<menu>สอง/บวกหนึ่งลบสองเหลือเท่าไหร่/"
            "หมูสองขีด_กุ้งสามขีดเท่าไหร่/น้ำหนักขึ้นมา<n>ขีด/ขีดเส้นใต้ตรงหัวข้อแล้วก็ขีดฆ่าชื่อ<who>ออก/จุดนัดพบอยู่<place>_จุดจอดรถอยู่อีกฝั่ง/"
            "ใช้ bullet กี่อันดีในหน้านี้/ใส่ขีดหน้า<r1>กับ<r2>ด้วย/"
            "รายละเอียดมีดังนี้_<who>ขอเลื่อนไป<day>เพราะติดงานที่<place>/เหตุผลเป็นดังนี้_คือเรายังไม่พร้อมเรื่อง<topic>/"
            "ของที่ต้องซื้อมีแค่<grocery>อย่างเดียว/เมื่อวานซื้อ<grocery>_<grocery>_แล้วก็<grocery>มาแล้ว/"
            "กิน<menu>กับ<menu>และ<menu>จนอิ่ม/<people>กับ<people>ไป<place>ด้วยกัน/มี<count>เรื่องที่ต้องคุย_เดี๋ยวพิมพ์ส่งให้ทีหลัง/"
            "สรุปมี<count>ข้อตามที่<who>ส่งในไลน์/รายการ<o1>โอนแล้ว_รายการ<o2>รอตรวจ/ข้อดีมีเยอะแต่ข้อเสียก็มี<count>ข้อ/"
            "option <c1> ดีกว่า option <c2> ตรงที่ไม่ต้อง<act>/version <c1> พังแต่ version <c2> ใช้ได้/คำถาม<o1>กับคำถาม<o2>ขอข้าม<np>/"
            "<frame>_แต่ขอ<act>ก่อน/<frame>_เดี๋ยวพิมพ์ส่งให้/<H>เสร็จหมดแล้ว<p>/<H>เหลือแค่<act>/<announce>_<act>อย่างเดียวพอ/"
            "ข้อแรก<act>ก่อน_ที่เหลือเดี๋ยวบอกอีกที/หนึ่งคือ<act>_นอกนั้นยังไม่ได้คิด/ข้อ 1 <act>_แค่นี้ก่อน/"
            # Existing items named in a row, then one thing said about all of them.
            "<r1>_<q2>_<q3>ทำเสร็จหมดแล้ว/<r1>_<q2>_และ<q3>ใช้คำตอบเดียวกัน/ช่วยตรวจ<r1>_<q2>_<q3>ให้หน่อย<np>/"
            "<r1>กับ<q2>ส่งไปแล้ว_ที่เหลือส่ง<day>/<r1>_<q2>_ไปจนถึงข้อสุดท้ายยังไม่มีใครตรวจ/ทำ<r1>_<q2>_<q3>เสร็จแล้วค่อย<act>/"
            "<me>อ่าน<r1>จบแล้ว_กำลังดู<q2>กับ<q3>อยู่/<who>เอา<r1>_<q2>_<q3>ไปทำต่อแล้ว/"
            # One marker and no second item, often with a number nearby.
            "ข้อแรกมี<n>ตัวเลือก_ลองอ่านดีๆ/ข้อ<1>ใช้เวลา<2>นาที_ทั้งชุดเกือบ<3>ชั่วโมง/ข้อแรกยังไม่เข้าใจ_อธิบายอีกทีได้ไหม<kha>/"
            "เหลือข้อสุดท้ายแล้ว_ขออีก<n>นาที/ข้อสุดท้ายยากสุด_ข้ามไปก่อนก็ได้/ข้อแรกง่ายแต่ข้อสุดท้ายทำเอาปวดหัว/"
            "ข้อแรกกับข้อสุดท้ายถามเรื่องเดียวกัน/ข้อหนึ่งที่ต้องระวังคืออย่าลืม<act>/ข้อแรกผ่านแล้ว_อีก<2>ข้อรอ<who>ตรวจ/"
            # Amounts, clock times, dates and prices that happen to count up.
            "มี<1>ห้องนอน_<2>ห้องน้ำ_จอดรถได้<3>คัน/ใส่น้ำตาล<1>ช้อน_นม<2>ช้อน_น้ำร้อน<3>แก้ว/"
            "ไก่<1>ตัว_หมู<2>กิโล_ไข่<3>แผงพอไหม<kha>/ทีมเราได้<1>เหรียญทอง_<2>เหรียญเงิน_<3>เหรียญทองแดง/"
            "<1>ทุ่มกินข้าว_<2>ทุ่มดูซีรีส์_<3>ทุ่มก็นอนแล้ว/บ่ายสองประชุม_บ่ายสามคุยกับ<who>/ช่วง<1>ถึง<3>ทุ่ม<me>ไม่ว่าง/"
            "วันที่<1>ไป<place>_วันที่<2>พัก_วันที่<3>กลับ/วันที่<1>เดือน<2>ปีหน้าเริ่มงานที่<place>/"
            "<1>ชิ้น<price>บาท_<2>ชิ้น<price>บาท_<3>ชิ้นส่งฟรี/แก้วแรก<price>บาท_แก้วที่<2>ลดครึ่งราคา/"
            "ผู้ใหญ่<price>บาท_เด็ก<price>บาท_ซื้อครบ<3>ใบแถม<1>ใบ/ข้อแรกเลยราคา<price>บาทแพงไปไหม<kha>/"
            # Words that only begin like a number.
            "ข้อแรกผ่านแล้ว_สามารถ<act>ต่อได้เลย/ข้อแรก<who>บอกว่าสามารถข้ามได้/<1>คนสามารถจองได้<2>ที่/"
            "สามารถ<act>ได้ตั้งแต่<time>เลย<np>/สองสามวันนี้<me>ไม่สามารถ<act>ได้/ข้อหนึ่งให้สามี<who>ไปถามแทนแล้ว",
    "slip": "<r1><oops><r2>ต่างหากที่ยาก/ดู<r1>_<oops>_<r2>ให้หน่อย/หมายถึง<r1>_<oops>_<r2>ในสัญญา",
}

DEV_ACTS = {
    "garden": ("งานสวน/แผนปลูกผัก/ขั้นตอนปลูกพริก",
               "พรวนดินแปลงหลังบ้าน/หว่านเมล็ดโหระพา/ใส่ปุ๋ยคอก<n>กระสอบ/ตัดกิ่งมะม่วง/คลุมฟาง/ทำค้างถั่ว/เก็บใบไม้แห้ง/"
               "ย้ายกระถางกล้วยไม้/ฉีดน้ำส้มควันไม้/ขุดร่องระบายน้ำ/เพาะกล้า<n>ถาด/กำจัดหอยทาก"),
    "shop": ("งานเปิดร้าน/สิ่งที่พนักงานต้องทำ/งานหลังปิดร้าน",
             "เปิดเครื่องชงกาแฟ/นับเงินทอน/เช็ก stock แก้ว/เช็ดเคาน์เตอร์/ติดป้ายโปรโมชัน/ถ่ายรูปสินค้าใหม่/ตอบแชตลูกค้า/"
             "แพ็กของ<n>กล่อง/เรียกไรเดอร์ตอน<time>/ปิดยอดใน POS/เติมเมล็ดกาแฟ/ล็อกประตูหลังร้าน"),
    "video": ("งานตัดคลิป/สิ่งที่ต้องถ่าย/คิวถ่ายทำ",
              "เขียนบทตอนใหม่/จัดไฟในสตูดิโอ/อัดเสียงพากย์/ทำ subtitle/เลือกเพลงประกอบ/export ไฟล์ 4K/upload ขึ้น YouTube/"
              "ทำปกคลิป/ยืมกล้องจาก<who>/ตัดฉาก<n>วินาทีท้ายออก/ลบเสียงลม/ตั้งเวลาโพสต์ตอน<time>"),
    "moving": ("เรื่องย้ายหอ/แผนย้ายบ้าน/เช็กลิสต์วันขนของ",
               "แพ็กจานชามใส่ลัง/เรียกรถกระบะ<n>คัน/ยกเลิกเน็ตห้องเก่า/คืนกุญแจให้<who>/แจ้งเปลี่ยนที่อยู่/ถอดผ้าม่าน/"
               "ขายโซฟาตัวเก่า/ถ่ายรูปห้องไว้เป็นหลักฐาน/ทวงเงินประกัน/ติดตั้งเครื่องซักผ้า/ห่อกระจกด้วยบับเบิล"),
}
DEV_CLAIMS = {
    "survey": ("ความเห็นของลูกบ้าน/สิ่งที่ผู้ปกครองบ่น/ผลสำรวจ",
               "ลิฟต์เสียทุกเดือน/สนามเด็กเล่นเก่าแล้ว/ค่าเรียนขึ้นเร็วเกินไป/รถรับส่งมาไม่ตรงเวลา/ไฟทางเดินมืด/อาหารกลางวันรสจัด/"
               "แม่บ้านมาแค่<n>ครั้งต่อสัปดาห์/กล้องวงจรปิดใช้ไม่ได้/สระน้ำไม่สะอาด/ประกาศแจ้งกระชั้นเกินไป/"
               "สามารถจอดรถได้แค่<n>คัน/ไม่สามารถติดต่อนิติได้/สองตึกใช้ทางเข้าเดียวกัน"),
}
DEV_THINGS = {
    "tools": ("เครื่องมือที่ต้องยืม/อะไหล่ที่ต้องสั่ง/ของในกล่องช่าง",
              "ไขควงปากแฉก/สว่านไร้สาย/ตะปู<n>กล่อง/เทปพันสายไฟ/บันไดพับ/ค้อนยาง/ประแจเลื่อน/ปูนกาว<n>ถุง/กาวร้อน/ตลับเมตร/"
              "battery สำรอง"),
    "dessert": ("ขนมที่จะทำขาย/วัตถุดิบเบเกอรี่/ของหวานในงาน",
                "บราวนี่/คุกกี้เนยสด/เค้กส้ม<n>ชิ้น/ทองหยอด/ลอดช่อง/วิปครีม/ผงโกโก้/แป้งเค้ก<n>กิโล/cheesecake/วุ้นมะพร้าว/ครัวซองต์"),
    "animals": ("สัตว์ที่อยู่ในฟาร์ม/สัตว์ที่รับฝาก/ตัวที่ต้องฉีดวัคซีน",
                "กระต่าย/แพะ<n>ตัว/เป็ดเทศ/นกแก้ว/เต่า/หนูแฮมสเตอร์/ม้าแคระ/husky/ปลาคาร์ป/ห่าน/แกะ"),
    "fees": ("ค่าใช้จ่ายออกบูท/รายการเบิกของชมรม/ยอดค้างจ่าย",
             "ค่าเช่าพื้นที่<price>บาท/ค่าป้ายไวนิล<n>ผืน/ค่าถุงกระดาษ<price>บาท/ค่าจ้างพาร์ตไทม์<n>คน/ค่าจอดรถ<price>บาท/"
             "ค่าชุดนักกีฬา<n>ชุด/ค่าน้ำแข็ง<price>บาท/ค่าเหรียญรางวัล<n>เหรียญ"),
}
DEV_WORDS = {
    "who": "ลุงชัย/พี่ปุ๊ก/น้องฟ้า/ผู้จัดการ/คุณอรทัย/ช่างเบิร์ด/โค้ช/Lisa",
    "day": "มะรืนนี้/คืนนี้/วันอังคาร/วันพฤหัส/วันเสาร์/ต้นเดือน/หลังปีใหม่",
    "time": "ตีห้า/แปดโมงครึ่ง/บ่ายโมง/ห้าโมงเย็น/สองทุ่ม/11 โมง",
    "place": "โกดัง/ภูเก็ต/สถานีบางซื่อ/ร้านกาแฟ/สนามกีฬา/อุดร/ท่าเรือ",
    "topic": "ค่ามัดจำ/ผังที่นั่ง/ตารางแข่ง/ใบอนุญาต/website ร้าน/แบบแปลนครัว/ยอดบริจาค",
    "frame": "<H>ทั้งหมด<count>ข้อ/<H>แบ่งเป็น<count>ส่วน/<who>ให้<me>แจ้ง<H>/ทวน<H>อีกที<np>/เริ่มที่<H>/ขอไล่<H>ให้ฟัง/"
             "อัปเดต<H><p>/สรุป<H><count>เรื่อง<np>",
    "announce": "<H>เป็นดังนี้/<H>ดังต่อไปนี้<p>/<H>มีรายการดังนี้/ทวน<H>ตามนี้<np>/นี่คือ<H>ทั้งหมดดังนี้",
    "close": "จบแค่นี้<p>/ช่วยดูให้ที<np>/ขอบใจมาก/รับทราบแล้วพิมพ์บอกด้วย<np>/ครบแล้ว<p>/ขอให้เสร็จก่อน<day><np>/"
             "มีคำถามโทรหา<who>ได้/เอาตามนี้แหละ/ข้อสองสำคัญที่สุด<np>/ใครไม่สะดวกแจ้ง<me>ล่วงหน้า",
    "tail": "เลย/หลัง<time>/ให้ครบ/ตรง<place>/แบบคราวก่อน/ช่วง<day>",
    "filler": "เออ/อึม/อ้า/ประมาณว่า/ยังไงดี",
    "oops": "อุ๊ยผิด/โทษทีไม่ใช่/เดี๋ยวนะไม่ใช่",
    "noun": "ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/ข้อ/อย่าง/อัน/เรื่อง/ขั้นตอน/หัวข้อ/รายการ",
    "bulletword": "ขีด/ขีด/บุลเล็ต/bullet/หัวข้อย่อย/เครื่องหมายลบ",
    "plain": "<who>มาถึง<place>ตั้งแต่<time>/ขอยืมรถไป<place>แป๊บนึง<np>/<topic>เมื่อวานโอเคแล้ว_ไม่ต้องห่วง/อากาศที่<place>หนาวกว่าที่คิด/"
             "คืนนี้บอลเตะกี่โมง/<me>เพิ่ง<act>เมื่อเช้านี้เอง/รบกวน<who><act>ที/น่าจะ<act>ทัน<day>/จำได้ไหมว่าใคร<act>/"
             "<dessert>ร้านนั้นหวานไปนิด/แถว<place>มีที่พักราคาไม่เกิน<n>พันไหม/<who>ป่วยเลยไม่ได้มา/"
             "กว่าจะคุยเรื่อง<topic>จบก็<time>แล้ว/ทะเบียนรถลงท้าย <phone> ใช่ไหม<kha>/password wifi ที่<place>คืออะไร/"
             "เห็น<animals>ตัวนั้นแล้วอยากเลี้ยงบ้าง/ตั้งใจจะ<act>ตั้งนานแล้ว/ยินดีด้วยนะ_ได้ข่าวจาก<who>/"
             "<who>ทำ<tools>หล่นแถว<place>/เลื่อน<topic>เป็น<day>ได้ไหม<kha>/กลับถึงบ้านแล้วส่งข้อความมาด้วย",
    "link": "_/_/_ก็เลย_/_ส่วน_",
    "hard": "โจทย์<r1>ยากพอๆ กับ<r2>/<r1>คิดนานมาก_พอถึง<r2>หมดเวลา/เฉลย<r1>สลับกับ<r2>หรือเปล่า/น้องได้คะแนนเต็ม<r1>แต่พลาด<r2>/"
            "ข้อบังคับ<r1>ใช้ร่วมกับ<r2>ไม่ได้/ทนายบอกให้ตัด<r1>และเขียน<r2>ใหม่/ดูประกาศมาตรา<c1>ประกอบมาตรา<c2>/"
            "กรมธรรม์<r1>คุ้มครองน้อยกว่า<r2>/รุ่น<o1>เบากว่ารุ่น<o2>ตั้งเยอะ/โลโก้อัน<o1>ดูแพงกว่าอัน<o2>/"
            "ทีม<o1>กับทีม<o2>คะแนนเท่ากัน/เอา<r1>ไปรวมกับ<r2>แล้วพิมพ์ใหม่/<r1>ไม่ต้องแก้_แก้แค่<r2>พอ/"
            "<r1>ที่ให้<act>ยังค้างอยู่_<r2>ปิดไปแล้ว/เลือก<r1>จะได้ไม่ต้อง<act>เหมือน<r2>/<who>รับ<r1>_<me>รับ<r2>เอง/"
            "อย่างแรกที่นึกถึงคือ<topic>/ข้อแรกสำคัญมาก_ห้ามลืมเด็ดขาด/แรกๆ ก็<act>ทุกวัน_หลังๆ เริ่มขี้เกียจ/"
            "เดือนแรกขายได้น้อย_เดือนที่สองดีขึ้นมาก/บ้านหลัง<o1>อยู่<place>_หลัง<o2>อยู่<place>/ประตู<c1>ปิด_ให้ออกประตู<c2>/"
            "วิ่งได้ที่หนึ่ง_ส่วนเพื่อนได้ที่สอง/กาแฟหนึ่งแก้ว_ชาสองแก้วใส่ถุงแยก/เหนือขีดจำกัดของเครื่องไปแล้ว_ขีดแบตก็เหลือน้อย/"
            "ปลาหมึกสามขีดครึ่ง/เรื่องมันเป็นดังนี้_<who>ลืมของไว้ที่<place>เลยต้องกลับไปเอา/"
            "บ้านเราเคยเลี้ยง<animals>_<animals>_และ<animals>/ยืม<tools>กับ<tools>ของ<who>มาใช้ก่อน/"
            "<who>บอกว่ามี<count>ข้อแต่<me>จำไม่ได้แล้ว/ตาราง<o1>ถูกแล้ว_ตาราง<o2>ยังผิดอยู่/flight <c1> ถูกกว่า flight <c2> นิดเดียว/"
            "<frame>_ขอเวลาหาไฟล์แป๊บ/<H>ยังไม่เริ่มเลย/<announce>_มีแค่<act>/ข้อแรก<act>_ข้ออื่นรอ<who>มาคุย/"
            "<r1>_<q2>_<q3>ผ่านการตรวจแล้ว/เมื่อวานแก้<r1>_<q2>_แล้วก็<q3>ไปแล้ว/ฝาก<who>อ่าน<r1>_<q2>_<q3>ซ้ำอีกรอบ/"
            "<r1>_<q2>_จนถึงข้อสุดท้ายเป็นปรนัย/<r1>กับ<q2>เหมือนกันทุกคำ_ลอกมาหรือเปล่า/คะแนน<r1>_<q2>_<q3>รวมกันได้เต็ม/"
            "ข้อแรกให้เลือก<n>คำตอบ/ข้อ<1>หัก<2>คะแนนเพราะส่งช้า<3>วัน/ยังไม่ได้อ่านข้อแรกเลย/ติดข้อสุดท้ายข้อเดียว_นั่งคิดมา<n>ชั่วโมงแล้ว/"
            "ข้อสุดท้ายแจกคะแนนฟรี/ข้อแรกกับข้อสุดท้ายใช้สูตรเดียวกัน/ข้อหนึ่งที่คนมักมองข้ามคือ<topic>/"
            "ขอกุญแจ<1>ดอก_บัตรจอดรถ<2>ใบ_รีโมต<3>อัน/คอนโด<1>ตึก_<2>ลิฟต์_<3>ชั้นจอดรถ/แบ่งยา<1>เม็ดเช้า_<2>เม็ดเย็น/"
            "<1>ทุ่มซ้อม_<2>ทุ่มพัก_<3>ทุ่มเก็บของ/ตี<1>ยังไม่นอน_ตี<2>ก็ยังเล่นเกม_ตี<3>ถึงจะหลับ/"
            "วันที่<1>ซ้อม_วันที่<2>แข่ง_วันที่<3>แจกรางวัล/นัดวันที่<2>เดือน<3>ที่<place>/"
            "<1>แพ็ก<price>บาท_<2>แพ็ก<price>บาท_<3>แพ็กมีของแถม/ชั่วโมงแรก<price>บาท_ชั่วโมงที่<2>ลดให้อีก/มัดจำ<price>บาท_จ่าย<2>งวด/"
            "ข้อแรกตรวจเสร็จแล้ว_สามารถ<act>ได้เลย/ข้อแรกไม่สามารถแก้ได้หลังส่ง/บัตร<1>ใบสามารถเข้าได้<2>คน/"
            "ไม่สามารถ<act>ได้ทัน<day>/สองสามคนบอกว่าสามารถ<act>เองได้",
    "slip": "<r1>_<oops>_<r2>สิที่ผิด/เปิดไปที่<r1>_<oops>_<r2>",
}


def _bank(acts, claims, things, words):
    split = lambda table: {k: (h.split("/"), i.split("/")) for k, (h, i) in table.items()}
    return {"acts": split(acts), "claims": split(claims), "things": split(things),
            "words": {k: v.split("/") for k, v in words.items()}}


BANKS = {"train": _bank(TRAIN_ACTS, TRAIN_CLAIMS, TRAIN_THINGS, TRAIN_WORDS),
         "dev": _bank(DEV_ACTS, DEV_CLAIMS, DEV_THINGS, DEV_WORDS)}

ONES = ("", "หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า")
NUMBER_WORD = f"(?:{'|'.join(ONES[1:])}|เอ็ด|สิบ)"
ENGLISH = {"number": ("number one", "number two", "number three", "number four", "number five", "number six"),
           "นัมเบอร์": ("นัมเบอร์วัน", "นัมเบอร์ทู", "นัมเบอร์ทรี", "นัมเบอร์โฟร์", "นัมเบอร์ไฟว์", "นัมเบอร์ซิกซ์"),
           "first": ("first", "second", "third", "fourth", "fifth", "sixth")}
# "อย่างหนึ่ง" means "one thing", so only these nouns take a number without ที่.
BARE_NOUNS = {"ข้อ", "ขั้น", "สเต็ป"}
SLOT = re.compile(r"<(\w+)>")


def thai_number(n):
    if n < 10:
        return ONES[n]
    tens, one = divmod(n, 10)
    return {1: "", 2: "ยี่"}.get(tens, ONES[tens]) + "สิบ" + ("เอ็ด" if one == 1 else ONES[one])


class Speaker:
    """One row's voice: the politeness, number style and domain stay the same from start to end."""

    def __init__(self, split, rng):
        self.rng, self.bank = rng, BANKS[split]
        man = rng.random() < 0.5
        self.voice = {"p": "ครับ" if man else "ค่ะ", "kha": "ครับ" if man else "คะ", "np": "นะครับ" if man else "นะคะ",
                      "me": rng.choice(("ผม", "เรา", "พี่") if man else ("หนู", "เรา", "ฉัน"))}
        self.digits = rng.random() < 0.5
        self.gap = " " if rng.random() < 0.7 else ""
        self.act_domain = rng.choice(list(self.bank["acts"]))
        self.heading, self.count, self.used = "", rng.randint(2, 5), set()
        self.noun, first = "ข้อ", rng.choice((1, 1, 1, 1, 1, 2, 3, 4, 6, 9, 11, 14))
        self.refs = [first, first + 1, first + 2]

    def number(self, n):
        return f"{self.gap}{n}{self.gap}" if self.digits else thai_number(n)

    def ordinal(self, n, noun="", last=False):
        """Return what follows a marker noun, such as แรก, ที่สอง, ที่ 3 or สุดท้าย."""
        roll = self.rng.random()
        if n == 1 and roll < 0.5:
            return "แรก"
        if last and roll < 0.3:
            return "สุดท้าย"
        bare = noun in BARE_NOUNS and self.rng.random() < 0.7
        return ("" if bare else "ที่") + self.number(n)

    def fresh(self, options):
        left = [o for o in options if o not in self.used] or options
        pick = self.rng.choice(left)
        self.used.add(pick)
        return pick

    def slot(self, match):
        name = match[1]
        if name in self.voice:
            return self.voice[name]
        if name == "H":
            self.heading = self.heading or self.fill(self.rng.choice(self.bank["acts"][self.act_domain][0]))
            return self.heading
        if name.isdigit():
            return self.number(int(name))
        if name == "price":
            hundreds, tens = self.rng.randint(1, 9), self.rng.randint(0, 9)
            return self.number(hundreds * 100 + tens * 10) if self.digits else \
                ONES[hundreds] + "ร้อย" + thai_number(tens * 10)
        if name == "n":
            return self.number(self.rng.randint(2, 9))
        if name == "count":
            return self.number(self.count)
        if name == "phone":
            return "".join(str(self.rng.randint(0, 9)) for _ in range(4))
        if name in ("r1", "r2"):
            n = self.refs[int(name[1]) - 1]
            return self.noun + self.ordinal(n, self.noun, last=name == "r2")
        if name in ("q2", "q3"):
            return self.number(self.refs[int(name[1]) - 1])
        if name in ("o1", "o2"):
            return self.ordinal(self.refs[int(name[1]) - 1])
        if name in ("c1", "c2"):
            return self.number(self.rng.randint(1, 49) + 50 * (name == "c2"))
        if name in ("d1", "d2"):
            return self.number(self.rng.randint(1, 15) + 15 * (name == "d2"))
        if name == "act":
            return self.fresh(self.bank["acts"][self.act_domain][1])
        if name in self.bank["things"]:
            return self.fresh(self.bank["things"][name][1])
        return self.fresh(self.bank["words"][name])

    def fill(self, text):
        while SLOT.search(text):
            text = SLOT.sub(self.slot, text)
        return text

    def word(self, name):
        return self.fill(f"<{name}>")


def numbered_markers(speaker, n):
    """n markers in one speaking style, with the connecting words that go away with them."""
    rng = speaker.rng
    style = rng.choices(("noun", "mixed", "word", "digit", "ที่", "หมายเลข", *ENGLISH), (66, 43, 13, 9, 3, 2, 2, 2, 3))[0]
    if style in ("noun", "mixed"):
        noun, bare, digits = speaker.word("noun"), set(), speaker.digits
        if style == "mixed":
            # The first marker keeps its noun and at least one later marker is only a number.
            noun = rng.choice(("ข้อ", noun))
            bare = set(rng.sample(range(2, n + 1), rng.randint(1, n - 1)))
            if len(bare) > 1 and rng.random() < 0.4:
                bare.discard(n)
        marks = []
        for i in range(1, n + 1):
            if style == "mixed":
                speaker.digits = digits != (rng.random() < 0.3)
            mark = noun + speaker.ordinal(i, noun, last=i == n)
            if i in bare:
                mark = speaker.number(i)
            elif style == "mixed" and i == n and rng.random() < 0.4:
                mark = rng.choice((noun + "สุดท้าย", noun + "สุดท้าย", "สุดท้าย"))
            elif i > 1 and rng.random() < 0.12:
                mark = rng.choice((noun + "ถัดไป", noun + "ต่อไป", noun + "ถัดมา", noun + "ต่อมา", "อีก" + noun, "ต่อไป", "ต่อมา"))
            elif i == n > 2 and rng.random() < 0.06:
                mark = "สุดท้าย"
            marks.append(mark.strip())
        speaker.digits = digits
    elif style == "word":
        marks = [thai_number(i) for i in range(1, n + 1)]
    elif style == "digit":
        dot = "." if rng.random() < 0.25 else ""
        marks = [f"{i}{dot}" for i in range(1, n + 1)]
    elif style in ENGLISH:
        marks = list(ENGLISH[style][:n])
    else:
        marks = [style + (f"{speaker.gap}{i}" if speaker.digits else thai_number(i)) for i in range(1, n + 1)]
    if style in ("noun", "mixed", "word", "ที่"):
        chatty = rng.random() < 0.3
        for i in range(n):
            if chatty and i and rng.random() < 0.4:
                marks[i] = rng.choice(("แล้วก็", "และ", "ส่วน", "แล้ว")) + (speaker.gap if marks[i][0].isdigit() else "") + marks[i]
            if chatty and rng.random() < 0.5:
                marks[i] += (speaker.gap if marks[i][-1].isdigit() else "") + rng.choice(
                    ("คือ", "ก็คือ", "นะ", speaker.voice["np"]) + (("เลย", "เลยคือ") if i == 0 else ()))
    return marks


def list_items(speaker, kinds, n):
    rng = speaker.rng
    is_act, headings, options = rng.choice([(kind == "acts", *d) for kind in kinds for d in speaker.bank[kind].values()])
    speaker.heading, speaker.count = speaker.fill(rng.choice(headings)), n
    items = []
    for _ in range(n):
        # Amounts inside items teach that "ไข่ 2 แผง" is not the second marker.
        counted = [o for o in options if re.search("<(n|price)>", o) and o not in speaker.used]
        item = speaker.fill(speaker.fresh(counted if counted and rng.random() < 0.25 else options))
        if is_act and rng.random() < 0.15:
            item += speaker.word("tail")
        if is_act and rng.random() < 0.05:
            item += "แล้วก็" + speaker.fill(speaker.fresh(options))
        items.append(item)
    if rng.random() < 0.12:
        items[-1] += speaker.voice["np"]
    return items


def around_list(speaker, opening, body):
    """Prose before the list, and after it behind the closing bar."""
    rng = speaker.rng
    if rng.random() < 0.12:
        opening = speaker.word(rng.choice(("plain", "plain", "hard"))) + "_" + opening
    text = (opening + "_" if opening else "") + body
    if rng.random() < 0.45:
        text += "_|" + speaker.word("close")
        if rng.random() < 0.15:
            text += "_" + speaker.word("plain")
    return text


def numbered(speaker):
    n = speaker.rng.choices((2, 3, 4, 5, 6), (30, 35, 20, 10, 5))[0]
    items = list_items(speaker, ("acts", "acts", "claims", "things"), n)
    opening = speaker.word("frame") if speaker.rng.random() < 0.6 else ""
    marks = numbered_markers(speaker, n)
    body = "_".join(f"[{m}]{' ' if m[-1].isdigit() and speaker.gap else '_'}{i}" for m, i in zip(marks, items))
    return around_list(speaker, opening, body)


def bullet(speaker):
    rng = speaker.rng
    n = rng.choices((2, 3, 4, 5, 6), (15, 35, 25, 15, 10))[0]
    items = list_items(speaker, ("things", "things", "acts", "claims"), n)
    if rng.random() < 0.4:
        mark = speaker.word("bulletword")
        opening = speaker.word(rng.choice(("frame", "announce"))) if rng.random() < 0.7 else ""
        return around_list(speaker, opening, "_".join(f"{{{mark}}}_{i}" for i in items))
    marks = [""] * n
    if rng.random() < 0.3:
        marks[-1] = rng.choice(("และ", "แล้วก็", "กับ"))
    return around_list(speaker, speaker.word("announce"), "_".join(f"{{{m}}}{i}" for m, i in zip(marks, items)))


def plain(speaker):
    text = speaker.word("plain")
    for _ in range(speaker.rng.choices((0, 1, 2), (35, 45, 20))[0]):
        text += speaker.word("link") + speaker.word("plain")
    return text + ("_" + speaker.word("close") if speaker.rng.random() < 0.1 else "")


def hard(speaker, kind="hard"):
    rng = speaker.rng
    if rng.random() < 0.2:
        speaker.noun = speaker.word("noun")
    text = speaker.word(kind)
    if rng.random() < 0.25:
        text = speaker.word("plain") + "_" + text
    if rng.random() < 0.2:
        text += "_" + speaker.word("hard")
    if rng.random() < 0.3:
        text += "_" + speaker.word("close")
    return text


def disfluent(speaker):
    """A list or a near-miss with hesitations. Both sides get the same noise, so noise alone says nothing."""
    rng = speaker.rng
    kind = rng.choices((numbered, bullet, hard, plain), (42, 18, 28, 12))[0]
    text = hard(speaker, "slip") if kind is hard and rng.random() < 0.3 else kind(speaker)
    if kind is numbered and rng.random() < 0.35:
        marks = re.findall(r"\[([^\]]+)\]", text)
        i = rng.randrange(len(marks))
        wrong = marks[(i + 1) % len(marks)] + speaker.word("oops") if rng.random() < 0.4 else marks[i] + "_"
        text = text.replace(f"[{marks[i]}]", f"[{wrong}{marks[i]}]", 1)
    pauses = [m.start() for m in re.finditer("_", text)]
    for at in sorted(rng.sample(pauses, min(len(pauses), rng.randint(1, 3))), reverse=True):
        # A hesitation before the closing words belongs to them, not to the last item.
        bar = "|" if text[at + 1] == "|" else ""
        text = text[:at] + f"_{bar}{speaker.word('filler')}_" + text[at + 1 + len(bar):]
    return text if pauses else speaker.word("filler") + "_" + text


def as_transcribed(text, rng):
    """Turn pauses into ASR spacing: pasted together, spaced by phrase, or a mix."""
    space = rng.choices((0.0, 1.0, 0.5), (45, 35, 20))[0]
    text = re.sub(r"([A-Za-z0-9.][\[\]{}|]*)_(?=[\[\]{}|]*[A-Za-z0-9])", r"\1 ", text)
    # "หน้าสี่สิบ" and the marker "สอง" would join into 42, so that pause always prints.
    text = re.sub(rf"({NUMBER_WORD})_(?=\[{NUMBER_WORD})", r"\1 ", text)
    text = re.sub("_", lambda _: " " if rng.random() < space else "", text)
    if space == 0 and rng.random() < 0.3:
        text = re.sub(r"(?<=[฀-๿]) (?=[A-Za-z0-9])|(?<=[A-Za-z0-9]) (?=[฀-๿])", "", text)
    return re.sub(" +", " ", text).strip()


MAKERS = {"numbered": numbered, "bullet": bullet, "hard": hard, "plain": plain, "disfluent": disfluent}


def unlabelled(text):
    return re.sub(r"[\[\]{}|]", "", text)


def rows(split, seed):
    """Yield (category, annotated_text) in a fixed shuffled order. No two rows differ only by labels or spaces."""
    rng = random.Random(f"spoken-lists:{split}:{seed}")
    out, seen = [], set()
    for category, count in COUNTS[split].items():
        target = len(out) + count
        for _ in range(count * 50):
            text = as_transcribed(MAKERS[category](Speaker(split, rng)), rng)
            key = unlabelled(text).replace(" ", "")
            if key not in seen:
                seen.add(key)
                out.append((category, text))
                if len(out) == target:
                    break
        else:
            raise RuntimeError(f"{split} {category}: the bank is too small for {count} unique rows")
    rng.shuffle(out)
    yield from out


NUMBERED = re.compile(r"[^\[\]{}|]*(\[[^\[\]{}|]+\][^\[\]{}|]+){2,}(\|[^\[\]{}|]+)?")
BULLET = re.compile(r"[^\[\]{}|]*(\{[^\[\]{}|]*\}[^\[\]{}|]+){2,}(\|[^\[\]{}|]+)?")


def kind_of(text):
    """Return the list type or none. Reject malformed annotations."""
    if unlabelled(text) == text:
        return "none"
    if NUMBERED.fullmatch(text):
        return "numbered"
    if BULLET.fullmatch(text):
        return "bullet"
    raise ValueError(f"bad labels: {text}")


def check():
    def entries(bank):
        for table in ("acts", "claims", "things"):
            for headings, items in bank[table].values():
                yield from headings + items
        for name, options in bank["words"].items():
            if name not in ("noun", "bulletword", "link"):
                yield from options

    shared = set(entries(BANKS["train"])) & set(entries(BANKS["dev"]))
    assert not shared, f"train and dev share {shared}"
    allowed = {"numbered": {"numbered"}, "bullet": {"bullet"}, "hard": {"none"}, "plain": {"none"},
               "disfluent": {"numbered", "bullet", "none"}}
    every, answers = {}, {}
    for split, counts in COUNTS.items():
        every[split] = set()
        for seed in range(5):
            data = list(rows(split, seed))
            assert data == list(rows(split, seed)), "not reproducible"
            assert collections.Counter(c for c, _ in data) == counts
            assert len({unlabelled(t) for _, t in data}) == len(data)
            for category, text in data:
                assert kind_of(text) in allowed[category], (category, text)
                assert not re.search(r"[<>_/]|  |^ | $", text), text
                key = unlabelled(text).replace(" ", "")
                assert answers.setdefault(key, text.replace(" ", "")) == text.replace(" ", ""), \
                    f"two labellings: {answers[key]} and {text}"
                every[split].add(key)
            mix = collections.Counter(kind_of(t) for c, t in data if c == "disfluent")
            lengths = sorted(len(unlabelled(t)) for _, t in data)
            print(f"{split} seed {seed}: {len(data)} unique, disfluent {dict(mix)}, "
                  f"characters median {lengths[len(data) // 2]} max {lengths[-1]}")
    assert not every["train"] & every["dev"], "train and dev share a row"
    print(f"five seeds together: {len(every['train'])} train, {len(every['dev'])} dev, 0 shared")
    for split in COUNTS:
        data = list(rows(split, 0))
        for category in COUNTS[split]:
            print(f"\n{split} {category}", *[t for c, t in data if c == category][:6], sep="\n  ")


if __name__ == "__main__":
    check()
