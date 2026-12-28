// 받을돈 릴스 — 원천징수 2.2% 시행 안내(2027-01-01 시행, 2026. 12. 2. 국회 의결 개정안).
// window.render(t)가 t초의 한 프레임을 그린다. 문장은 네이버 워밍업 ③·계산기·
// docs/marketing/withholding-2027-content-01.md(운영자 검토 문안)에서만 가져왔다(가격 문구 없음 — 정책 §3).
// 2026-12-28 신규 제작 — 한 글 완결 원칙: 영상 하나로 무엇이 얼마나 언제부터 바뀌는지가 보여야 한다.
/* global window, document */

const W = 1080, H = 1920;
const C = {
  bg: '#FBF7EF', ink: '#1C1C1A', green: '#1E5B44', body: '#44403C',
  muted: '#78716C', faint: '#E7DFCE', onDark: '#FBF7EF', onDarkSub: '#BFD3CB',
};
const TL = window.TL || { duration: 20 };
const D = TL;
D.t = 0;

const cv = document.getElementById('c');
const ctx = cv.getContext('2d');
const offCv = document.createElement('canvas');
offCv.width = W; offCv.height = H;
const octx = offCv.getContext('2d');
let g = ctx;

// ---------- math ----------
const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const prog = (t, a, b) => clamp((t - a) / (b - a));
const outCubic = (x) => 1 - Math.pow(1 - x, 3);
const outBack = (x) => { const c1 = 1.4, c3 = c1 + 1; return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2); };
const inOutCubic = (x) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2);
function hexA(hex, a) { const n = parseInt(hex.slice(1), 16); return `rgba(${n >> 16},${(n >> 8) & 255},${n & 255},${a})`; }

function vis(t, a, b, fi = 0.5, fo = 0.4) { return outCubic(prog(t, a, a + fi)) * (1 - prog(t, b - fo, b)); }

// ---------- primitives ----------
function font(size, weight = 500) { return `${weight} ${size}px Pretendard`; }
function line(s, x, y, size, weight, color, slide = 0, alpha = 1) {
  g.save();
  g.globalAlpha = alpha;
  g.font = font(size, weight);
  g.fillStyle = color;
  g.fillText(s, x, y + slide);
  g.restore();
}
function lines(arr, x, y, size, weight, color, lh, slide = 0, alpha = 1, stagger = 0.12, t0 = 0) {
  arr.forEach((s, i) => {
    const a = clamp(outCubic(prog(D.t - (t0 + i * stagger), 0, 0.6)));
    if (a > 0) line(s, x, y + i * lh, size, weight, color, slide * (1 - a), alpha * a);
  });
}
function pill(s, x, y, size, padX = 30, padY = 12, stroke = C.green, color = C.green) {
  g.save();
  g.font = font(size, 600);
  const w = g.measureText(s).width + padX * 2;
  g.strokeStyle = stroke; g.lineWidth = 3;
  const h = size + padY * 2;
  g.beginPath();
  if (g.roundRect) g.roundRect(x, y, w, h, h / 2); else g.rect(x, y, w, h);
  g.stroke();
  g.fillStyle = color; g.fillText(s, x + padX, y + padY + size * 0.92);
  g.restore();
  return w;
}
function chip(s, x, y, size, bg = C.green, fg = C.bg) {
  g.save();
  g.font = font(size, 700);
  const w = g.measureText(s).width + 68;
  g.fillStyle = bg;
  g.beginPath();
  if (g.roundRect) g.roundRect(x, y, w, size + 36, 18); else g.rect(x, y, w, size + 36);
  g.fill();
  g.fillStyle = fg;
  g.fillText(s, x + 34, y + size + 18);
  g.restore();
  return w + 20;
}
// 둥근 카드(목업용) — 흰 바탕·옅은 테두리
function card(x, y, w, h, a) {
  g.save();
  g.globalAlpha = a;
  g.fillStyle = '#FFFFFF';
  g.strokeStyle = hexA(C.green, 0.35); g.lineWidth = 3;
  g.beginPath();
  if (g.roundRect) g.roundRect(x, y, w, h, 24); else g.rect(x, y, w, h);
  g.fill(); g.stroke();
  g.restore();
}
function softCircles(t) {
  const defs = [
    { x: 0.85, y: 0.22, r: 420, a: 0.5, sx: 0.05, sy: 0.04 },
    { x: 0.15, y: 0.78, r: 520, a: 0.4, sx: -0.04, sy: 0.05 },
    { x: 0.55, y: 0.5, r: 300, a: 0.25, sx: 0.03, sy: -0.06 },
  ];
  defs.forEach((d, i) => {
    const x = W * d.x + Math.sin(t * d.sx + i * 2) * 60;
    const y = H * d.y + Math.cos(t * d.sy + i) * 50;
    ctx.fillStyle = hexA(C.faint, d.a);
    ctx.beginPath(); ctx.arc(x, y, d.r, 0, Math.PI * 2); ctx.fill();
  });
}
function progress(t) {
  ctx.fillStyle = hexA(C.green, 0.9);
  ctx.fillRect(0, 0, W * (t / D.duration), 10);
}
function footer(t, onDark = false) {
  const a = clamp(vis(t, 0.3, D.duration - 0.6, 0.6, 0.4));
  line('받을돈', 96, H - 340, 40, 800, onDark ? C.onDark : C.green, 0, a);
  line('badeuldon.kr', 96, H - 292, 26, 500, onDark ? C.onDarkSub : C.muted, 0, a);
}

