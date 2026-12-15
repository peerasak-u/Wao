# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.5.5", "pythainlp==5.4.0"]
# ///
"""Training text for the spoken list model. Everything starts as text: no speech is synthesized or recognized.

    from generate import Bank, Composer
    composer = Composer(Bank("train"), seed=1)
    text, tags, words = composer.example()       # one dictation; per character its tag, and 1 or 2 where a word or a clause starts
    uv run tools/spoken_lists/generate.py 40     # prints samples

An example is put together from three kinds of material:

- `corpus/`, written for this model: situations with openings, items and endings (`kits`), sentences that only look
  like lists (`plain`), and whole dictations with the structure marked (`spoken`), and pairs of roles for final clauses (`phrases`). `corpus/GUIDE.md` says how.
- everyday Thai sentences from the two CC0 corpora that tools/build_typing_model.py pins.
- the grammar in this file: how people count aloud (ข้อแรก ... สอง ... ข้อสุดท้าย), and how Poopey misspells it. The
  misspelling rates were measured on 931 sentences whose spoken text was known.
"""
import conversation
import hashlib
import json
import random
import re
import sys
from functools import lru_cache
from itertools import accumulate
from pathlib import Path

from pythainlp.tokenize import word_tokenize

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from build_typing_model import fetch  # noqa: E402

CORPORA = HERE.parents[1] / ".model-cache" / "typing-corpora"
WEB = HERE.parents[1] / ".model-cache" / "spoken_lists" / "web"

# Character ids: 0 pads, 1 is anything unlisted. Latin letters are read in lower case, Thai digits as 0 to 9.
ALPHABET = " 0123456789abcdefghijklmnopqrstuvwxyz" + "".join(map(chr, range(0x0E01, 0x0E3B))) + "".join(map(chr, range(0x0E40, 0x0E4E))) + ".,!?:;-()/%\"'\n"
IDS = {c: i + 2 for i, c in enumerate(ALPHABET)}
IDS |= {c.upper(): i for c, i in list(IDS.items()) if "a" <= c <= "z"} | {chr(0x0E50 + d): IDS[str(d)] for d in range(10)}


def encode(text):
    return [IDS.get(c, 1) for c in text]


# Tags, one per character. The first character of every part has a tag of its own, an odd one, so that the model has to
# say exactly where a part starts.
OUT, NUMBER, NUMBER_IN, BULLET, BULLET_IN, ITEM, ITEM_IN, ENDING, ENDING_IN = range(9)


def inside(tag):
    return tag + tag % 2


THAI = "ก-๎"
HANGING = "ะัาำิีึืฺุู็่้๊๋์ํ๎"  # vowel signs and tone marks that belong to the letter before them
NUMBERS = "ศูนย์ หนึ่ง สอง สาม สี่ ห้า หก เจ็ด แปด เก้า สิบ สิบเอ็ด สิบสอง สิบสาม".split()


def weighted(text):
    """'ข้อ 46 / อย่าง 10' as (choices, cumulative weights). '_' stands for nothing."""
    choices, weights = [], []
    for part in text.split("/"):
        value, weight = part.strip().rsplit(" ", 1)
        choices.append("" if value == "_" else value)
        weights.append(float(weight))
    return choices, list(accumulate(weights))


# Words that can only be numbering an item.
PLAIN_NOUNS = weighted(
    "ข้อ 46 / อย่าง 10 / เรื่อง 10 / ประเด็น 4 / อัน 4 / ขั้นตอน 4 / ขั้น 3.5 / ประการ 3 / หัวข้อ 2 / รายการ 2 / งาน 2 / "
    "จุด 1.6 / สเต็ป 1.6 / เหตุผล 1.5 / ปัญหา 1.5 / สาเหตุ .7 / คำถาม .7 / อันดับ 1.5 / ลำดับ 1 / สิ่ง .8 / ข้อย่อย .3 / "
    "เป้าหมาย .3 / ภารกิจ .3 / ตัวเลือก .4 / วิธี .4 / กรณี .3 / ที่ 1 / เบอร์ .5 / _ 1.2")
# Words that mean something of their own. They number a list only after an opening that announces one.
THING_NOUNS = weighted(
    "วัน 2 / รอบ 2 / ที่ 2 / ตัว 2 / นัด 2 / คิว 2 / เฟส 3 / มติ 1 / แบบ 2 / ร้าน 1 / ใบ 1 / ชิ้น 1 / ช่วง 1 / กลุ่ม 1 / "
    "เมนู 1 / ชุด 1 / ทีม 1 / คน 1 / เคส 1 / โซน 1 / ด่าน 1 / บท 1 / กอง 1 / ซอง 1 / เที่ยว 1 / สถานี 1 / ทริป .5 / ท่า 1")
STORY_NOUNS = (
    "วัน คน ลูกคน รอบ ครั้ง ปี เดือน ห้อง ชั้น ตัว คัน กล่อง ภาค ตอน บท เล่ม แถว ทีม สาย ร้าน ด่าน สัปดาห์ อาทิตย์ เทอม ใบ แก้ว จาน "
    "คำ ลูก แผ่น ไม้ ชุด เตียง โต๊ะ บ้าน กลุ่ม คู่ เกม เซต ครึ่ง งวด ไตรมาส ช่วง หน้า แฟนคน ดราฟต์ เวอร์ชัน ที่ แบบ เพลง "
    "ท่อน ฉาก เคส ข้อความ ป้าย ซอย ตึก ประตู ถัง ถ้วย คำตอบ ล็อต รุ่น").split()

BEFORE_FIRST = weighted("_ 95 / เริ่มจาก 1.5 / เริ่มที่ .5 / เริ่มด้วย .4 / ก็ .4 / เอา .2 / ขอเริ่ม .2")
BEFORE_NEXT = weighted(
    "_ 84 / แล้วก็ 6.5 / และ 2.6 / ส่วน 2.2 / ต่อด้วย .7 / ตามด้วย .6 / จากนั้น .6 / ต่อไป .3 / ต่อมา .4 / มาที่ .4 / มาต่อ .2 / ต่อที่ .2")
BEFORE_LAST = weighted("_ 74 / แล้วก็ 11 / และ 5 / ส่วน 4 / ปิดท้ายด้วย .6 / มาถึง .5 / ต่อด้วย .5 / จบที่ .2")
AFTER = weighted(
    "คือ 34 / ก็คือ 13 / นะ 11 / นะครับ 5 / นะคะ 5 / ครับ 5 / ค่ะ 5 / เลย 4 / เลยนะ 1.6 / เลยคือ 1.2 / จ้ะ 1 / จ้า 1 / ก็ 2 / "
    "เนี่ย 1 / อะ 1 / นี่ .7 / คือว่า .7 / นี่คือ .6 / นะจ๊ะ .4 / เลยก็คือ .5 / นะพี่ .4 / นะแม่ .2 / นะลูก .3 / นะฮะ .3")
