// The demo notch. Nothing here leaves the page: clips and files live in memory until you close it.
const $ = (id) => document.getElementById(id);
const notch = $('notch'), handle = $('handle'), search = $('search'), list = $('clips');
const icon = (name) => {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
  use.setAttribute('href', `#i-${name}`);
  svg.append(use);
  return svg;
};
const make = (tag, text, cls) => {
  const e = document.createElement(tag);
  if (text != null) e.textContent = text;
  if (cls) e.className = cls;
  return e;
};

// Opening and closing. It starts open and holds until the visitor scrolls, or the pointer comes and goes.
let holding = true, timer;
const isOpen = () => notch.dataset.open === 'true';
function setOpen(open) {
  clearTimeout(timer);
  if (!open && $('panel').contains(document.activeElement)) document.activeElement.blur();
  notch.dataset.open = open;
  handle.setAttribute('aria-expanded', open);
}
function show(name, focus) {
  for (const t of document.querySelectorAll('[role=tab]')) {
    const on = t.dataset.tab === name;
    t.setAttribute('aria-selected', on);
    t.tabIndex = on ? 0 : -1;
    $(`p-${t.dataset.tab}`).classList.toggle('on', on);
    if (on && focus) t.focus();
  }
}
handle.addEventListener('click', () => { setOpen(true); holding = true; document.querySelector('[aria-selected=true]').focus({ preventScroll: true }); });
notch.addEventListener('pointerenter', (e) => {
  if (e.pointerType !== 'mouse') return;
  clearTimeout(timer);
  if (isOpen()) holding = false; else timer = setTimeout(() => { setOpen(true); holding = false; }, 140);
});
notch.addEventListener('pointerleave', (e) => {
  if (e.pointerType !== 'mouse') return;
  clearTimeout(timer);
  if (!holding) timer = setTimeout(() => setOpen(false), 350);
});
let openedAt = 0;
addEventListener('scroll', () => { if (isOpen() && Math.abs(scrollY - openedAt) > 90 && !notch.matches(':hover')) setOpen(false); }, { passive: true });
document.addEventListener('pointerdown', (e) => { if (scrollY > 90 && !notch.contains(e.target) && !e.target.closest('[data-show]')) setOpen(false); });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && isOpen()) { setOpen(false); handle.focus({ preventScroll: true }); } });

const tabs = [...document.querySelectorAll('[role=tab]')];
tabs.forEach((t, i) => {
  t.addEventListener('click', () => show(t.dataset.tab));
  t.addEventListener('keydown', (e) => {
    const step = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (step) { e.preventDefault(); show(tabs[(i + step + tabs.length) % tabs.length].dataset.tab, true); }
  });
});
for (const b of document.querySelectorAll('[data-show]')) {
  b.addEventListener('click', () => { show(b.dataset.show); openedAt = scrollY; holding = true; setOpen(true); });
}