// ---------- scenes ----------
const X = 96;
const TOP = 400;

// 훅 — 고민 대신 변화를 바로 말한다. 2026-12-28: 첫 프레임부터 완전 표시(썸네일 = 0초 프레임).
function sceneHook(t) {
  g = octx;
  octx.clearRect(0, 0, W, H);
  pill('원천징수 세율 인하', X + 4, 300, 30);
  // 제목은 페이드 없이 첫 프레임부터 고정 표시(썸네일 = 0초 프레임)
  const titleLines = ['1월 1일부터', '원천징수가', '줄어듭니다'];
  titleLines.forEach((s, i) => line(s, X, 560 + i * 132, 96, 800, C.ink));
  g.globalAlpha = 1;
  g.save();
  g.font = font(96, 800);
  const w = g.measureText('원천징수가').width + 40;
  g.fillStyle = hexA(C.green, 0.14);
  g.beginPath();
  if (g.roundRect) g.roundRect(X - 20, 560 + 132 - 96, w, 128, 20); else g.rect(X - 20, 560 + 132 - 96, w, 128);
  g.fill();
  g.restore();
  const arr = ['프리랜서 사업소득 원천징수가', '3.3%에서 2.2%로 내려갑니다.'];
  arr.forEach((s, i) => line(s, X, 1090 + i * 76, 46, 500, C.body, 0, 1));
  const labels = ['3.3% → 2.2%', '지급일 기준'];
  let x = X;
  labels.forEach((s) => { const w = chip(s, x, 1300, 40); x += w + 20; });
  g = ctx;
}

// 공통 단계 장면 — 번호 타일 + 제목 + 본문 + 목업(draw는 콜백)
function sceneStep(num, title, bodyArr, win, mock) {
  const t = D.t;
  const a = clamp(vis(t, win[0], win[1], 0.5, 0.4));
  if (a <= 0) return;
  ctx.save();
  ctx.globalAlpha = a;
  ctx.fillStyle = C.green;
  const ts = 96 * clamp(outCubic(prog(t, win[0] + 0.15, win[0] + 0.6)));
  ctx.beginPath();
  if (ctx.roundRect) ctx.roundRect(X, TOP, ts, ts, 24); else ctx.rect(X, TOP, ts, ts);
  ctx.fill();
  ctx.fillStyle = C.bg;
  ctx.font = font(52, 800);
  ctx.fillText(num, X + (ts - ctx.measureText(num).width) / 2, TOP + ts / 2 + 18);
  ctx.restore();
  lines(title, X, TOP + 220, 80, 800, C.ink, 104, 40 * (1 - clamp(outCubic(prog(t, win[0] + 0.15, win[0] + 0.6)))), a, 0.14, win[0] + 0.25);
  const baseY = TOP + 220 + title.length * 104 + 50;
  lines(bodyArr, X, baseY, 46, 500, C.body, 76, 50 * (1 - clamp(outCubic(prog(t, win[0] + 0.5, win[0] + 1.2)))), a, 0.1, win[0] + 0.5);
  if (mock) mock(t, a);
}

// ① 목업 — 3.3% 칩 → 2.2% 칩
function mockChips(t, a) {
  const inP = clamp(outBack(prog(t, 5.0, 5.9)));
  const y = 1330 + (1 - inP) * 40;
  g.save();
  g.globalAlpha = a * inP;
  g.font = font(44, 700);
  const w1 = g.measureText('3.3%').width + 68;
  const w2 = g.measureText('2.2%').width + 68;
  // 옛 세율 칩
  g.fillStyle = C.faint;
  g.beginPath();
  if (g.roundRect) g.roundRect(X, y, w1, 80, 18); else g.rect(X, y, w1, 80);
  g.fill();
  g.fillStyle = C.muted;
  g.fillText('3.3%', X + 34, y + 58);
  // 화살표
  g.fillText('→', X + w1 + 30, y + 58);
  // 새 세율 칩
  const x2 = X + w1 + 100;
  g.fillStyle = C.green;
  g.beginPath();
  if (g.roundRect) g.roundRect(x2, y, w2, 80, 18); else g.rect(x2, y, w2, 80);
  g.fill();
  g.fillStyle = C.bg;
  g.fillText('2.2%', x2 + 34, y + 58);
  g.restore();
}