NEXT = weighted("ต่อไป 30 / ถัดไป 24 / ต่อมา 22 / ถัดมา 18")
SLIP = weighted("เอ้ย 5 / เอ๊ย 2 / ไม่ใช่ 2 / เอ่อ 1 / โทษที 1 / ไม่สิ 1")
IN_ENGLISH = [line.split("/") for line in (
    "first/second/third/fourth/fifth", "เฟิร์ส/เซคั่น/เทิร์ด/โฟร์ท/ฟิฟท์", "number one/number two/number three/number four/number five",
    "step one/step two/step three/step four/step five", "นัมเบอร์วัน/นัมเบอร์ทู/นัมเบอร์ทรี/นัมเบอร์โฟร์/นัมเบอร์ไฟว์")]
BULLETS = weighted(
    "ขีด 28 / บุลเล็ต 12 / บูลเล็ต 4 / บุลเล็ท 2 / บุลเลต 3 / บัลเล็ต 2 / บุลเล็ตพอยต์ 4 / บุลเล็ตพอยท์ 1 / bullet 5 / bullet point 1 / "
    "ขีดกลาง 7 / ขีดหน้า 1 / ดอกจัน 9 / แดช 5 / dash 2 / จุด 7 / หัวข้อย่อย 6 / ข้อย่อย 1.5 / เครื่องหมายลบ 3 / ลบ 1 / บวก 1.5 / "
    "เครื่องหมายบวก .6 / ดาว 1.6 / ติ๊ก 1 / ติ๊กถูก .6 / วงกลม .3 / จุดดำ .7 / ลูกศร .6 / เช็กบ็อกซ์ .3 / ขีดขีด .2 / หัวข้อ 1 / "
    "จุดกลม .2 / เส้น .2 / จุดหน้า .2")
FILLERS = weighted("เอ่อ 8 / อืม 4 / อ่า 2 / อะไรนะ 1 / แบบ 2 / ก็ 2 / คือ 1 / เดี๋ยวนะ .5 / เออ 1 / เอ้อ .5")
HEADINGS = weighted(
    "สิ่งที่ต้องทำ 3 / สิ่งที่ต้องทำวันนี้ 3 / รายการวันนี้ 1 / ของที่ต้องซื้อ 2 / งานวันนี้ 2 / สรุป 2 / สรุปประชุม 2 / สรุปสั้นสั้น 1 / "
    "แผนพรุ่งนี้ 1 / แผนงาน 1 / ช่วยจดหน่อย 1 / จดให้หน่อย 1 / ขอสรุปนะครับ 1 / โน้ตไว้ก่อน 1 / กันลืม 1 / to do list 1 / ลิสต์งาน 1 / "
    "ฟังนะ 1 / ฟังดีดีนะ 1 / เช็กลิสต์ 1 / มี{n}เรื่อง 2 / มี{n}ข้อ 2 / มี{n}อย่าง 2 / ขอ{n}ข้อ .7 / {n}เรื่องด่วน .7 / มีอยู่{n}ประเด็น 1 / "
    "ทั้งหมด{n}ขั้นตอน 1 / แบ่งเป็น{n}ส่วน .5 / มีหลายเรื่อง .7 / เรื่องที่จะคุย 1 / ประเด็นที่จะคุยวันนี้ 1 / อยากบอก{n}อย่าง .6")
TAILS = weighted(
    "มีดังนี้ 14 / ดังนี้ 14 / ดังต่อไปนี้ 4 / มีดังต่อไปนี้ 3 / ตามนี้ 10 / มีตามนี้ 4 / คือ 9 / ก็คือ 3 / ดังนี้ครับ 3 / ดังนี้ค่ะ 3 / ดังนี้นะคะ 1.5 / "
    "ดังนี้นะครับ 1.5 / ตามนี้เลย 3 / ตามนี้นะ 3 / ตามนี้ครับ 2 / ตามนี้ค่ะ 2 / มี{n}ข้อ 5 / มี{n}อย่าง 5 / มี{n}เรื่อง 4 / มี{n}ข้อคือ 2 / "
    "มี{n}อย่างคือ 2 / มี{n}ข้อดังนี้ 1 / มีอยู่{n}เรื่อง 2 / มีทั้งหมด{n}ข้อ 2 / อยู่{n}อย่าง 1.5 / ได้แก่ 2 / มี 2 / แบบนี้ 3 / แบบนี้นะ 2 / "
    "อย่างนี้ 1 / นะครับ 2 / นะคะ 2 / นะ 3 / ครับ 2 / ค่ะ 2 / เป็นข้อข้อ 1 / เป็นข้อข้อนะ .6 / มีประมาณนี้ 1 / ตามลำดับนี้ 1")
HELLO = weighted(
    "สวัสดีครับ 2 / สวัสดีค่ะ 2 / พี่ครับ 2 / พี่คะ 2 / ฮัลโหล 1 / โอเค 3 / โอเคนะ 1 / เอ่อ 3 / อ่า 1 / เอาล่ะ 1 / ทุกคน 1 / ทุกคนครับ 1 / "
    "แม่ 1 / น้อง 1 / เฮ้ย 1 / นี่ 1 / เออ 1 / ฝากด้วยนะ 1 / รบกวนหน่อยครับ 1 / ขอเล่าก่อน 1 / อรุณสวัสดิ์ค่ะ .5 / เทสเทส .3 / จดนะ 1")
ENDINGS = weighted(
    "ขอบคุณครับ 5 / ขอบคุณค่ะ 5 / ขอบคุณนะ 2 / ขอบคุณมากครับ 1 / แค่นี้ครับ 2 / แค่นี้ค่ะ 2 / แค่นี้แหละ 2 / เท่านี้แหละ 1 / เท่านี้ก่อน 1 / "
    "ประมาณนี้ครับ 2 / ประมาณนี้ค่ะ 2 / ประมาณนี้นะ 1 / หมดแล้ว 2 / จบ 1 / ฝากด้วยนะ 2 / ฝากด้วยครับ 1 / ตามนี้นะ 1 / ครบแล้ว 1 / "
    "ข้อ{k}ด่วนสุด 1 / ข้อ{k}สำคัญสุดนะ 1 / ข้อ{k}ถ้าไม่ทันไม่เป็นไร 1 / เอาข้อ{k}ก่อนเลย 1 / ข้อ{k}ถามพี่ก่อนนะ .7 / ข้อสุดท้ายไม่รีบ .7 / "
    "ข้อแรกสำคัญที่สุด 1 / ข้อแรกด่วนสุดนะ .6 / ทำ{n}ข้อนี้ให้เสร็จก่อนเลิกงาน 1 / ครบ{n}ข้อแล้วโทรมา 1 / ทั้ง{n}ข้อนี้ขอภายในพรุ่งนี้ 1 / "
    "ใครว่างช่วยข้อ{k}หน่อย .7 / {n}อย่างนี้พอ 1 / เดี๋ยวโทรหา 1 / ว่าไงบอกด้วย 1 / มีอะไรเพิ่มบอกได้เลย 1 / ใครมีอะไรเสริมไหม 1 / "
    "ถ้าไม่เข้าใจตรงไหนถามได้เลย 1 / เดี๋ยวส่งรูปตามไปนะ 1 / เจอกันพรุ่งนี้ 1 / ไม่รีบนะ 1 / โอเคนะ 1 / รับทราบด้วยนะ 1 / ตอบด้วย 1")
