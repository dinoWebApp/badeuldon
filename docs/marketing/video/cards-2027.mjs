// 원천징수 2.2% 시행 카드뉴스 7장 렌더러 (2026-12-28).
// 사용법: cd docs/marketing/video && node cards-2027.mjs
// 출력: public/sns/card-03-01.png ~ card-03-07.png (1080×1350 — 기존 시리즈와 같은 규격)
// 문구·검수: docs/marketing/withholding-2027-content-01.md (팩트는 네이버 ③·계산기와 같은 출처)
import { chromium } from 'playwright';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const OUT = resolve(here, '../../../public/sns');
const FONT = readFileSync(join(here, 'fonts/PretendardVariable.ttf')).toString('base64');

const C = {
  bg: '#FBF7EF', ink: '#1C1C1A', green: '#1E5B44',
  body: '#44403C', muted: '#78716C', faint: '#E7DFCE',
};

const BASE_CSS = `
@font-face { font-family: 'Pretendard'; src: url(data:font/ttf;base64,${FONT}) format('truetype'); font-weight: 100 900; }
* { margin: 0; padding: 0; box-sizing: border-box; }
body { width: 1080px; height: 1350px; background: ${C.bg}; color: ${C.ink};
  font-family: 'Pretendard'; word-break: keep-all; overflow: hidden; }
.card { position: relative; width: 1080px; height: 1350px; padding: 0 96px; }
.badge { display: inline-block; border: 3px solid ${C.green}; color: ${C.green};
  font-size: 30px; font-weight: 600; padding: 14px 34px; border-radius: 999px; letter-spacing: 2px; }
.footer { position: absolute; left: 96px; bottom: 96px; }
.footer .name { font-size: 44px; font-weight: 800; color: ${C.green}; }
.footer .url { font-size: 28px; font-weight: 500; color: ${C.muted}; margin-top: 8px; }
.page { position: absolute; right: 96px; bottom: 100px; font-size: 32px; color: ${C.muted}; font-weight: 500; }
.check { position: absolute; right: 96px; bottom: 96px; width: 160px; height: 160px; border-radius: 50%;
  background: ${C.faint}; display: flex; align-items: center; justify-content: center;
  font-size: 64px; color: ${C.green}; font-weight: 800; }
`;

const badge = (t, onDark = false) =>
  `<div class="badge" style="${onDark ? `border-color:#FBF7EF;color:#FBF7EF;` : ''}">${t}</div>`;
const footer = (onDark = false) => `
<div class="footer"><div class="name" style="${onDark ? 'color:#FBF7EF;' : ''}">받을돈</div>
<div class="url" style="${onDark ? 'color:#BFD3CB;' : ''}">badeuldon.kr</div></div>`;
const page = (n) => `<div class="page">${n} / 7</div>`;
const quote = (lines) => `
<div style="border-left:12px solid ${C.green}; padding-left:48px; margin-top:64px;">
${lines.map((l) => `<div style="font-size:48px; font-weight:700; color:${C.green}; line-height:1.62;">${l}</div>`).join('\n')}
</div>`;
const note = (t) => `<div style="margin-top:56px; font-size:31px; font-weight:500; color:${C.muted}; line-height:1.6;">${t}</div>`;

const TITLE = (lines, mt = 300) => `
<div style="margin-top:${mt}px; font-size:88px; font-weight:800; line-height:1.28; letter-spacing:-1px;">
${lines.join('<br>')}</div>`;

// 1장 — 표지
const card1 = `
<div class="card">
  <div style="padding-top:96px;">${badge('원천징수 세율 인하')}</div>
  <div style="margin-top:250px; font-size:96px; font-weight:800; line-height:1.3; letter-spacing:-1px;">
    1월 1일부터,<br><span style="color:${C.green};">원천징수 2.2%</span>
  </div>
  <div style="margin-top:64px; font-size:44px; font-weight:500; color:${C.body}; line-height:1.6;">
    프리랜서 사업소득의 원천징수가<br>3.3%에서 2.2%로 내려갑니다.
  </div>
  <div style="margin-top:72px; display:flex; gap:24px; align-items:center;">
    <span style="background:${C.faint}; color:${C.muted}; font-size:40px; font-weight:700; padding:20px 44px; border-radius:18px;">3.3%</span>
    <span style="font-size:40px; color:${C.muted};">→</span>
    <span style="background:${C.green}; color:#FBF7EF; font-size:40px; font-weight:700; padding:20px 44px; border-radius:18px;">2.2%</span>
  </div>
  ${footer()}<div class="check">✓</div>
</div>`;

// 2장 — 무엇이 바뀌나요
const card2 = `
<div class="card">
  <div style="padding-top:96px;">${badge('원천징수 세율 인하')}</div>
  ${TITLE(['무엇이 바뀌나요'])}
  ${quote([
    '소득세 3% → <b>2%</b>',
    '지방소득세 0.3% → <b>0.2%</b>',
    '합계 3.3% → <b>2.2%</b>',
  ])}
  ${note('2026년 세제개편안 소득세법 개정안 · 2026. 12. 2. 국회 의결')}
  ${footer()}${page(2)}
</div>`;

