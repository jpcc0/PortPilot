const root = document.documentElement;
const sidebar = document.querySelector('.sidebar');
const menu = sidebar.querySelector('.menu');
const links = [...sidebar.querySelectorAll('nav a')];
const sections = links.map(link => document.getElementById(link.hash.slice(1)));
const narrow = matchMedia('(max-width: 900px)');

function setMenu(open) {
  sidebar.classList.toggle('open', open);
  menu.setAttribute('aria-expanded', String(open));
}

function setLayout() {
  setMenu(false);
  menu.hidden = !narrow.matches;
}
setLayout();
narrow.addEventListener('change', setLayout);
root.classList.add('enhanced');
menu.addEventListener('click', () => setMenu(!sidebar.classList.contains('open')));
document.addEventListener('click', event => {
  if (!sidebar.contains(event.target) || event.target.closest('a')) setMenu(false);
});
sidebar.addEventListener('focusout', event => {
  if (event.relatedTarget && !sidebar.contains(event.relatedTarget)) setMenu(false);
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && sidebar.classList.contains('open')) {
    setMenu(false);
    menu.focus();
  }
});

// Mark the section at the reading edge, including short sections at the end.
let selected = -1;
function updateLocation() {
  let index = 0;
  const edge = narrow.matches ? 110 : 75;
  sections.forEach((section, i) => {
    if (section.getBoundingClientRect().top <= edge) index = i;
  });
  if (scrollY + innerHeight >= root.scrollHeight - 2) index = sections.length - 1;
  if (selected === index) return;
  selected = index;
  links.forEach((link, i) => {
    if (index === i) link.setAttribute('aria-current', 'location');
    else link.removeAttribute('aria-current');
  });
}
addEventListener('scroll', updateLocation, { passive: true });
new ResizeObserver(updateLocation).observe(document.querySelector('main'));
updateLocation();

const scheme = matchMedia('(prefers-color-scheme: dark)');
const themes = document.querySelectorAll('.theme button');
function showTheme(theme) {
  root.dataset.theme = theme;
  root.classList.toggle('system-dark', theme === 'auto' && scheme.matches);
  themes.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.theme === theme)));
}
let preference = 'auto';
try {
  preference = localStorage.getItem('portpilot-guide-appearance') || preference;
} catch { /* Storage is optional. */ }
showTheme(['light', 'dark'].includes(preference) ? preference : 'auto');
scheme.addEventListener('change', () => showTheme(root.dataset.theme));
for (const button of themes) {
  button.addEventListener('click', () => {
    showTheme(button.dataset.theme);
    try { localStorage.setItem('portpilot-guide-appearance', button.dataset.theme); } catch { /* Session only. */ }
  });
}
document.querySelector('.theme').hidden = false;

const login = document.querySelector('#login');
function updateInstall() {
  document.querySelector('#login-flag').textContent = login.checked ? ' --login' : '';
  document.querySelector('#install-note').textContent = login.checked
    ? 'The command will ask macOS to launch PortPilot at sign-in. You may need to approve it in Login Items.'
    : 'You can turn this on later in Settings.';
  copy.textContent = 'Copy commands';
}
const copy = document.querySelector('.copy');
login.closest('.option').hidden = false;
login.addEventListener('change', updateInstall);
updateInstall();
const commands = document.querySelector('pre code');
copy.hidden = false;
copy.setAttribute('aria-live', 'polite');
let resetCopy;
copy.addEventListener('click', async () => {
  clearTimeout(resetCopy);
  try {
    await navigator.clipboard.writeText(commands.textContent);
    copy.textContent = 'Copied ✓';
  } catch {
    const selection = window.getSelection();
    selection.selectAllChildren(commands);
    copy.textContent = 'Selected · Press ⌘C';
  }
  resetCopy = setTimeout(() => { copy.textContent = 'Copy commands'; }, 3200);
});

const filter = document.querySelector('.filter');
const field = filter.querySelector('input');
const rows = [...document.querySelectorAll('#commands tbody tr')];
function normalize(value) {
  return value.toLowerCase().replace(/command|cmd/g, '⌘').replace(/option|alt/g, '⌥')
    .replace(/control|ctrl/g, '⌃').replace(/-/g, '−').replace(/[+\s]/g, '');
}
const searchIndex = rows.map(row => [...row.cells].map(cell => normalize(cell.textContent)).join(' '));
function filterShortcuts() {
  const terms = field.value.trim().split(/\s+/).map(normalize);
  let count = 0;
  rows.forEach((row, index) => {
    row.hidden = !terms.every(term => searchIndex[index].includes(term));
    if (!row.hidden) count++;
  });
  filter.querySelector('[role=status]').textContent = count ? count + ' of ' + rows.length : 'No matches';
}
filter.hidden = false;
filterShortcuts();
field.addEventListener('input', filterShortcuts);

// Still images stay still. Recordings load only when the reader asks to play one.
const viewer = document.querySelector('dialog');
const preview = viewer.querySelector('.preview');
if (viewer.showModal) {
  for (const link of document.querySelectorAll('.shot, .watch')) {
    link.setAttribute('aria-haspopup', 'dialog');
    link.addEventListener('click', event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      const image = new Image();
      image.alt = link.querySelector('img')?.alt || link.dataset.title;
      viewer.classList.toggle('portrait', link.querySelector('img')?.height > link.querySelector('img')?.width || link.href.endsWith('menu.gif'));
      image.src = link.href;
      preview.replaceChildren(image);
      viewer.querySelector('.original').href = link.href;
      viewer.querySelector('#viewer-title').textContent = link.dataset.title;
      viewer.showModal();
    });
  }
  viewer.querySelector('.close').addEventListener('click', () => viewer.close());
  viewer.addEventListener('click', event => {
    if (event.target === viewer) viewer.close();
  });
  viewer.addEventListener('close', () => preview.replaceChildren());
}