COUNTERS = (
    "แผง ขวด ถุง กล่อง ชิ้น อัน ตัว ใบ แพ็ก โหล กิโล ลิตร ชุด คู่ เล่ม แผ่น คน ครั้ง รอบ นาที ชั่วโมง วัน เดือน บาท หน้า ที่ จาน แก้ว ห่อ ม้วน "
    "เส้น ก้อน ลูก หัว กำ ซอง เครื่อง คัน ห้อง ข้อ อย่าง เรื่อง").split()
VERDICTS = (
    "ผ่านแล้ว/ยังไม่ผ่าน/ถูก/ผิด/ถูกหมด/ผิดนิดเดียว/ยังไม่ได้ทำ/ทำเสร็จแล้ว/ทำแล้ว/รอตรวจ/ยากมาก/ง่ายมาก/โอเค/โอเคแล้ว/ไม่เห็นด้วย/เห็นด้วย/"
    "ข้ามไปก่อน/ตอบไม่ได้/ทำไม่ทัน/ได้คะแนนเต็ม/ได้สามคะแนน/ได้ศูนย์/ไม่แน่ใจ/ยังงงอยู่/ตัดทิ้งไปแล้ว/แก้แล้ว/ยังไม่ได้แก้/เขาไม่ยอม/เรายอมได้/"
    "อ่านไม่ออก/ขอคิดดูก่อน/ไม่มีปัญหา/มีปัญหานิดหน่อย/ตอบเหมือนกัน/ลืมไปแล้ว/จำไม่ได้/ได้/ไม่ได้/ไม่เอา/น่าสนใจ/ตกลงกันแล้ว/ยังค้างอยู่/"
    "ขอผ่าน/ไม่เข้าใจ/พอไหว/ทำไม่ได้/หายไปไหน/เหมือนเดิม/ใช้ไม่ได้/ดีกว่า/แพงไป/ไม่ไหว/ยังไม่เริ่ม/เสร็จไปครึ่งนึง/ต้องแก้ใหม่/ซ้ำกับของเดิม").split("/")
VERDICT_LEADS = (
    "//////ข้อสอบเมื่อเช้า/การบ้านเลข/ที่ตกลงกันไว้/ในสัญญา/งานที่สั่งไป/แบบฝึกหัด/เช็กลิสต์รอบก่อน/ในใบสมัคร/ข้อเสนอของเขา/ที่คุยกันเมื่อวาน/"
    "ในแบบฟอร์ม/ลูกบอกว่า/ครูบอกว่า/เขาตอบมาว่า/พี่อ่านแล้วนะ/ผมว่า/สรุปว่า/ตรวจแล้ว/จากที่อ่านมา/ในเอกสารที่ส่งมา/ประเมินตัวเองแล้ว").split("/")
VERDICT_JOINS = weighted("_ 30 / แต่ 24 / ส่วน 16 / แล้วก็ 4 / กับ 2 / พอ 2 / แล้ว 4")
VERDICT_TAILS = weighted(
    "_ 60 / เอาไงดี 1 / ช่วยดูให้หน่อย 1 / สรุปยังไงดี 1 / แก้แล้วส่งมาใหม่นะ 1 / ครูว่าไง 1 / ที่เหลือยังไม่ได้ดู 1 / เครียดมาก 1 / "
    "แต่รวมรวมก็โอเค 1 / ใครได้บ้าง 1 / เสียดายมาก 1 / ขอบคุณครับ 1 / เดี๋ยวมาดูต่อ 1")
STORY_JOINS = weighted("_ 50 / แต่ 12 / ส่วน 10 / พอ 14 / แล้วก็ 6 / แล้ว 6 / จนถึง 1 / มา 2")
JOINS = weighted("แล้วก็ 8 / กับ 5 / และ 4 / แล้ว 4 / จากนั้นก็ 2 / เสร็จแล้วก็ 2 / แล้วค่อย 2 / หรือ 1 / ก่อน 1 / _ 5")
PHONE_LEADS = weighted("เบอร์ 5 / โทร 3 / เบอร์ผม 1 / เบอร์ช่าง 1 / เลขบัญชี 2 / รหัส 1 / ทะเบียน 1 / เลขพัสดุ 1 / โทรมาที่ 1")

