// Keep the whole book in the document. Search adds ordinary fragment links.
const sidebar = document.querySelector('#topics');
const query = sidebar.querySelector('input');
const toggle = sidebar.querySelector('button');
const tasks = sidebar.querySelector('#tasks');
const results = sidebar.querySelector('#results');
const list = sidebar.querySelector('.task-list');
const statusLine = sidebar.querySelector('[role=status]');
const compact = matchMedia('(max-width: 900px)');

function normalize(value) {
  return value.toLowerCase().replace(/['’]/g, '').replace(/([mg])b\/s/g, '$1bps')
    .replace(/(\d)\s+([mg]bps)/g, '$1$2').replace(/[^a-z0-9]+/g, ' ').trim();
}

// Index the text of each task and its own aliases, excluding separate subtasks.
const entries = [...document.querySelectorAll('[data-terms]')].map(section => {
  const title = section.querySelector('h2, h3').textContent;
  const words = [...section.children].filter(child => !child.hasAttribute('data-terms'))
    .map(child => child.textContent).join(' ');
  const terms = normalize(section.dataset.terms);
  return { id: section.id, title, terms, text: normalize(words) + ' ' + terms };
});

function render(expanded = false) {
  const term = normalize(query.value);
  const searching = query.value.trim().length > 0;
  toggle.hidden = !compact.matches;
  toggle.setAttribute('aria-expanded', String(expanded));
  list.hidden = compact.matches && !expanded && !searching;
  tasks.hidden = searching;
  results.hidden = !searching;
  results.replaceChildren();
  statusLine.textContent = '';
  if (!searching) return;

  const tokens = term.split(' ');
  const phrase = entries.filter(entry => term && entry.text.includes(term));
  const matches = phrase.length ? phrase : entries.filter(entry =>
    term && tokens.every(word => entry.text.includes(word))
  );
  // A named task takes precedence over a passing mention in another article.
  matches.sort((a, b) => Number(b.terms.includes(term)) - Number(a.terms.includes(term)));
  for (const entry of matches) {
    const link = document.createElement('a');
    link.href = '#' + entry.id;
    link.textContent = entry.title;
    results.append(link);
  }
  statusLine.textContent = matches.length
    ? matches.length + (matches.length === 1 ? ' result' : ' results') + ' · Enter opens the first'
    : 'No matches. Try “SSD”, “no port” or “login”. Clear the search to browse all topics.';
  list.scrollTop = 0;
}

function resetSearch() {
  query.value = '';
  render();
}

query.addEventListener('input', () => render());
toggle.addEventListener('click', () => {
  query.value = '';
  render(toggle.getAttribute('aria-expanded') !== 'true');
});
sidebar.addEventListener('keydown', event => {
  if (event.isComposing || event.altKey || event.ctrlKey || event.metaKey) return;
  if (event.key === 'Escape') {
    event.preventDefault();
    const wasBrowsing = !query.value && compact.matches;
    resetSearch();
    (wasBrowsing ? toggle : query).focus({ preventScroll: true });
    return;
  }
  if (results.hidden || !results.firstChild) return;
  if (event.key === 'Enter' && event.target === query) {
    event.preventDefault();
    results.firstChild.click();
  } else if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
    event.preventDefault();
    const down = event.key === 'ArrowDown';
    if (event.target === query) (down ? results.firstChild : results.lastChild).focus();
    else if (results.contains(event.target)) {
      const next = down ? event.target.nextElementSibling : event.target.previousElementSibling;
      (next || query).focus();
    }
  }
});
sidebar.addEventListener('click', event => {
  if (event.target.closest('a') && !event.metaKey && !event.ctrlKey && !event.shiftKey) resetSearch();
});
sidebar.addEventListener('focusout', event => {
  if (compact.matches && event.relatedTarget && !sidebar.contains(event.relatedTarget)) resetSearch();
});
document.addEventListener('click', event => {
  if (compact.matches && !sidebar.contains(event.target)) resetSearch();
});
compact.addEventListener('change', () => render());
window.addEventListener('hashchange', resetSearch);
sidebar.querySelector('.tools').hidden = false;
document.documentElement.classList.add('enhanced');
render();
