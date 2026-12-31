// Shared by the overview and Help. Neither page needs script to read or link.
const pageRoot = document.documentElement;
const trackers = ['#links', '.ref-side nav', '.task-links'].map(selector =>
  [...document.querySelectorAll(selector + ' a')].map(link => ({
    link, section: document.getElementById(link.hash.slice(1))
  }))
);
function updateLocation() {
  const top = parseFloat(getComputedStyle(pageRoot).scrollPaddingTop);
  const atEnd = scrollY + innerHeight >= pageRoot.scrollHeight - 2;
  for (const group of trackers) {
    let current;
    for (const {link, section} of group) {
      if (section.getBoundingClientRect().top <= top + 48 || atEnd) current = link;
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
  pageRoot.dataset.theme = theme;
  const dark = theme === 'dark' || (theme === 'auto' && scheme.matches);
  const artwork = document.querySelector('.probe source');
  if (artwork) artwork.media = dark ? 'all' : 'not all';
  document.querySelector('meta[name="theme-color"]').content = dark ? '#111316' : '#ffffff';
  themes.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.theme === theme)));
}
let preference = 'auto';
try {
  preference = localStorage.getItem('portpilot-guide-appearance') || preference;
} catch { /* Storage is optional. */ }
showTheme(['light', 'dark'].includes(preference) ? preference : 'auto');
scheme.addEventListener('change', () => showTheme(pageRoot.dataset.theme));
for (const button of themes) {
  button.addEventListener('click', () => {
    showTheme(button.dataset.theme);
    try { localStorage.setItem('portpilot-guide-appearance', button.dataset.theme); } catch { /* Session only. */ }
  });
}
document.querySelector('.theme').hidden = false;

const login = document.querySelector('.option #login');
function updateInstall() {
  document.querySelector('#login-flag').textContent = login.checked ? ' --login' : '';
  document.querySelector('#install-note').textContent = login.checked
    ? 'The command will ask macOS to launch PortPilot at sign-in. You may need to approve it in Login Items.'
    : 'You can turn this on later in Settings.';
  copy.textContent = 'Copy commands';
}
const copy = document.querySelector('.copy');
if (login) {
  login.closest('.option').hidden = false;
  login.addEventListener('change', updateInstall);
  updateInstall();
}
const commands = document.querySelector('.terminal code');
copy.hidden = false;
copy.setAttribute('aria-live', 'polite');
let resetCopy;
copy.addEventListener('click', async () => {
  clearTimeout(resetCopy);
  const text = commands.textContent;
  try {
    await navigator.clipboard.writeText(text);
    if (text !== commands.textContent) return;
    copy.textContent = 'Copied ✓';
  } catch {
    if (text !== commands.textContent) return;
    const selection = window.getSelection();
    selection.selectAllChildren(commands);
    copy.textContent = 'Selected · Press ⌘C';
  }
  resetCopy = setTimeout(() => { copy.textContent = 'Copy commands'; }, 3200);
});

// Still images stay still. Recordings load only when the reader asks to play one.
const viewer = document.querySelector('dialog');
const preview = viewer.querySelector('.preview');
if (viewer.showModal) {
  const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
  reduceMotion.addEventListener('change', () => {
    if (reduceMotion.matches && preview.querySelector('img[src$=".gif"]')) viewer.close();
  });
  for (const link of document.querySelectorAll('.shot, .watch')) {
    link.setAttribute('aria-haspopup', 'dialog');
    link.addEventListener('click', event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      if (reduceMotion.matches && link.matches('.watch')) return;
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