# How Poopey hears the words that matter most here.
MISHEARD = {word: weighted(heard) for word, heard in {
    "หนึ่ง": "นึ่ง 5 / หนึง 2 / นึง 3 / หนื่ง 1 / นึ้ง 1", "สอง": "ส่อง 3 / ส้อง 2 / ซอง 1 / สอน 1", "สาม": "ซาม 1 / ส่าม 1 / สาน 1",
    "สี่": "สี 2 / สี้ 1 / ซี่ 1", "ห้า": "หา 2 / ฮ้า 1 / ห่า 1", "หก": "หบ 1 / โหก 1", "เจ็ด": "เจต 1 / เจด 2 / เจ็ต 1",
    "แปด": "แปต 1 / แบด 1", "เก้า": "เก่า 2 / เกา 1 / ก้าว 1", "สิบ": "ซิบ 1 / สิป 1", "แรก": "แลก 3 / แรค 1 / แร็ก 1",
    "สุดท้าย": "สุดทาย 3 / สุดร 1 / สุดท่าย 1 / ซุดท้าย 1 / สุท้าย 1", "ข้อ": "ขอ 3 / ข่อ 1 / ค้อ 1 / คอ 1 / ข้อข้อ 1",
    "อย่าง": "ย่าง 4 / ยัง 2 / อยาง 2 / อย่าน 1", "ขั้น": "คัน 6 / ขัน 2 / คั้น 1 / ขั่น 1", "เฟส": "เฟศ 4 / เฟด 1 / เฟซ 2 / เพส 1",
    "ประเด็น": "ประเด่น 2 / ประเดน 2 / ประเต็น 1", "ประการ": "ประกาน 2 / ปะการ 2", "เรื่อง": "เรื่อน 1 / เรือง 2 / เลื่อง 1",
    "สเต็ป": "สเตป 2 / s เต็ป 1 / สเต็บ 1 / สเต็ 1", "ถัดไป": "ถัดปัย 1 / ทัดไป 2 / ถัดใป 1", "ต่อไป": "ตอไป 2 / ต่อใป 1 / ด้อไป 1",
    "ต่อมา": "ตอมา 2 / ต่อม่า 1", "แล้วก็": "แล้วกอ 1 / แล้วก้อ 1 / แลวก็ 2", "อัน": "อัล 1 / อั้น 1",
    "บุลเล็ต": "บุญเล็ด 34 / บูลเล็ด 8 / บุญเล็ต 6 / บูลเล็ต 4 / บุญเล็ 2 / บุลเล็ด 4 / บัลเล็ด 2 / บุเล็ด 2 / บุญเลิศ 2 / บลิก 1 / บาลลิก 1",
    "บุลเล็ตพอยต์": "บะลลิพ้น 3 / บะรลิพ้น 1 / บรรลิพ้น 1 / บุญเล็ดพอย 3 / บุลเล็ดพ้อย 2 / บูลเล็ดพ้อยท์ 2 / บุญเล็ดพ่อย 1 / บะลิพอย 1",
    "bullet": "บัลลิ 4 / บาลลิก 2 / บลิก 1 / b ุ llet 1 / บุล let 1 / บูลเล็ด 2 / บุลเล็ด 2 / bul เล็ด 1 / bulet 1",
    "bullet point": "บะลลิพ้น 3 / บัลลิพอย 1 / bullet พ้อย 2 / บุลเล็ดพอย 1 / บลิพอยท์ 1",
    "dash": "แดช 2 / แดด 2 / แดส 2 / แด a 1 / das 2 / แดซ 1", "แดช": "แดด 4 / แดส 4 / แดท 1 / แด a 1 / แดซ 1",
    "ดอกจัน": "ดอกจันทร์ 30 / ดอกจัง 2 / ดอกจัล 1 / ดอกจันท์ 2 / ด๊อกจัน 1", "ขีด": "คีด 2 / ขิด 2 / ขี้ด 1 / กีด 1 / ขีต 1 / ฮีด 1 / ศิร .5 / ศุดร .5",
    "จุด": "จุ้ด 1 / จุต 1 / จุ 1 / สุด 1 / จุก 1", "ติ๊ก": "ติก 4 / ตี๊ก 1 / ดิก 1", "ลบ": "รบ 2 / ลป 1", "บวก": "บัวก 1 / บวบ 1", "ดาว": "ด้าว 1 / ดาวว 1",
}.items()}
OFTEN_MISHEARD = {"บุลเล็ต", "บุลเล็ตพอยต์", "bullet", "bullet point", "dash", "แดช", "ดอกจัน"}

# Out of a thousand of each character: how many Poopey drops, and how many it writes as something else.
DROPPED = {
    "้": 36.6, "่": 21.4, "์": 147, "ห": 25.2, "ั": 12.4, "็": 41.7, "ร": 9.4, "ต": 15.5, "อ": 3.4, "๊": 190, "น": 3.6, "ส": 4.2,
    "ะ": 11, "พ": 19.2, "ด": 5, "ก": 3.3, "ว": 5.6, "ซ": 40.2, "ป": 8, "เ": 3.3, "ค": 6.4, "ล": 3.8, "บ": 3.4, "๋": 75.8, "ม": 1.6,
    "ท": 2.6, "ช": 5.9, "ถ": 7.5, "ิ": 3.2, "า": .8, "ศ": 44, "โ": 7, "ู": 4, "ผ": 10}
SWAPPED = {
    "ต": "ด39ป4บ4ท2ค2ก2พ2", "้": "่12า9", "ล": "ญ24น3ร2", "ก": "ค10บ8ท2พ2อ1ป1ข1ร1", "ำ": "ม55", "ง": "ม7น1", "ส": "ท8ด3ซ3",
    "่": "้5ร5ั2็1", "ถ": "ท40ส10ข5ด5", "ด": "บ7พ2ต2อ1ุ1ป1จ1ก1", "า": "ั3่1", "ป": "พ10ก4ผ4บ3ต2ฟ2", "น": "ณ2อ1ล1ส1",
    "ะ": "ณ8ด6ก6า6ั4จ2ว2เ2", "ข": "ค5ก3", "อ": "ล2ิ1", "ม": "ง3ำ1น1", "ว": "า4ู3", "ซ": "ส25", "จ": "ส8ศ3", "ุ": "ู7",
    "พ": "ผ8ภ8ค6เ4", "ค": "ก4ข4ท2", "ผ": "ค20พ20ถ10", "์": "ร13่6้6บ6ด6", "ท": "ด2า1ค1", "ฟ": "ซ17", "บ": "ด2ก1", "ร": "ล1ั1",
    "ศ": "ส40ร20", "ไ": "ใ3ท2", "็": "โ5้4อ4ร4", "ู": "้6ุ4", "ช": "ด4", "ฉ": "ช39", "ั": "ู1", "ึ": "อ4", "เ": "ส1บ1", "ย": "ิ1", "ใ": "ไ4"}
INSERTED = weighted(
    "ร 60 / ่ 45 / ์ 34 / เ 33 / ท 24 / า 23 / อ 23 / ้ 20 / ห 20 / ั 17 / บ 15 / ิ 12 / ส 11 / ็ 10 / ง 10 / ด 9 / จ 9 / ื 9 / ย 8 / "
    "ล 8 / ึ 8 / ค 7 / ะ 7 / ม 7 / ข 5 / ใ 5 / น 5 / ป 5 / ว 5 / ต 4 / ี 4 / ุ 4 / ช 3 / ก 3 / โ 3")
INSERT_RATE = 7.0
HEARD_AS = {
    "a": "าแเอะ", "b": "บป", "c": "คซก", "d": "ดท", "e": "เีอ", "f": "ฟพ", "g": "กจ", "h": "ฮห", "i": "ิไี", "j": "จ", "k": "คก", "l": "ลอ",
    "m": "มำ", "n": "นอ", "o": "โออ", "p": "พป", "q": "ค", "r": "รอ", "s": "สซศ", "t": "ทต", "u": "ุยูั", "v": "วฟ", "w": "วู", "x": "ก", "y": "ยไ", "z": "ซ"}

ERRORS = {}
for _char in set(DROPPED) | set(SWAPPED):
    _ways = [("", DROPPED.get(_char, 0.0))] + [(m[1], float(m[2])) for m in re.finditer(r"(\D)([\d.]+)", SWAPPED.get(_char, ""))]
    ERRORS[_char] = [w for w, _ in _ways], list(accumulate(p for _, p in _ways))
WORST = max(totals[-1] for _, totals in ERRORS.values()) + INSERT_RATE

MENTION = re.compile(
    r"(?:ข้อ|อย่าง|เรื่อง|ประการ|ประเด็น|ขั้นตอน|ขั้น|อันดับ)\s*(?:ที่\s*)?(?:แรก|สุดท้าย|หนึ่ง|สอง|สาม|สี่|ห้า|หก|\d)|(?:^|\s)\d+\s*[.)]\s*\D")
