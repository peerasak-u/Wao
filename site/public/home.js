// The dictation demo: words arrive while "speaking", ✓ sends them to the field, then the next line starts.
(() => {
  const demo = document.querySelector(".kb-demo");
  if (!demo) return;
  const live = demo.querySelector(".live");
  const sent = demo.querySelector(".sent");
  const ok = demo.querySelector(".ok");
  const lines = [
    ["เสาร์นี้", "ไป", "เที่ยว", "ทะเล", "กัน", "ไหม", " ", "เดี๋ยว", "เรา", "จอง", "ที่พัก", "ให้", "เอง"],
    ["ประชุม", "เลื่อน", "เป็น", "บ่าย", "สอง", "โมง", "นะ", "ครับ"],
    ["ขอบคุณ", "มาก", "นะ", " ", "วันนี้", "อาหาร", "อร่อย", "มาก", "เลย"],
  ];
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) return; // the static line already in the markup stays
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  let running = false;

  async function play() {
    running = true;
    for (let n = 0; ; n = (n + 1) % lines.length) {
      live.textContent = "";
      demo.classList.remove("idle");
      await wait(700);
      for (const word of lines[n]) {
        const span = document.createElement("span");
        span.className = "w";
        span.textContent = word;
        live.append(span);
        await wait(word === " " ? 120 : 260 + word.length * 25);
      }
      demo.classList.add("idle");
      await wait(900);
      ok.classList.add("press");
      await wait(180);
      ok.classList.remove("press");
      sent.textContent = live.textContent;
      live.textContent = "";
      await wait(2200);
      sent.textContent = "";
    }
  }

  new IntersectionObserver((entries, io) => {
    if (entries.some((e) => e.isIntersecting) && !running) { io.disconnect(); play(); }
  }, { threshold: 0.4 }).observe(demo);
})();
