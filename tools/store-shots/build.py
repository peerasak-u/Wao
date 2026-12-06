#!/usr/bin/env python3
"""Renders the App Store screenshots (6.9-inch iPhone, 1320x2868) from raw simulator captures.

    python3 tools/store-shots/build.py [out dir, default metadata/screenshots/th]

Each shot is a headline, a line of copy and one capture from raw/. A capture shows either as a whole phone or,
for keyboard scenes, as the lower part of the screen fading in from the top. Text between * * gets the ไม้เอก
stroke as an underline. Needs Google Chrome; writes 01.png, 02.png... in shot order.
"""
import html
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
W, H = 1320, 2868


@dataclass
class Shot:
    headline: tuple[str, ...]
    copy: str
    capture: str
    crop_top: int | None = None  # keyboard scene: show the capture from this pixel row down
    note: str | None = None  # handwritten aside beside the phone


SHOTS = [
    Shot(("แค่พูด", "*เว่า*พิมพ์ให้"), "คำขึ้นสด ๆ ระหว่างพูด แล้วแตะยืนยัน", "dictating.png", crop_top=1350,
         note="ขึ้นทันที\nระหว่างพูด"),
    Shot(("เสียงไม่ออก", "*นอกเครื่อง*"), "ถอดเสียงบน iPhone ทั้งหมด ไม่มีเซิร์ฟเวอร์\nไม่มีบัญชี ใช้ได้แม้ไม่มีเน็ต", "home.png"),
    Shot(("ใช้ได้", "*ทุกแอป*ที่พิมพ์ได้"), "แชท อีเมล โน้ต สลับมาคีย์บอร์ดเว่าแล้วพูดเลย", "inserted.png", crop_top=1350),
    Shot(("ชื่ออังกฤษ", "*สะกดถูก*"), "เพิ่มชื่อบริษัท ชื่อสินค้า ศัพท์งาน\nให้ออกมาเป็นตัวอังกฤษ", "vocabulary.png"),
    Shot(("แป้นพิมพ์ไทย", "*ครบ*ในตัว"), "พิมพ์ได้ปกติพร้อมอีโมจิ\nแม้ไม่เปิดการเข้าถึงแบบเต็ม", "keyboard.png", crop_top=1350),
    Shot(("โมเดลเสียงไทย", "*เลือกได้เอง*"), "4 โมเดลถอดเสียงภาษาไทย ใช้ฟรี\nโหลดครั้งเดียว ใช้ได้ตลอดในเครื่อง", "models.png"),
]

CSS = """
@font-face{font-family:Anuphan;font-weight:400;src:url(%(fonts)s/Anuphan-Regular.ttf)}
@font-face{font-family:Anuphan;font-weight:700;src:url(%(fonts)s/Anuphan-Bold.ttf)}
@font-face{font-family:Itim;src:url(%(fonts)s/Itim-Regular.ttf)}
:root{--paper:#fbfaf6;--ink:#161614;--live:#e2531c}
html,body{margin:0;width:%(w)dpx;height:%(h)dpx;overflow:hidden}
body{background:var(--paper);position:relative;font-family:Anuphan,sans-serif;color:var(--ink)}
body::before{content:"";position:absolute;inset:0;
  background:radial-gradient(circle,rgba(22,22,20,.13) 3.4px,transparent 4.8px) 22px 22px/66px 66px;
  -webkit-mask-image:linear-gradient(180deg,#000 0,rgba(0,0,0,.7) 14%%,transparent 46%%)}
header{position:absolute;top:210px;left:0;right:0;text-align:center}
h1{margin:0;font-weight:700;font-size:132px;line-height:1.24;letter-spacing:-1px}
h1 span{display:block}
em{font-style:normal;position:relative;display:inline-block}
em::after{content:"";position:absolute;left:-4%%;right:-6%%;bottom:-30px;height:34px;background:var(--live);
  -webkit-mask:url(%(stroke)s) center/100%% 100%% no-repeat;transform:rotate(-2.5deg)}
p{margin:72px 0 0;font-size:54px;line-height:1.5;color:rgba(22,22,20,.62);white-space:pre-line}
.phone{position:absolute;box-sizing:border-box;left:50%%;width:1000px;transform:translateX(-50%%);background:#161614;padding:24px;
  border-radius:152px;box-shadow:0 60px 120px rgba(22,22,20,.18),0 0 0 3px rgba(22,22,20,.06)}
.phone img{display:block;width:100%%;border-radius:128px}
.full{top:900px}
.crop{width:1180px;bottom:150px;border-radius:0 0 152px 152px;padding-top:0;
  -webkit-mask-image:linear-gradient(180deg,transparent 0,#000 22%%)}
.crop .view{overflow:hidden;border-radius:0 0 128px 128px}
.crop img{border-radius:0}
.note{position:absolute;font-family:Itim,sans-serif;font-size:62px;line-height:1.2;color:var(--live);
  white-space:pre-line;transform:rotate(-4deg)}
.note img{position:absolute;width:200px;filter:invert(42%%) sepia(87%%) saturate(2400%%) hue-rotate(354deg) brightness(92%%)}
"""


def page(shot: Shot) -> str:
    def line(text: str) -> str:
        parts = text.split("*")
        return "".join(f"<em>{html.escape(p)}</em>" if i % 2 else html.escape(p) for i, p in enumerate(parts))

    capture = (HERE / "raw" / shot.capture).as_uri()
    if shot.crop_top is None:
        phone = f'<div class="phone full"><img src="{capture}"></div>'
    else:
        visible = H - shot.crop_top
        height = round(1132 * visible / W)
        phone = (f'<div class="phone crop"><div class="view" style="height:{height}px">'
                 f'<img style="margin-top:-{round(1132 * shot.crop_top / W)}px" src="{capture}"></div></div>')
    note = ""
    if shot.note:
        arrow = (ROOT / "site/public/ink/arrow.svg").as_uri()
        note = (f'<div class="note" style="left:800px;top:1130px">{html.escape(shot.note)}'
                f'<img src="{arrow}" style="left:-120px;top:215px;transform:rotate(142deg)"></div>')
    css = CSS % dict(fonts=(ROOT / "App/Fonts").as_uri(), stroke=(HERE / "stroke-h.svg").as_uri(), w=W, h=H)
    lines = "".join(f"<span>{line(t)}</span>" for t in shot.headline)
    return (f'<!doctype html><meta charset="utf-8"><style>{css}</style><body>'
            f'<header><h1>{lines}</h1><p>{html.escape(shot.copy)}</p></header>{phone}{note}</body>')


def main() -> None:
    out = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "metadata/screenshots/th").resolve()
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for n, shot in enumerate(SHOTS, 1):
            src = Path(tmp) / f"{n:02d}.html"
            src.write_text(page(shot))
            png = out / f"{n:02d}.png"
            subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files",
                            "--force-device-scale-factor=1", f"--window-size={W},{H}", f"--screenshot={png}", src.as_uri()],
                           check=True, capture_output=True)
            print(png)


if __name__ == "__main__":
    main()
