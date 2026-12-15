# Writing text for the spoken list model

Wao turns Thai speech into text on an iPhone. A very small model then reads that text and answers one question. Is the
speaker dictating a list, and if so, where does each item start and where does the list end? The model learns only from
text, so it is as good as the variety written here.

You write what Thai people really say into a phone. Messages to family, coworkers, customers and neighbours, notes to
self, posts in a group chat. Spoken register, not written Thai. Every line must sound like a different person on a
different day. Do not write a script that fills templates. Compose each line yourself.

## Rules for every file

- One entry per line, plain UTF-8. No digits, punctuation, quotes, emoji, ๆ or line numbers. Write numbers the way they
  are said (สองแผง, เก้าโมงครึ่ง, สามพันห้า), and repeat a word instead of ๆ (เร็วเร็ว).
- Put a space where a speaker would pause for breath, and around English words. Never anywhere else. Where the pauses fall
  teaches the model where clauses end, so write them. A line of a hundred characters usually has two to four.
- About one line in eight mixes in English the way Thais do (deploy, PDF, มี feedback จาก QA). Others transliterate
  (ดีพลอย, ไฟล์พีดีเอฟ). Most lines have none.
- Vary the speaker. Age, gender, region, job, mood, politeness. ครับ, ค่ะ, คะ, จ้า, นะ, ล่ะ, อะ, เนอะ, or no particle.
- Vary the opening word. Do not start more than three lines in a file with the same word.
- Never repeat an entry, and avoid entries that differ by one word.

Run `python3 tools/spoken_lists/corpus/check.py <your file>` and fix everything it reports before you finish.

## Kits, in `kits/`

A kit is one situation. The generator picks an opening, a few consecutive items and perhaps an ending, and adds the
spoken markers (ข้อแรก, สอง, ข้อสุดท้าย, ขีด) itself. So never write a marker in a kit.

```text
# เตรียมของไปแคมป์
< ของที่ต้องเอาไปเขาใหญ่รอบนี้
< พี่ฝากเช็กของให้ครบก่อนออกรถหน่อย
< มี{n}อย่างที่ห้ามลืมเด็ดขาด
- เต็นท์สองหลัง
- ถุงนอนของเด็กเด็ก
> เจอกันปั๊มหน้าหมู่บ้านตีห้านะ
> ใครมีเตาแก๊สอยู่แล้วบอกด้วย จะได้ไม่ต้องซื้อ
```

- `#` names the situation. It is not used for training.
- `<` is an opening, 4 per kit. What is said just before the first item. It may be a heading of two words or two full
  sentences of context. Write `{n}` where the speaker says how many things there are, in at most one of the four.
- `-` is an item, 9 to 12 per kit, in an order that makes sense when read in a row. All items in a kit are the same kind
  of thing. Across your kits use all four kinds about equally. Short nouns (นมสด, สายชาร์จ). Commands (โทรคอนเฟิร์มร้าน
  เค้ก). Statements, reasons and complaints (ที่จอดรถไม่พอตั้งแต่เดือนที่แล้ว). Long explanations of two or three clauses, 70 to
  200 characters, the way people ramble.
- `>` is an ending, 5 per kit. A separate thought after the last item. It must not read as a continuation of an item. At
  most one of the five may be a thank you or a "that is all". Use the many other things people say. A deadline, the next
  step, who to call, a total, a worry, a question, an excuse, a plan to meet, a condition that covers the whole list, a
  comment about themselves. From two words to two sentences.

Make the items hard on purpose. Over your whole file, at least a third of the items must contain one of these.

- An amount with its counter, anywhere in the item, including at the very end (ซื้อไข่สามแผง, พิมพ์สีสองชุดขาวดำห้าชุด).
- A bare number with no counter (ขอกาแฟสอง, โต๊ะเบอร์สี่, ขึ้นสายสาม, ดันเต็มสิบ).
- A time, date, price or phone number in words.
- A word that begins like a number (สามารถ, สามี, ห้าง, ห้าม, หกล้ม, เก้าอี้, สี่แยก, สองแถว, แปดริ้ว, สีเทา).
- A name with a number in it (พี่หนึ่ง, น้องสอง, บ้านห้าหลัง).
- A mention of some other numbered thing (แก้ตามข้อสองในสัญญา, ส่งรูปที่สามมาใหม่, อ่านบทแรกให้จบ).
- A first word that often starts an ending (อย่าลืม, ถ้า, เดี๋ยว, ฝาก, ขอบคุณ, รบกวน, ช่วย, เจอกัน, แล้วค่อย).
- A last word that is a particle (ด้วยนะ, ให้หน่อย, ก็ได้, แล้วกัน).

## Not lists, in `plain/`

Each line is one complete message that must stay as it is, even though a careless program might see a list in it. The
generator uses these to teach restraint, so the closer to a list without being one, the better. The file you are asked
for names the groups to cover.

## Whole dictations, in `spoken/`

Each line is one complete dictation that is a list, exactly as someone would say it, with its structure marked. Here you
choose the markers, because people are more inventive than a generator.

- `[...]` goes around the words that announce a numbered item and would vanish once the item is numbered. Include the
  small words that only connect. `[ข้อแรกคือ]`, `[แล้วก็ข้อสอง]`, `[ต่อมา]`, `[สาม]`, `[ส่วนข้อสุดท้ายนะ]`.
- `{...}` goes around a spoken bullet (`{ขีด}`, `{บุลเล็ต}`, `{ดอกจัน}`).
- `|` goes before the ending, if there is one. An ending talks about the whole list, turns to the listener or moves on to
  something else. A clause that only explains, limits or continues the last item stays in the item, even when it starts
  with แล้ว, ถ้า, เดี๋ยว or อย่าลืม.
- Removing the marks must give back exactly what was said.

```text
พี่คะเมื่อกี้ลูกค้าโทรมาค่ะ เขาอยากให้แก้[เรื่องแรก]สีโลโก้มันซีดไป[เรื่องที่สองนะคะ]ขอราคาแบบรวมค่าส่งเลย[อันสุดท้าย]เลื่อนส่งเป็นวันศุกร์|หนูรับปากเขาไปแล้วด้วย
```

A dictation is a list when the speaker walks through things one by one and marks each of them aloud. It is not a list
when someone only talks about numbered things that already exist (ข้อแรกถูก ข้อสองผิด).

## Phrases at the end of a dictation

Each UTF-8 line of `phrases/*.tsv` contains a role, a tab and Thai text.
Use `tail` when the words qualify an item, such as a quantity or a time for that task.
Use `end` when the speaker leaves the list to address the listener or comment on the whole list.
The training generator attaches a tail inside an item and can append several clauses to one ending.
Validation uses the original dictations without this augmentation.

## Connected dictations

The files under `dialogue/` are training data. Each row has a label, one tab and a complete Thai utterance,
normally without spaces between words. Use `explicit` when every item has a noun in the cue, `bare` when
all items use just a number, `mixed` for combinations, and `bullet` for spoken bullet cues.
Use the same brackets and closing bar as in `spoken/`. Label a non-list `hard` and leave it unmarked.

Keep the final item and any remark that follows it in context. For example, in
`[ข้อแรก]หยิบผ้า[สอง]เก็บเก้าอี้ก่อนฝนตก|เสร็จแล้วโทรมานะ`, the deadline qualifies the second item
and the callback is a separate request. The generator can change the cues or omit the closing.
It never swaps in another speaker's ending for these rows.