// 3장 — 얼마나 달라지나요 (행 3개)
const row = (label, value, last = false) => `
<div style="background:${C.faint}; border-radius:20px; padding:26px 40px; ${last ? '' : 'margin-bottom:20px;'}">
  <div style="display:flex; justify-content:space-between; align-items:baseline;">
    <span style="font-size:33px; font-weight:600; color:${C.body};">${label}</span>
    <span style="font-size:37px; font-weight:800; color:${C.ink};">${value}</span>
  </div>
</div>`;
const card3 = `
<div class="card">
  <div style="padding-top:96px;">${badge('원천징수 세율 인하')}</div>
  ${TITLE(['얼마나 달라지나요'], 180)}
  <div style="margin-top:20px; font-size:33px; font-weight:500; color:${C.muted};">공급가액 100만 원 청구 기준</div>
  <div style="margin-top:44px;">
    ${row('청구 총액 (부가세 포함)', '1,100,000원')}
    ${row('원천징수', '33,000원 → <span style="color:' + C.green + ';">22,000원</span>')}
    ${row('실수령액', '1,067,000원 → <span style="color:' + C.green + ';">1,078,000원</span>', true)}
  </div>
  <div style="margin-top:44px; font-size:42px; font-weight:800; color:${C.green};">
    실수령액이 11,000원 늘어납니다.
  </div>
  ${footer()}${page(3)}
</div>`;

// 4장 — 기준은 '지급일'입니다
const card4 = `
<div class="card">
  <div style="padding-top:96px;">${badge('원천징수 세율 인하')}</div>
  ${TITLE(['기준은 ‘지급일’입니다'])}
  ${quote([
    '12월 31일까지 지급된 건 — <b>3.3%</b>',
    '1월 1일부터 지급된 건 — <b>2.2%</b>',
  ])}
  ${note('청구서를 보낸 날이 아니라, 거래처가 실제로 지급한 날 기준입니다.')}
  ${footer()}${page(4)}
</div>`;

// 5장 — 그대로인 소득
const card5 = `
<div class="card">
  <div style="padding-top:96px;">${badge('원천징수 세율 인하')}</div>
  ${TITLE(['그대로인 소득도 있습니다'])}
  ${quote([
    '보험·방문·음료품 배달판매원 — <b>3% 유지</b>',
    '외국인 프로선수 — <b>20% 유지</b>',
  ])}
  ${note('간편장부대상자의 연말정산으로 정산이 끝나는 소득입니다. 내 소득이 어디에 속하는지는 세무사에게 확인해 보세요.')}
  ${footer()}${page(5)}
</div>`;

// 6장 — 받을돈이 수단
const card6 = `
<div class="card">
  <div style="padding-top:96px;">${badge('원천징수 세율 인하')}</div>
  ${TITLE(['청구서마다 계산은', '받을돈이 합니다'], 180)}
  <div style="margin-top:44px; font-size:35px; font-weight:500; color:${C.body}; line-height:1.68;">
    거래처가 몇 곳만 늘어도 매 청구마다 3.3%·2.2%를 가리고 계산해 적는 일은 번거롭고,
    청구 총액에 세율을 곱하는 실수가 나오기 쉽습니다.<br><br>
    <span style="color:${C.ink}; font-weight:700;">받을돈은 프리랜서 청구서에 원천징수를 뗀 실수령액까지 표기하고,
    세율은 지급 시기가 속한 해에 맞게 적용합니다.</span> 만기가 지나면 정중한 리마인더를
    서비스 명의로 대신 보냅니다.
  </div>
  ${footer()}${page(6)}
</div>`;

// 7장 — 마무리 (딥 그린)
const card7 = `
<div class="card" style="background:${C.green}; color:#FBF7EF;">
  <div style="padding-top:96px;">${badge('원천징수 세율 인하', true)}</div>
  <div style="margin-top:270px; font-size:88px; font-weight:800; line-height:1.34; letter-spacing:-1px;">
    1월 청구서부터<br>2.2%로 계산됩니다
  </div>
  <div style="margin-top:64px; font-size:42px; font-weight:500; color:#BFD3CB; line-height:1.6;">
    바뀐 세율로 실수령액을 미리 계산해 보세요.<br>무료 계산기에서 가입 없이 바로 쓸 수 있습니다.
  </div>
  <div style="margin-top:56px; font-size:30px; font-weight:500; color:#BFD3CB;">방법 정리는 받을돈 블로그 · 프로필 링크</div>
  ${footer(true)}
</div>`;

const cards = [card1, card2, card3, card4, card5, card6, card7];

const browser = await chromium.launch({ args: ['--force-color-profile=srgb', '--font-render-hinting=none'] });
const pageObj = await browser.newPage({ viewport: { width: 1080, height: 1350 }, deviceScaleFactor: 1 });
for (let i = 0; i < cards.length; i++) {
  const html = `<!doctype html><html lang="ko"><head><meta charset="utf-8"><style>${BASE_CSS}</style></head><body>${cards[i]}</body></html>`;
  await pageObj.setContent(html, { waitUntil: 'networkidle' });
  await pageObj.evaluate(async () => { await document.fonts.ready; });
  const overflow = await pageObj.evaluate(() => {
    let maxBottom = 0;
    document.querySelectorAll('body *').forEach((el) => {
      if (el.closest('.footer, .page, .check') || ['footer', 'page', 'check'].some((c) => el.classList.contains(c))) return;
      if (el.textContent.trim() && el.children.length === 0) {
        const r = el.getBoundingClientRect();
        if (r.bottom > maxBottom) maxBottom = r.bottom;
      }
    });
    return Math.round(maxBottom);
  });
  if (overflow > 1150) console.log(`  ⚠ 넘침 경고 card-03-0${i + 1}: 내용 하단 ${overflow}px (푸터 상단 1150px)`);
  const out = join(OUT, `card-03-0${i + 1}.png`);
  await pageObj.screenshot({ path: out });
  console.log('렌더:', out);
}
await browser.close();
