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
  const panel = document.getElementById(location.hash.slice(1))?.closest('.feature');
  const match = tabs.find(item => item.hash.slice(1) === panel?.id);
  // A link to Explore (or another section) has no panel in its URL.
  // Remember the visible panel on that entry before switching tabs.
  const saved = tabs.find(item => item.hash === history.state?.feature);
  const active = match || saved || tabs.find(item => item.hasAttribute('aria-current')) || tabs[0];
  showFeature(active);
  if (!match && !saved) history.replaceState({...history.state, feature: active.hash}, '');
  if (match) {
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
root.classList.add('enhanced');
resolveSection();
window.addEventListener('hashchange', resolveSection);
window.addEventListener('pageshow', event => {
  if (event.persisted || !location.hash) return;
  if (tabs.some(tab => tab.hash === location.hash)) {
    resolveSection();
  } else if (performance.getEntriesByType('navigation')[0]?.type === 'reload') {
    // A different open feature can change the page height above a saved link.
    // Re-align the fragment after the browser restores the old scroll offset.
    requestAnimationFrame(() => {
      document.getElementById(location.hash.slice(1))?.scrollIntoView({ behavior: 'instant' });
    });
  }
}, { once: true });

const filter = document.querySelector('.filter');
const field = filter.querySelector('input');
const rows = [...document.querySelectorAll('#commands tbody tr')];
function normalize(value) {
  return value.toLowerCase().replace(/command|cmd/g, '⌘').replace(/option|alt/g, '⌥')
    .replace(/escape/g, 'esc').replace(/enter/g, 'return').replace(/comma/g, ',')
    .replace(/control|ctrl/g, '⌃').replace(/shift/g, '⇧').replace(/-/g, '−').replace(/[+\s]/g, '')
    .replace(/[⌃⌥⇧⌘]+/g, keys => [...'⌃⌥⇧⌘'].filter(key => keys.includes(key)).join(''));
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