// Clipboard
const clips = [
  { text: '221B Baker Street, London', from: 'Maps', at: Date.now() - 9e7, pinned: true },
  { text: 'Meeting moved to 4 pm on Tuesday.\nCan you bring the revised timeline and the two open questions from last week?', from: 'Notes', at: Date.now() - 12e4 },
  { text: 'https://github.com/RishabhhR/browline', from: 'Safari', at: Date.now() - 6e5 },
  { text: '#DB544A', from: 'Digital Colour Meter', at: Date.now() - 3e6 },
  { text: 'Oat milk, coffee beans, lemons', from: 'Reminders', at: Date.now() - 8e6 },
];
let selected = clips[1];
const ago = (t) => {
  const s = (Date.now() - t) / 1000, f = new Intl.RelativeTimeFormat('en', { numeric: 'auto' });
  return s < 60 ? 'just now' : s < 3600 ? f.format(-Math.round(s / 60), 'minute') : s < 86400 ? f.format(-Math.round(s / 3600), 'hour') : f.format(-Math.round(s / 86400), 'day');
};
function matches() {
  const words = search.value.toLowerCase().split(/\s+/).filter(Boolean);
  const hits = clips.filter((c) => words.every((w) => `${c.text} ${c.from}`.toLowerCase().includes(w)));
  return [...hits.filter((c) => c.pinned), ...hits.filter((c) => !c.pinned)];
}
function draw() {
  const hits = matches();
  if (!hits.includes(selected)) selected = hits.find((c) => !c.pinned) ?? hits[0];
  list.replaceChildren(...hits.map((c) => {
    const li = make('li'), b = make('button', null, c === selected ? 'on' : '');
    if (/^#[0-9a-f]{6}$/i.test(c.text)) { const s = make('i', null, 'swatch'); s.style.background = c.text; b.append(s); }
    else b.append(icon(/^https?:\/\/\S+$/.test(c.text) ? 'link' : 'text'));
    b.append(make('span', c.text));
    if (c.pinned) b.append(icon('pin'), make('span', 'Pinned', 'sr'));
    b.addEventListener('pointerenter', (e) => { if (e.pointerType === 'mouse') choose(c); });
    b.addEventListener('focus', () => choose(c));
    b.addEventListener('click', () => { choose(c); copy(c); });
    li.append(b);
    c.row = b;
    return li;
  }));
  if (!hits.length) list.append(make('li', clips.length ? 'No matches' : 'Copy something to fill this up', 'none'));
  detail();
}
function choose(c) {
  if (c === selected) return;
  selected?.row?.classList.remove('on');
  selected = c;
  c.row.classList.add('on');
  detail();
}
function detail() {
  $('preview').textContent = selected?.text ?? '';
  $('source').textContent = selected?.from ?? '';
  $('when').textContent = selected ? ago(selected.at) : '';
  $('pin').setAttribute('aria-label', selected?.pinned ? 'Unpin' : 'Pin');
  for (const id of ['pin', 'delete', 'copy']) $(id).hidden = !selected;
}
let flash;
function say(text) {
  notch.classList.add('copied');
  $('status').textContent = text;
  clearTimeout(flash);
  flash = setTimeout(() => { notch.classList.remove('copied'); $('status').textContent = 'Demo'; }, 1500);
}
async function copy(c) {
  try { await navigator.clipboard.writeText(c.text); say('Copied'); } catch { say("Your browser blocked copying"); return; }
  clips.splice(clips.indexOf(c), 1);
  clips.unshift(Object.assign(c, { at: Date.now() }));
}
document.addEventListener('copy', () => {
  const field = document.activeElement;
  const text = field === search ? search.value.slice(search.selectionStart, search.selectionEnd) : String(getSelection());
  if (!text.trim()) return;
  const i = clips.findIndex((c) => c.text === text);
  const clip = i >= 0 ? clips.splice(i, 1)[0] : { text, from: 'This page' };
  clip.at = Date.now();
  clips.unshift(clip);
  search.value = '';
  selected = clip;
  draw();
  show('clipboard');
  say('Copied');
});
search.addEventListener('input', () => { selected = null; draw(); });
search.addEventListener('keydown', (e) => {
  const step = { ArrowDown: 1, ArrowUp: -1 }[e.key], hits = matches();
  if (step && hits.length) {
    e.preventDefault();
    const c = hits[Math.min(Math.max(hits.indexOf(selected) + step, 0), hits.length - 1)];
    choose(c);
    list.scrollTop = Math.max(0, c.row.offsetTop - list.offsetTop - 60);
  } else if (e.key === 'Enter' && selected) copy(selected).then(draw);
});
$('pin').addEventListener('click', () => { selected.pinned = !selected.pinned; draw(); });
$('delete').addEventListener('click', () => { clips.splice(clips.indexOf(selected), 1); selected = null; draw(); });
$('copy').addEventListener('click', () => copy(selected).then(draw));

// Today
for (let i = 0; i < 7; i++) {
  const d = new Date();
  d.setDate(d.getDate() + i);
  const day = make('span');
  day.append(make('small', 'SMTWTFS'[d.getDay()]), make('b', d.getDate()));
  $('week').append(day);
}
let playing = true, at = 34;
$('play').addEventListener('click', () => {
  playing = !playing;
  notch.classList.toggle('paused', !playing);
  $('play').setAttribute('aria-label', playing ? 'Pause' : 'Play');
  $('play').replaceChildren(icon(playing ? 'pause' : 'play'));
});
setInterval(() => { if (playing) { at = (at + 0.4) % 100; $('track').style.scale = `${at / 100} 1`; } }, 1000);

// Weather, made up
const cell = (top, value, rain) => {
  const li = make('li', null, rain ? 'rain' : '');
  li.append(make('small', top), icon('weather'), make('span', value));
  return li;
};
const hour = (h) => `${h % 12 || 12} ${h % 24 < 12 ? 'AM' : 'PM'}`;
const nowHour = new Date().getHours();
$('hours').append(...[13, 13, 14, 14, 13, 12, 12, 11].map((t, i) => cell(i ? hour(nowHour + i) : 'Now', `${t}°`, i === 4 || i === 5)));
$('days').append(...[[14, 10], [13, 7], [8, 4], [10, 7], [12, 7], [14, 9]].map(([hi, lo], i) => {
  const d = new Date();
  d.setDate(d.getDate() + i);
  return cell(d.toLocaleDateString('en', { weekday: 'short' }), `${hi}° ${lo}°`, i === 1 || i === 2);
}));

// Shelf: only the names of dropped files are read.
const files = ['Boarding pass.pdf', 'Logo final.svg'];
const drawFiles = () => $('files').replaceChildren(...files.map((f) => { const li = make('li'); li.append(icon('file'), make('span', f)); return li; }));
const hasFiles = (e) => e.dataTransfer?.types.includes('Files');
addEventListener('dragover', (e) => {
  if (!hasFiles(e)) return;
  e.preventDefault();
  if (!notch.classList.contains('dropping')) { notch.classList.add('dropping'); show('shelf'); openedAt = scrollY; holding = true; setOpen(true); }
});
addEventListener('dragleave', (e) => { if (!e.relatedTarget) notch.classList.remove('dropping'); });
addEventListener('drop', (e) => {
  if (!hasFiles(e)) return;
  e.preventDefault();
  notch.classList.remove('dropping');
  files.unshift(...[...e.dataTransfer.files].map((f) => f.name));
  drawFiles();
});

// Focus: a real countdown
let minutes = 25, ends = 0, ticking;
const go = $('go'), dial = $('dial');
const drawDial = () => {
  const left = ends ? Math.max(0, Math.ceil((ends - Date.now()) / 1000)) : minutes * 60;
  dial.textContent = `${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}`;
  dial.style.setProperty('--left', ends ? left / (minutes * 60) : 1);
  if (ends && !left) { stop(); say("Time's up"); }
};
function stop() { clearInterval(ticking); ends = 0; go.textContent = 'Start'; drawDial(); }
go.addEventListener('click', () => {
  if (ends) return stop();
  ends = Date.now() + minutes * 60000;
  go.textContent = 'Stop';
  ticking = setInterval(drawDial, 250);
  drawDial();
});
$('lengths').append(...[5, 15, 25, 45].map((m) => {
  const b = make('button', `${m} min`);
  b.setAttribute('aria-pressed', m === minutes);
  b.addEventListener('click', () => {
    minutes = m;
    for (const x of $('lengths').children) x.setAttribute('aria-pressed', x === b);
    stop();
  });
  return b;
}));

show('clipboard');
draw();
drawFiles();
drawDial();
if (scrollY > 90) setOpen(false);