// ② 목업 — 실수령액 카드
function mockReceipt(t, a) {
  const inP = clamp(outBack(prog(t, 9.0, 9.9)));
  const y = 1330 + (1 - inP) * 40;
  card(X, y, 700, 190, a * inP);
  g.save();
  g.globalAlpha = a * inP;
  g.fillStyle = C.muted;
  g.font = font(30, 500);
  g.fillText('실수령액 (공급가액 100만 원 기준)', X + 36, y + 56);
  g.fillStyle = C.ink;
  g.font = font(44, 800);
  g.fillText('1,067,000원', X + 36, y + 118);
  g.fillStyle = C.muted;
  g.fillText('→', X + 36 + g.measureText('1,067,000원').width + 26, y + 118);
  g.fillStyle = C.green;
  g.fillText('1,078,000원', X + 36 + g.measureText('1,067,000원').width + 82, y + 118);
  g.fillStyle = C.green;
  g.font = font(32, 700);
  g.fillText('+11,000원', X + 36, y + 164);
  g.restore();
}

// ③ 목업 — 지급 시기별 행 2개
function mockRows(t, a) {
  const inP = clamp(outBack(prog(t, 13.0, 13.9)));
  const y = 1330 + (1 - inP) * 40;
  const row = (yy, label, rate, dark) => {
    g.save();
    g.globalAlpha = a * inP;
    g.fillStyle = dark ? C.green : C.faint;
    g.beginPath();
    if (g.roundRect) g.roundRect(X, yy, 660, 78, 20); else g.rect(X, yy, 660, 78);
    g.fill();
    g.fillStyle = dark ? C.bg : C.muted;
    g.font = font(32, 700);
    g.fillText(label, X + 36, yy + 52);
    g.fillStyle = dark ? C.bg : C.body;
    g.font = font(34, 800);
    g.fillText(rate, X + 660 - 36 - g.measureText(rate).width, yy + 52);
    g.restore();
  };
  row(y, '12월 31일까지 지급', '3.3%', false);
  row(y + 96, '1월 1일부터 지급', '2.2%', true);
}

function sceneEnd(t) {
  const a = clamp(vis(t, 16.5, D.duration, 0.55, 0.5));
  if (a <= 0) return;
  ctx.save();
  ctx.globalAlpha = a;
  ctx.fillStyle = C.green;
  ctx.fillRect(0, 0, W, H);
  ctx.restore();
  const inP = clamp(outCubic(prog(t, 16.8, 17.6)));
  lines(['매 청구마다 계산은', '받을돈이 합니다'], X, 700, 88, 800, C.onDark, 124, 50 * (1 - inP), a, 0.13, 16.8);
  const sa = clamp(outCubic(prog(t, 17.6, 18.3)));
  if (sa > 0) {
    const arr = ['바뀐 세율로 실수령액을', '미리 계산해 보세요.'];
    arr.forEach((s, i) => line(s, X, 1000 + i * 80, 44, 500, C.onDarkSub, 50 * (1 - sa), sa));
  }
  line('무료 계산기 · 프로필 링크', X, 1250, 32, 600, C.onDark, 0, sa);
  line('받을돈', X, H - 380, 46, 800, C.onDark, 0, sa);
  line('badeuldon.kr', X, H - 330, 26, 500, C.onDarkSub, 0, sa);
}

// ---------- render ----------
function drawFrame(tt) {
  D.t = tt;
  ctx.clearRect(0, 0, W, H);
  ctx.fillStyle = C.bg;
  ctx.fillRect(0, 0, W, H);
  softCircles(D.t);
  sceneHook(D.t);
  const hookFade = 1 - clamp(inOutCubic(prog(D.t, 4.05, 4.5)));
  if (hookFade > 0) {
    ctx.save();
    ctx.globalAlpha = hookFade;
    ctx.drawImage(offCv, 0, 0);
    ctx.restore();
  }
  sceneStep('①', ['무엇이 바뀌나요'],
    ['소득세 3% → 2%', '지방소득세 0.3% → 0.2%', '합계 3.3% → 2.2%'], [4.5, 8.5], mockChips);
  sceneStep('②', ['실수령액이 늘어납니다'],
    ['공급가액 100만 원 청구 기준', '원천징수 33,000원 → 22,000원'], [8.5, 12.5], mockReceipt);
  sceneStep('③', ['기준은 지급일입니다'],
    ['청구서를 보낸 날이 아니라', '거래처가 지급한 날 기준입니다.'], [12.5, 16.5], mockRows);
  sceneEnd(D.t);
  if (D.t < 16.5) footer(D.t);
  progress(D.t);
}

window.render = drawFrame;
window.ready = async () => {
  try {
    await document.fonts.load('800 104px Pretendard');
    await document.fonts.load('500 50px Pretendard');
    await document.fonts.ready;
    return true;
  } catch (e) {
    return document.fonts.status === 'loaded';
  }
};
drawFrame(0);