TELLING = re.compile(r"ข้อ|ขีด|จุด|ดอกจัน|หนึ่ง|สอง|สาม|สี่|ห้า|หก|แรก|สุดท้าย|อย่าง|ลำดับ|ดังนี้|ต่อไป")


# These stand between two words until the text is finished. At a PAUSE the speaker stopped for breath, and the source had a
# space that Poopey does not write.
SEAM, PAUSE = "\u200b", "\u200c"


@lru_cache(200_000)
def seamed(text):
    """The text with a seam between words that have no space between them."""
    return re.sub(rf"{SEAM}? {SEAM}?", " ", SEAM.join(word_tokenize(text, engine="newmm", keep_whitespace=True)))


def glue(text):
    return re.sub(rf"(?<=[{THAI}]) +(?=[{THAI}])", PAUSE, text)


def latin_spaces(text):
    """One space wherever Thai meets Latin letters or digits, as the app writes it."""
    text = re.sub(rf"(?<=[{THAI}])[{SEAM}{PAUSE}]?(?=[A-Za-z0-9])|(?<=[A-Za-z0-9])[{SEAM}{PAUSE}]?(?=[{THAI}])", " ", text)
    return re.sub(rf"[{SEAM}{PAUSE}]? [{SEAM}{PAUSE}]?( [{SEAM}{PAUSE}]?)*", " ", text)


def spoken_form(line):
    """A corpus line as a recognizer would print it, or None when it can't be one."""
    line = re.sub(r"https?://\S+|[#@]\S+", " ", line.strip().strip('"'))
    line = re.sub(r"(.)\1{3,}", r"\1", line).replace("เเ", "แ").replace("ํา", "ำ")
    line = re.sub(rf"([{THAI}]{{2,4}})\s*ๆ", r"\1\1", line) if len(line) < 40 else line.replace("ๆ", "")
    line = re.sub(r"\d{3,}|\d+[.,:]\d+", " ", line)
    line = re.sub(r"\d", lambda m: NUMBERS[int(m[0])], line)
    line = re.sub(rf"[^{THAI}A-Za-z ]+", " ", line).replace("฿", " ")
    line = re.sub(r"\s+", " ", line).strip()
    thai = sum("ก" <= c <= "๎" for c in line)
    return line if 8 <= len(line) <= 220 and thai >= .7 * len(line.replace(" ", "")) else None


class Bank:
    """The written material of one split. One situation, dictation or sentence in ten is held out for validation."""

    def __init__(self, split):
        self.held = split == "valid"
        self.kits, self.spoken, self.near, self.prose = [], [], [], []
        add = {"kits": self._kits, "spoken": self._spoken, "plain": self._plain}
        for path in sorted((HERE / "corpus").glob("*/*.txt")):
            add[path.parent.name]([line.strip() for line in path.read_text(encoding="utf-8").splitlines() if line.strip()])
        for path in fetch(CORPORA).values():
            for raw in path.read_text(encoding="utf-8").splitlines():
                if self.mine(raw) and len(MENTION.findall(raw)) < 2 and (line := spoken_form(raw)):
                    self.prose.append(line)
        self.web, self.dialogues, self.references = [], [], []
        if not self.held:
            for path in sorted((HERE / "corpus/dialogue").glob("*.tsv")):
                for line in path.read_text(encoding="utf-8").splitlines():
                    label, text = line.split("\t")
                    if label == "hard":
                        self.references.append(text)
                    else:
                        self.dialogues.append(self.parse_list(text))
            self.remarks, self.modifiers = [], []
            for path in sorted((HERE / "corpus/phrases").glob("*.tsv")):
                for line in path.read_text(encoding="utf-8").splitlines():
                    kind, phrase = line.split("\t")
                    {"end": self.remarks, "tail": self.modifiers}[kind].append(phrase)
            if not self.remarks or not self.modifiers:
                raise ValueError("Expected both end and tail rows in corpus/phrases")
            self.web = [json.loads(line) for line in (WEB / "lists.jsonl").open(encoding="utf-8")]
            self.prose += (WEB / "talk.txt").read_text(encoding="utf-8").splitlines()
        self.telling = [line for line in self.prose if TELLING.search(line)]

    def mine(self, key):
        return (hashlib.sha256(key.encode()).digest()[0] < 26) == self.held

    def _kits(self, lines):
        for line in lines:
            kind, text = line[0], line[1:].strip()
            if kind == "#":
                kit = {"<": [], "-": [], ">": []}
                if self.mine(text):
                    self.kits.append(kit)
            else:
                kit[kind].append(text)

    def _plain(self, lines):
        self.near += filter(self.mine, lines)

    def _spoken(self, lines):
        self.spoken.extend(self.parse_list(line) for line in filter(self.mine, lines))

    @staticmethod
    def parse_list(line):
        body, _, ending = line.partition("|")
        parts = re.split(r"[\[{]([^\]}]*)[\]}]", body)
        return parts[0].strip(), parts[1::2], [p.strip() for p in parts[2::2]], ending.strip(), "{" in body


