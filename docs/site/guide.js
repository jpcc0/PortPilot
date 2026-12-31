const root = document.documentElement;
const mast = document.querySelector('.mast');
const menu = mast.querySelector('.menu');
const narrow = matchMedia('(max-width: 840px)');
function setMenu(open) {
  mast.classList.toggle('open', open);
  menu.setAttribute('aria-expanded', String(open));
}
function setLayout() {
  setMenu(false);
  menu.hidden = !narrow.matches;
}
setLayout();
narrow.addEventListener('change', setLayout);
menu.addEventListener('click', () => {
  const open = !mast.classList.contains('open');
  setMenu(open);
  if (open) mast.querySelector('nav a').focus({ preventScroll: true });
});
document.addEventListener('click', event => {
  if (!mast.contains(event.target) || event.target.closest('a')) setMenu(false);
});
mast.addEventListener('focusout', event => {
  if (event.relatedTarget && !mast.contains(event.relatedTarget)) setMenu(false);
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && mast.classList.contains('open')) {
    setMenu(false);
    menu.focus();
  }
});

// Both examples leave their explanations visible when scripts are disabled.
function setupExample(selector) {
  const buttons = document.querySelectorAll(selector);
  function select(active) {
    for (const button of buttons) {
      button.setAttribute('aria-pressed', String(button === active));
      document.getElementById(button.getAttribute('aria-controls')).hidden = button !== active;
    }
  }
  for (const button of buttons) {
    button.disabled = false;
    button.addEventListener('click', () => select(button));
  }
  select(document.querySelector(selector + '[aria-pressed=true]'));
}
setupExample('[data-scene]');
setupExample('.bolt-ports button');

const portLabels = document.querySelector('#bolt-labels');
function updatePortLabels() {
  for (const name of document.querySelectorAll('.bolt-place')) name.hidden = !portLabels.checked;
  for (const bus of document.querySelectorAll('.bolt-bus')) bus.hidden = portLabels.checked;
}
portLabels.addEventListener('change', updatePortLabels);
portLabels.closest('label').hidden = false;
document.querySelector('.bolt-hint').hidden = false;
updatePortLabels();

// Old guide URLs open their matching feature, with the switcher still in view.
const tabs = [...document.querySelectorAll('.feature-nav a')];
const featureNav = document.querySelector('.feature-nav');
const shortcuts = document.querySelector('.keys-panel');
function showFeature(active) {
  tabs.forEach(link => {
    if (link === active) link.setAttribute('aria-current', 'location');
    else link.removeAttribute('aria-current');
    document.getElementById(link.hash.slice(1)).hidden = link !== active;
  });
}
function resolveSection() {
  const match = tabs.find(item => item.hash === location.hash);
  if (match) {
    showFeature(match);
    featureNav.scrollIntoView({block: 'start', behavior: 'instant'});
  }
  if (location.hash === '#shortcuts') shortcuts.open = true;
}
tabs.forEach(tab => tab.addEventListener('click', event => {
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  if (tab.hash !== location.hash) history.pushState(null, '', tab.hash);
  showFeature(tab);
}));
document.querySelector('a[href="#shortcuts"]').addEventListener('click', () => { shortcuts.open = true; });
showFeature(tabs.find(tab => tab.hash === location.hash) || tabs[0]);
root.classList.add('enhanced');
resolveSection();
window.addEventListener('hashchange', resolveSection);
window.addEventListener('load', () => {
  if (tabs.some(tab => tab.hash === location.hash)) resolveSection();
}, { once: true });

const trackers = ['.mast nav', '.ref-side nav'].map(selector =>
  [...document.querySelectorAll(selector + ' a')].map(link => ({
    link, section: document.getElementById(link.hash.slice(1))
  }))
);
function updateLocation() {
  const atEnd = scrollY + innerHeight >= root.scrollHeight - 2;
  for (const group of trackers) {
    let current;
    for (const {link, section} of group) {
      if (section.getBoundingClientRect().top <= mast.offsetHeight + 44 || atEnd) current = link;
    }
    for (const {link} of group) {
      if (link === current) link.setAttribute('aria-current','location');
      else link.removeAttribute('aria-current');
    }
  }
}
window.addEventListener('scroll', updateLocation, { passive: true });
new ResizeObserver(updateLocation).observe(document.querySelector('main'));
updateLocation();

const scheme = matchMedia('(prefers-color-scheme: dark)');
const themes = document.querySelectorAll('.theme button');
function showTheme(theme) {
  root.dataset.theme = theme;
  root.classList.toggle('system-dark', theme === 'auto' && scheme.matches);
  const dark = theme === 'dark' || (theme === 'auto' && scheme.matches);
  document.querySelector('.switch').src = dark ? 'site/switch-dark.webp' : 'site/switch.webp';
  document.querySelector('meta[name="theme-color"]').content = dark ? '#111316' : '#ffffff';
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