class Composer:
    def __init__(self, bank, seed, noise=True):
        self.bank, self.r, self.noise = bank, random.Random(seed), noise

    def pick(self, choice):
        values, totals = choice
        return self.r.choices(values, cum_weights=totals)[0]

    def chance(self, p):
        return self.r.random() < p

    def one(self, values):
        return values[int(self.r.random() * len(values))]

    def kit(self):
        return self.one(self.bank.kits)

    def sentence(self):
        return self.one(self.bank.telling if self.chance(.3) else self.bank.prose)

    # Counting aloud

    def ordinal(self, noun, k, that):
        """ข้อ and 2 make ข้อสอง or ข้อที่สอง."""
        if k > 1:
            return noun + ("ที่" if that and noun not in ("ที่", "เบอร์") else "") + NUMBERS[k]
        r = self.r.random()
        if noun == "เบอร์":
            return "เบอร์หนึ่ง"
        if noun == "":
            return "แรกสุด" if r < .3 else "อันดับแรก" if r < .7 else "ก่อนอื่นเลย" if r < .75 else "อย่างแรก"
        first = {"ข้อ": .48, "อันดับ": .6, "ลำดับ": .6, "ขั้น": .7, "ที่": .5}.get(noun, .82)
        if r < first:
            return noun + ("แรกสุด" if self.chance(.03) else "แรก")
        if r < (.82 if noun == "ข้อ" else first + .06) and noun != "ที่":
            return noun + ("นึง" if self.chance(.04) else "หนึ่ง")
        return noun + ("ที่" if noun != "ที่" else "") + "หนึ่ง"

    def numbers(self, n, nouns=PLAIN_NOUNS):
        """n spoken number markers, each with the small words that only join it to its item."""
        r = self.r
        if r.random() < .012 and n <= 5:
            return self.one(IN_ENGLISH)[:n]
        style, noun = r.random(), self.pick(nouns)
        if style < .34:      # ข้อแรก ข้อสอง ข้อสาม
            bare_first, bare = False, 0.0
        elif style < .60:    # ข้อแรก สอง สาม
            bare_first, bare = False, 1.0
        elif style < .86:    # ข้อแรก สอง ข้อสาม
            bare_first, bare = r.random() < .08, self.one((.3, .5, .7, .85))
        else:                # หนึ่ง สอง สาม
            bare_first, bare = True, 1.0
        that = r.random() < (.48 if noun == "ข้อ" else .28 if noun in ("อันดับ", "ขั้น", "ลำดับ", "สเต็ป") else .88)
        last_word = .10 if bare_first and bare == 1 else .30
        after_all = self.pick(AFTER) if r.random() < .14 else None
        after_some = 0 if r.random() < .55 else .22
        markers = []
        for i in range(n):
            k, last = i + 1, i == n - 1
            this = noun if r.random() > .04 else self.pick(nouns)
            if i == 0:
                core = NUMBERS[1] if bare_first else self.ordinal(noun, 1, that)
                before = self.pick(BEFORE_FIRST)
            else:
                is_bare = r.random() < bare
                before = self.pick(BEFORE_LAST if last else BEFORE_NEXT)
                if last and r.random() < last_word:
                    core = ("" if r.random() < .25 else this) + "สุดท้าย"
                elif r.random() < (.02 if is_bare else .10):
                    core = ("" if r.random() < .2 else this) + self.pick(NEXT)
                    if r.random() < .12:
                        core = "อีก" + (this or "อย่าง") + self.one(("", "", "นึง", "หนึ่ง"))
                elif is_bare:
                    core = NUMBERS[k]
                    before = "" if before == "ส่วน" else before
                else:
                    core = self.ordinal(this, k, that if r.random() < .93 else not that)
            if r.random() < .007 and i:
                core = f"{self.ordinal(this, k + 1, that)} {self.pick(SLIP)} {core}"
            elif r.random() < .006:
                core = f"{core} {core}" if r.random() < .5 else f"{this} {core}"
            markers.append(before + core + (after_all or (self.pick(AFTER) if r.random() < after_some else "")))
        if r.random() < .05:
            spoken = "แรก|" + "|".join(sorted(NUMBERS[1:], key=len, reverse=True))
            markers = [re.sub(spoken, lambda m: str(1 if m[0] == "แรก" else NUMBERS.index(m[0])), m, count=1) for m in markers]
        return markers

    def bullets(self, n):
        word = self.pick(BULLETS)
        words = [word] * n
        if self.noise and word in MISHEARD and self.chance(.62 if word in OFTEN_MISHEARD else .05):
            words = [self.pick(MISHEARD[word])] * n
            if self.chance(.25):
                words = [self.pick(MISHEARD[word]) if self.chance(.6) else w for w in words]
        if self.chance(.07) and word not in ("จุด", "หัวข้อ", "ข้อย่อย", "หัวข้อย่อย"):
            for i in range(n):
                words[i] += "แรก" if i == 0 else self.one(("สุดท้าย", "")) if i == n - 1 else self.one(("ต่อไป", "ถัดไป", "ต่อมา", "ที่" + NUMBERS[i + 1]))
        return [self.one(("แล้วก็", "และ", "อีก", "แล้วก็อีก")) + w if i and self.chance(.035) else w for i, w in enumerate(words)]

    # Lists

    def fill(self, text, n):
        if "{n}" in text:
            r = self.r.random()
            text = text.replace("{n}", "สองสาม" if r < .03 and n in (2, 3) else "หลาย" if r < .05 else NUMBERS[n])
        if "{k}" in text:
            text = text.replace("{k}", ("ที่" if self.chance(.3) else "") + NUMBERS[1 + int(self.r.random() * n)])
        return text

    def opening(self, kit, n, needed):
        r = self.r.random()
        if not needed and r < .24:
            return self.pick(HELLO) if self.chance(.08) else ""
        text = self.one(kit["<"]) if needed or r < .88 else self.pick(HEADINGS) if r < .95 else self.one(self.kit()["<"])
        if len(text) < 70 and self.chance(.20) and not re.search(r"ดังนี้|ตามนี้|คือ$|\{n\}", text):
            text += " " + self.pick(TAILS)
        if self.chance(.10):
            r = self.r.random()
            lead = self.pick(HELLO) if r < .4 else self.sentence() if r < .75 else self.one(self.kit()["<" if r < .85 else ">"])
            text = lead + " " + text
        return self.fill(text, n)

    def ending(self, kit, n):
        r = self.r.random()
        text = self.one(kit[">"]) if r < .72 else self.pick(ENDINGS) if r < .86 else self.one(self.kit()[">"]) if r < .96 else self.sentence()
        if self.chance(.14):
            text += " " + (self.pick(ENDINGS) if self.chance(.4) else self.one(kit[">"]))
        return self.fill(text, n)

    def items(self, kit, n):
        pool = kit["-"]
        n = min(n, len(pool))
        start = int(self.r.random() * (len(pool) - n + 1))
        items = pool[start:start + n] if self.chance(.75) else self.r.sample(pool, n)
        if self.chance(.12):
            share = 1 if self.chance(.5) else .5
            items = [self.sentence() if self.chance(share) else item for item in items]
        return [self.vary(item, i == n - 1) for i, item in enumerate(items)]

    def vary(self, item, last):
        r = self.r.random()
        if r < .05:
            return f"{self.pick(FILLERS)} {item}"
        if r < .09 and len(item) < 30:
            return item + NUMBERS[1 + int(self.r.random() * 10)] + (self.one(COUNTERS) if self.chance(.85) else "")
        if r < .115 and not last:
            return item + " " + (self.one(self.kit()["-"]) if self.chance(.5) else self.sentence())
        if r < .125:
            return item + " " + self.phone()
        return item

    def phone(self):
        k = self.one((3, 4, 4, 6, 9, 10, 10))
        return self.pick(PHONE_LEADS) + " " + "".join(self.one(("", "", "", " ")) + NUMBERS[int(self.r.random() * 10)] for _ in range(k))

    def list_from_kit(self):
        kit = self.kit()
        items = self.items(kit, self.r.choices(range(2, 11), (20, 32, 20, 11, 7, 4, 3, 2, 1))[0])
        n = len(items)
        bullet = self.chance(.20)
        things = not bullet and self.chance(.06)
        markers = self.bullets(n) if bullet else self.numbers(n, THING_NOUNS if things else PLAIN_NOUNS)
        return self.opening(kit, n, things), markers, items, self.ending(kit, n) if self.chance(.48) else "", bullet

    def list_from_dictation(self):
        opening, markers, items, ending, bullet = self.one(self.bank.spoken)
        if self.chance(.65):
            if self.chance(.6):  # some of the items, or another order, put the ending after other words
                chosen = self.r.sample(range(len(items)), self.r.randrange(2, len(items) + 1))
                items = [items[i] for i in (chosen if self.chance(.5) else sorted(chosen))]
            bullet = self.chance(.20)
            markers = self.bullets(len(items)) if bullet else self.numbers(len(items))
        if self.chance(.10):
            opening = ""
        if self.chance(.25):
            another = self.one(self.bank.spoken)[3] or self.ending(self.kit(), len(items))
            ending = "" if ending and self.chance(.4) else another
        return opening, markers, items, ending, bullet

    def vary_boundary(self, opening, markers, items, ending, bullet):
        """A modifier stays with its item. A follow-up may run for several clauses."""
        items = list(items)
        if self.chance(.32):
            at = -1 if self.chance(.65) else self.r.randrange(len(items) - 1)
            items[at] += " " + self.one(self.bank.modifiers)
        draw = self.r.random()
        if draw < .22:
            ending = self.one(self.bank.remarks)
        elif draw < .32:
            ending = self.one(self.bank.prose)
        elif draw < .43:
            ending = ""
        if ending and self.chance(.38):
            ending += " " + (self.one(self.bank.remarks) if self.chance(.55) else self.one(self.bank.prose))
        return opening, markers, items, ending, bullet

    def list_from_web(self):
        opening, items, ending = self.one(self.bank.web)
        items = items[-self.r.randrange(2, 8):]
        bullet = self.chance(.20)
        markers = self.bullets(len(items)) if bullet else self.numbers(len(items))
        return opening if self.chance(.7) else "", markers, items, ending if self.chance(.7) else "", bullet

    # Text that has to stay as it is

    def near(self):
        text = self.one(self.bank.near)
        if self.chance(.12):
            text = (self.sentence() if self.chance(.5) else self.one(self.kit()["<"]).replace("{n}", "หลาย")) + " " + text
        if self.chance(.12):
            text += " " + (self.sentence() if self.chance(.4) else self.one(self.kit()[">"]))
        return text

    def talk(self):
        return " ".join(self.sentence() for _ in range(self.r.choices((1, 2, 3, 5), (55, 28, 12, 5))[0]))

    def kit_talk(self):
        kit, r = self.kit(), self.r.random()
        if r < .25:
            parts = [self.one(kit["<"]), self.one(kit[">"])]
        elif r < .40:
            parts = self.r.sample(kit[">"], 1 + int(self.r.random() * 3))
        elif r < .55:
            parts = [self.one(kit["-"])]
        elif r < .65:
            parts = [self.one(kit["<"])]
        else:
            items, join = self.items(kit, 2 + int(self.r.random() * 4)), self.pick(JOINS)
            text = items[0]
            for item in items[1:]:
                text += " " + (join if self.chance(.5) else self.pick(JOINS)) + item
            parts = [self.one(kit["<"]) if self.chance(.5) else "", text, self.one(kit[">"]) if self.chance(.3) else ""]
        return self.fill(" ".join(p for p in parts if p), 2 + int(self.r.random() * 4))

    def story(self):
        """วันแรกฝนตก วันที่สองแดดออก: the noun says what is numbered, and nothing announced a list."""
        noun, kit, own = self.one(STORY_NOUNS), self.kit(), self.chance(.5)
        n = self.r.choices((2, 3, 4), (55, 37, 8))[0]
        text = self.sentence() if self.chance(.2) else ""
        for i in range(n):
            if i == 0:
                mark = noun + self.one(("แรก", "แรก", "แรก", "หนึ่ง", "ที่หนึ่ง"))
            elif i == n - 1 and self.chance(.25):
                mark = noun + "สุดท้าย"
            else:
                mark = noun + self.one(("", "ที่", "ที่")) + NUMBERS[i + 1]
            what = self.one(VERDICTS) if self.chance(.3) else self.one(kit["-"]) if own else self.sentence()
            text += " " + (self.pick(STORY_JOINS) if i else "") + mark + ("ก็" if self.chance(.12) else "") + what
        return text

    def verdicts(self):
        """ข้อแรกผ่าน ข้อสองยังไม่ผ่าน: a report on something that is already numbered."""
        start = 1 if self.chance(.8) else 2 + int(self.r.random() * 5)
        noun = self.pick(PLAIN_NOUNS) if self.chance(.35) else "ข้อ"
        bare, that = self.chance(.15), self.chance(.35)
        text = self.one(VERDICT_LEADS)
        for i in range(self.r.choices((2, 3, 4), (55, 37, 8))[0]):
            mark = NUMBERS[start + i] if bare else self.ordinal(noun, start + i, that)
            text += " " + (self.pick(VERDICT_JOINS) if i else "") + mark + self.one(VERDICTS)
        return text + " " + self.pick(VERDICT_TAILS)

    def lone_marker(self):
        opening, markers, items, ending, _ = self.list_from_kit()
        return " ".join((opening, self.one((markers[0], markers[0], markers[-1])), self.one(items), ending))

    def broken_count(self):
        """A count that skips a number or starts late, where numbering the items would print something false."""
        kit = self.kit()
        items = self.items(kit, 2 + int(self.r.random() * 3))
        n, noun, that = len(items), self.one(("ข้อ", "ข้อ", "ข้อ", "อย่าง", "เรื่อง", "ขั้นตอน", "ประเด็น")), self.chance(.5)
        if self.chance(.5):
            hole = 1 + int(self.r.random() * (n - 1))
            order = [i + 1 + (i >= hole) for i in range(n)]
        else:
            first = 2 + int(self.r.random() * 4)
            order = [first + i for i in range(n)]
        text = self.one(kit["<"]).replace("{n}", "หลาย") if self.chance(.4) else ""
        for i, (k, item) in enumerate(zip(order, items)):
            text += " " + (NUMBERS[k] if i and self.chance(.25) else self.ordinal(noun, k, that)) + item
        return text + (" " + self.one(kit[">"]) if self.chance(.3) else "")

    def figures(self):
        r = self.r.random()
        if r < .35:
            return f"{self.one(self.kit()['>'])} {self.phone()}"
        if r < .5:
            k = 3 + int(self.r.random() * 8)
            return self.one(("นับ", "ลูกนับ", "ท่อง", "", "เสียงนับ")) + "".join(NUMBERS[1:k + 1]) + self.one(("", "แล้ววิ่งเลย", "พร้อมกันนะ", "ได้แล้ว", "ยังไม่คล่อง"))
        return " ".join(f"{self.one(self.kit()['-'])}{NUMBERS[1 + int(self.r.random() * 10)]}{self.one(COUNTERS)}" for _ in range(2 + int(self.r.random() * 3)))

    PLAIN = weighted("near 32 / talk 28 / kit_talk 13 / verdicts 8 / story 7 / broken_count 5 / lone_marker 4 / figures 3")

    # One example

    def as_written(self):
        """Every dictation and every near miss of the bank once, with the markers its writer chose."""
        for opening, markers, items, ending, bullet in self.bank.spoken:
            yield self.write(self.pieces(opening, markers, items, ending, bullet))
        for text in self.bank.near:
            yield self.write([(text, OUT)])

    @staticmethod
    def pieces(opening, markers, items, ending, bullet):
        marked = [piece for marker, item in zip(markers, items) for piece in ((marker, BULLET if bullet else NUMBER), (item, ITEM))]
        return [(opening, OUT), *marked, (ending, ENDING)]

    def dialogue(self):
        """Vary the spoken cues while keeping the final item and its own follow-up together."""
        opening, markers, items, ending, bullet = self.one(self.bank.dialogues)
        if self.chance(.50):
            bullet = self.chance(.20)
            markers = self.bullets(len(items)) if bullet else self.numbers(len(items))
        if ending and self.chance(.25):
            ending = ""
        return self.pieces(opening, markers, items, ending, bullet)

    def example(self, kind=None):
        """Text, tags and word starts (2 after a pause). `kind` is "list", a name in PLAIN, or None for the training mix."""
        while True:
            if kind is None and self.bank.dialogues and self.chance(.09):
                pieces = conversation.scenario(self)
            elif kind is None and self.bank.dialogues and self.chance(.18):
                pieces = self.dialogue()
            elif kind is None and self.bank.references and self.chance(.06):
                pieces = [(self.one(self.bank.references), OUT)]
            elif kind == "list" or kind is None and self.chance(.56):
                source = self.list_from_web if self.bank.web and self.chance(.25) else self.list_from_dictation if self.chance(.45) else self.list_from_kit
                row = source()
                if not self.bank.held and self.chance(.7):
                    row = self.vary_boundary(*row)
                pieces = self.pieces(*row)
            else:
                pieces = [(getattr(self, kind or self.pick(self.PLAIN))(), OUT)]
            text, tags, words = self.write(pieces)
            if text and len(text) <= 1400:
                return text, tags, words

    def write(self, pieces):
        """Print the pieces the way Poopey would: mostly without spaces between words, and with its mistakes."""
        r = self.r
        glued, draw = r.random() < .86, r.random()
        scale = 0.0 if not self.noise or draw < .30 else r.uniform(.4, 1.5) if draw < .94 else r.uniform(1.5, 2.6)
        text, tags, words = "", [], []
        for piece, role in pieces:
            piece, marker = piece.strip(), role in (NUMBER, BULLET)
            if not piece and role in (OUT, ENDING):
                continue
            if role == NUMBER and self.noise and r.random() < .045:
                piece = self.mishear(piece)
            piece = seamed(piece)
            if scale and re.search("[A-Za-z]", piece):
                piece = self.garble(piece, scale)
            if glued:
                piece = glue(piece)
            if scale:
                piece = self.misspell(piece, scale * .3 if marker else scale)
            piece = latin_spaces(piece).lstrip(" " + SEAM + PAUSE + HANGING).rstrip(" " + SEAM + PAUSE)
            if not piece:
                return None, None, None
            if text:
                thai = "ก" <= text[-1] <= "๎" and "ก" <= piece[0] <= "๎"
                if not thai or not glued and r.random() < (.75 if marker else .5 if role == ITEM else .85):
                    text += " "
                    tags.append(inside(tags[-1]))
                    words.append(1)
            begins = 2
            for part in re.split(f"([{SEAM}{PAUSE}]+)", piece):
                if part[0] in SEAM + PAUSE:
                    begins = 2 if PAUSE in part else 1
                else:
                    text += part
                    words += [begins] + [int(part[i - 1] == " ") for i in range(1, len(part))]
            tags += [role] + [inside(role)] * (len(text) - len(tags) - 1)
        return self.cut(text, tags, words) if glued and self.noise else (text, tags, words)

    def mishear(self, marker):
        found = [word for word in MISHEARD if word in marker]
        if not found:
            return marker
        word = self.one(found)
        return marker.replace(word, self.pick(MISHEARD[word]), 1)

    def garble(self, text, scale):
        def word(m):
            if self.r.random() > .55 * min(scale, 1.4):
                return m[0]
            out = ""
            for c in m[0].lower():
                r = self.r.random()
                out += c if r < .72 else self.one(HEARD_AS[c]) if r < .86 else "" if r < .93 else c + self.one("เาัร์ิีอ")
            return out
        return re.sub(r"[A-Za-z]+", word, text)

    def misspell(self, text, scale):
        r = self.r
        expected = len(text) * WORST * scale / 1000
        chars = list(text)
        for _ in range(int(expected) + (r.random() < expected % 1)):
            at = int(r.random() * len(chars))
            c, draw = chars[at], r.random() * WORST
            if len(c) != 1 or not "ก" <= c <= "๎":
                continue
            if draw < INSERT_RATE:
                chars[at] = self.pick(INSERTED) + c if r.random() < .5 else c + self.pick(INSERTED)
                continue
            for value, total in zip(*ERRORS.get(c, ((), ()))):
                if draw - INSERT_RATE < total:
                    chars[at] = value
                    break
        return "".join(chars)

    def cut(self, text, tags, words):
        """Poopey reads at most thirty seconds at a time, and a space joins the readings."""
        at, pieces, kept, starts = 0, [], [], []
        while True:
            stop = at + int(self.r.uniform(150, 420))
            if stop >= len(text) - 10:
                return "".join(pieces) + text[at:], kept + tags[at:], starts + words[at:]
            pieces.append(text[at:stop])
            kept += tags[at:stop]
            starts += words[at:stop]
            if text[stop] != " " and text[stop - 1] != " ":
                pieces.append(" ")
                kept.append(inside(tags[stop - 1]))
                starts.append(1)
            at = stop


def annotate(text, tags):
    """The same marks as the corpus: [number] {bullet} and | before the ending."""
    out, close = "", ""
    for c, tag in zip(text, tags):
        if close and tag not in (NUMBER_IN, BULLET_IN):
            out, close = out + close, ""
        if tag in (NUMBER, BULLET):
            out, close = (out + "[", "]") if tag == NUMBER else (out + "{", "}")
        out += "|" + c if tag == ENDING else c
    return out + close


if __name__ == "__main__":
    bank = Bank(sys.argv[2] if len(sys.argv) > 2 else "train")
    composer = Composer(bank, seed=int(sys.argv[3]) if len(sys.argv) > 3 else 0)
    print(f"{len(bank.kits)} situations, {len(bank.spoken)} dictations, {len(bank.near)} near misses, {len(bank.prose)} sentences", file=sys.stderr)
    for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 40):
        print(annotate(*composer.example()[:2]))
