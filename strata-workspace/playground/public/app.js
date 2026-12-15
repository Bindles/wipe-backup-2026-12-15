/* Ruby + C++ playground front end.
 *
 * Three things working together:
 *   1. Monaco editor (or a plain-textarea fallback) with docs-backed hover + completion.
 *   2. An IRB-style console: line-by-line REPL against a persistent server-side Ruby
 *      process over ActionCable. Without a login it still works, but stateless (each
 *      line is a one-shot run, so locals do not persist).
 *   3. A docs panel that updates in real time as the cursor moves, backed by the
 *      curated dataset the server serves at /api/docs/:lang.
 */
(() => {
  'use strict';

  const LANGS = {
    ruby: { label: 'Ruby', file: 'main.rb', monaco: 'ruby' },
    cpp:  { label: 'C++',  file: 'main.cpp', monaco: 'cpp' }
  };

  const SAMPLES = [
    { lang: 'ruby', title: 'Enumerable + tally (IRB-friendly)', code:
`words = %w[the quick brown fox jumps over the lazy dog the fox]

counts = words.tally.sort_by { |_, n| -n }
counts.each { |word, n| puts format("%-6s %d", word, n) }

puts counts.first&.first          # most frequent word
puts words.select { |w| w.length > 4 }.inspect
puts words.group_by { |w| w.length }.keys.sort.inspect` },

    { lang: 'ruby', title: 'Struct + Comparable', code:
`Point = Struct.new(:x, :y) do
  def distance_to(other)
    Math.hypot(x - other.x, y - other.y)
  end

  def to_s
    "Point(#{x}, #{y})"
  end
end

a = Point.new(0, 0)
b = Point.new(3, 4)

puts a.distance_to(b)             # 5.0
puts [b, a].min.to_s              # Struct is comparable via <=>? no: puts a, then b below
puts a.to_s, b.to_s` },

    { lang: 'ruby', title: 'Block, Proc, memoize', code:
`def memoize
  cache = {}
  ->(n) { cache[n] ||= (n < 2 ? n : self_fib(n)) }
end

def self_fib(n)
  @cache ||= {}
  @cache[n] ||= self_fib(n - 1) + self_fib(n - 2)
end

puts (1..12).map { |i| self_fib(i) }.inspect
puts memoize.call(20) rescue puts 'use the REPL for that one'` },

    { lang: 'cpp', title: 'ranges + views (C++20)', code:
`#include <algorithm>
#include <iostream>
#include <numeric>
#include <ranges>
#include <string>
#include <vector>

int main() {
    std::vector<std::string> words{"the", "quick", "brown", "fox", "jumps", "the", "dog"};

    auto longest = std::ranges::max_element(words, {}, [](const auto& s) { return s.size(); });
    std::cout << "longest: " << *longest << "\\n";

    auto big = words | std::views::filter([](const auto& s) { return s.size() > 3; })
                      | std::views::transform([](const auto& s) { return s.size(); });

    for (auto n : big) std::cout << n << ' ';
    std::cout << "\\nsum: " << std::reduce(big.begin(), big.end(), 0) << "\\n";
}` },

    { lang: 'cpp', title: 'smart pointers + map', code:
`#include <iostream>
#include <map>
#include <memory>
#include <string>

struct Node { std::string name; };

int main() {
    std::map<std::string, std::unique_ptr<Node>> nodes;
    nodes["alpha"] = std::make_unique<Node>(Node{"alpha"});
    nodes["beta"]  = std::make_unique<Node>(Node{"beta"});

    for (const auto& [key, node] : nodes) std::cout << key << " -> " << node->name << "\\n";

    // unique_ptr is move-only: this transfers ownership, leaves source null.
    auto moved = std::move(nodes["alpha"]);
    std::cout << "alpha still in map? " << (nodes["alpha"] ? "yes" : "no") << "\\n";
}` },

    { lang: 'cpp', title: 'iterator invalidation demo', code:
`#include <iostream>
#include <vector>

int main() {
    std::vector<int> v{1, 2, 3, 4, 5};

    for (auto it = v.begin(); it != v.end();) {
        if (*it % 2 == 0) it = v.erase(it);   // erase returns the next valid iterator
        else ++it;
    }

    for (int n : v) std::cout << n << ' ';
    std::cout << "\\n";
    // Note: reserve() or push_back past capacity invalidates every iterator.
}` }
  ];

  const QUICK = {
    ruby: ['self', 'self.class', 'methods.sort.first(12)', 'File.basename(__FILE__)', '$stdout.sync = true', 'exit'],
    cpp:  ['#include <bits/stdc++.h>', 'std::cout << sizeof(int) << "\\n";', 'std::vector<int> v(10); std::iota(v.begin(), v.end(), 0);', 'std::ranges::sort(v);']
  };

  const $ = (sel, root = document) => root.querySelector(sel);
  const el = (tag, cls, text) => {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  };

  const state = {
    lang: 'ruby',
    user: null,
    docs: { ruby: null, cpp: null },
    index: { ruby: new Map(), cpp: new Map() },
    history: { ruby: [], cpp: [] },
    histIdx: -1,
    pending: '',          // accumulated multi-line REPL input
    cmdCounter: 1,
    cable: null,
    editor: null,
    fallback: false,
    mobile: false
  };

  function toast(msg) {
    const t = el('div', 'toast', msg);
    document.body.appendChild(t);
    setTimeout(() => t.remove(), 2600);
  }

  async function api(path, opts = {}) {
    const res = await fetch(path, {
      credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json' },
      ...opts
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
    return data;
  }

  const b64encode = (s) => {
    const bytes = new TextEncoder().encode(s);
    let bin = '';
    for (const b of bytes) bin += String.fromCharCode(b);
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  };
  const b64decode = (s) => {
    const bin = atob(s.replace(/-/g, '+').replace(/_/g, '/'));
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return new TextDecoder().decode(bytes);
  };

  /* ---------------- docs ---------------- */

  function normalizeDoc(e) {
    return {
      symbol: e.symbol,
      scope: e.scope,
      receiver: e.receiver || e.header || '',
      signature: e.signature || '',
      summary: e.summary || '',
      example: e.example || '',
      returns: e.returns || '',
      gotcha: e.gotchas || e.complexity_or_notes || '',
      seeAlso: Array.isArray(e.see_also) ? e.see_also : [],
      link: e.doc_link || ''
    };
  }

  async function loadDocs(lang) {
    if (state.docs[lang]) return state.docs[lang];
    const data = await api(`/api/docs/${lang}`);
    const entries = (data.entries || []).map(normalizeDoc);
    state.docs[lang] = entries;
    const map = new Map();
    for (const e of entries) {
      if (!map.has(e.symbol)) map.set(e.symbol, e);
    }
    state.index[lang] = map;
    return entries;
  }

  function renderDoc(entry, source) {
    const card = $('#doc-card');
    card.textContent = '';

    if (!entry) {
      card.appendChild(el('p', 'doc-empty', source || 'Put the cursor on a method or class name — docs appear here in real time.'));
      $('#docs-official').hidden = true;
      return;
    }

    card.appendChild(el('h3', 'sym', entry.symbol));
    if (entry.signature) card.appendChild(el('div', 'sig', entry.signature));
    const bits = [entry.scope, entry.receiver].filter(Boolean).join(' · ');
    if (bits) card.appendChild(el('div', 'meta', bits));
    card.appendChild(el('p', '', entry.summary));
    if (entry.example) {
      const pre = el('pre', '', entry.example);
      pre.title = 'click to insert into the editor';
      pre.addEventListener('click', () => insertExample(entry.example));
      card.appendChild(pre);
    }
    if (entry.returns) card.appendChild(el('p', '', `returns: ${entry.returns}`));
    if (entry.gotcha) card.appendChild(el('p', 'gotcha', `note: ${entry.gotcha}`));

    if (entry.seeAlso.length) {
      const see = el('div', 'see', 'see also: ');
      entry.seeAlso.forEach((name) => {
        const b = el('button', '', name);
        b.style.cssText = 'background:none;border:0;color:inherit;font:inherit;cursor:pointer;padding:0';
        b.addEventListener('click', () => showDoc(name));
        see.appendChild(b);
      });
      card.appendChild(see);
    }

    const link = $('#docs-official');
    if (entry.link) {
      link.href = entry.link;
      link.hidden = false;
    } else {
      link.hidden = true;
    }
  }

  function showDoc(symbol) {
    const entry = state.index[state.lang].get(symbol);
    if (entry) { renderDoc(entry); return true; }

    // Long tail: not in the curated set, but we can still give a real link.
    const base = state.lang === 'ruby' ? 'https://docs.ruby-lang.org/en/3.3/' : 'https://en.cppreference.com/w/';
    renderDoc(null, `No curated entry for “${symbol}”. Use the official-docs link in the footer.`);
    const link = $('#docs-official');
    link.href = state.lang === 'ruby'
      ? `https://docs.ruby-lang.org/en/3.3/Kernel.html`
      : `https://en.cppreference.com/w/search?query=${encodeURIComponent(symbol)}`;
    link.hidden = false;
    $('#docs-source-note').textContent = base;
    return false;
  }

  function renderSearch(query) {
    const list = $('#docs-list');
    list.textContent = '';
    const q = query.trim().toLowerCase();
    if (!q) return;
    const hits = state.docs[state.lang].filter((e) =>
      e.symbol.toLowerCase().startsWith(q) || e.summary.toLowerCase().includes(q));
    hits.slice(0, 40).forEach((e) => {
      const li = el('li');
      const b = el('button', '', `${e.symbol} — ${e.receiver}`);
      b.addEventListener('click', () => renderDoc(e));
      li.appendChild(b);
      list.appendChild(li);
    });
    if (!hits.length) list.appendChild(el('li', '', 'no match in the curated dataset'));
  }

  function symbolAt(text, offset) {
    // Expand the word under the caret; Ruby method names may end in ? or !.
    let start = offset, end = offset;
    const isWord = (ch) => /[A-Za-z0-9_?!]/.test(ch);
    while (start > 0 && isWord(text[start - 1])) start--;
    while (end < text.length && isWord(text[end])) end++;
    const word = text.slice(start, end);
    return /^[A-Za-z_]/.test(word) ? word : '';
  }

  function updateDocsFromCursor() {
    if (state.fallback) {
      const ta = $('#editor-fallback');
      const sym = symbolAt(ta.value, ta.selectionStart);
      if (sym) showDoc(sym);
      return;
    }
    const pos = state.editor.getPosition();
    if (!pos) return;
    const line = state.editor.getModel().getLineContent(pos.lineNumber);
    const sym = symbolAt(line, pos.column - 1);
    if (sym) showDoc(sym);
  }

  function insertExample(code) {
    if (state.fallback) {
      const ta = $('#editor-fallback');
      ta.value += `\n${code}\n`;
    } else {
      const model = state.editor.getModel();
      const pos = state.editor.getPosition();
      state.editor.executeEdits('doc-example', [{ range: { startLineNumber: pos.lineNumber, startColumn: pos.column, endLineNumber: pos.lineNumber, endColumn: pos.column }, text: `\n${code}` }]);
    }
    toast('example inserted');
  }

  function installMonacoProviders(monaco) {
    for (const lang of Object.keys(LANGS)) {
      const modelLang = LANGS[lang].monaco;

      monaco.languages.registerHoverProvider(modelLang, {
        provideHover: (model, position) => {
          const sym = symbolAt(model.getLineContent(position.lineNumber), position.column - 1);
          const entry = sym && state.index[lang] && state.index[lang].get(sym);
          if (!entry) return null;
          const markdown = [
            `### ${entry.symbol}`,
            entry.signature ? '```text\n' + entry.signature + '\n```' : '',
            entry.summary,
            entry.example ? '```' + modelLang + '\n' + entry.example + '\n```' : '',
            entry.gotcha ? `> ${entry.gotcha}` : '',
            entry.link ? `[official docs](${entry.link})` : ''
          ].filter(Boolean).join('\n\n');
          return { contents: [{ value: markdown }] };
        }
      });

      monaco.languages.registerCompletionItemProvider(modelLang, {
        provideCompletionItems: (model, position) => {
          const word = model.getWordUntilPosition(position);
          const range = {
            startLineNumber: position.lineNumber,
            endLineNumber: position.lineNumber,
            startColumn: word.startColumn,
            endColumn: word.endColumn
          };
          const prefix = word.word.toLowerCase();
          const entries = state.docs[lang] || [];
          const suggestions = entries
            .filter((e) => !prefix || e.symbol.toLowerCase().startsWith(prefix))
            .slice(0, 60)
            .map((e) => ({
              label: e.symbol,
              kind: monaco.languages.CompletionItemKind.Method,
              insertText: e.symbol,
              range,
              detail: `${e.scope} · ${e.receiver}`,
              documentation: e.summary
            }));
          return { suggestions };
        }
      });
    }
  }

  /* ---------------- console ---------------- */

  function line(cls, text, promptLabel) {
    const row = el('div', `line line-${cls}`);
    if (promptLabel) {
      const p = el('span', 'p', promptLabel + ' ');
      row.appendChild(p);
    }
    row.appendChild(document.createTextNode(text));
    $('#transcript').appendChild(row);
    $('#transcript').scrollTop = $('#transcript').scrollHeight;
  }

  function promptLabel() {
    if (state.lang === 'ruby') {
      return state.pending ? 'irb(main):' + String(state.cmdCounter).padStart(3, '0') + ':...'
                           : `irb(main):${String(state.cmdCounter).padStart(3, '0')}:0>`;
    }
    return 'cpp>';
  }

  function syncPrompt() {
    $('#prompt').textContent = promptLabel();
    $('#console-title').textContent = state.lang === 'ruby' ? 'IRB console' : 'C++ run output';
    $('#console-mode-note').textContent = state.lang === 'ruby'
      ? (state.user ? 'persistent REPL · history with ↑' : 'not signed in — one line per run, no state')
      : 'compile + run the whole program · C++ has no REPL';
  }

  function rememberHistory(code) {
    const h = state.history[state.lang];
    if (h[h.length - 1] !== code) h.push(code);
    state.histIdx = h.length;
    try { localStorage.setItem('pg.history.' + state.lang, JSON.stringify(h.slice(-200))); } catch (_) {}
  }

  function recallHistory(delta) {
    const h = state.history[state.lang];
    if (!h.length) return;
    state.histIdx = Math.max(0, Math.min(h.length - 1, state.histIdx + delta));
    $('#cmd').value = h[state.histIdx];
  }

  function handleResult(msg) {
    if (msg.output) msg.output.split('\n').filter(Boolean).forEach((l) => line('out', l));
    if (msg.error) line('err', msg.error);
    if (msg.ok && msg.result !== undefined) line('res', '=> ' + msg.result);
    if (msg.need_more) {
      line('note', '…waiting for the block/argument to close — keep typing');
      return true;
    }
    state.cmdCounter++;
    return false;
  }

  async function runCode(code) {
    setStatus('running…');
    try {
      const res = await api('/api/run', {
        method: 'POST',
        body: JSON.stringify({
          language: state.lang,
          code,
          flags: state.lang === 'cpp' ? $('#cpp-flags').value.trim() : '',
          mode: 'run'
        })
      });
      if (res.compile_errors) line('err', res.compile_errors);
      if (res.stdout) res.stdout.split('\n').filter(() => true).forEach((l) => line('out', l));
      if (res.stderr) res.stderr.split('\n').filter(Boolean).forEach((l) => line('err', l));
      line('note', `exit ${res.exit} in ${res.ms} ms` + (res.truncated ? ' (output truncated)' : ''));
    } catch (err) {
      line('err', err.message);
    }
    setStatus(state.cable && state.cable.connected ? 'connected' : 'idle');
  }

  function setStatus(text, on) {
    const s = $('#repl-status');
    s.textContent = (on ? '● ' : '○ ') + text;
    s.classList.toggle('on', !!on);
  }

  /* Minimal ActionCable client — no framework bundle needed. */
  function connectCable() {
    if (!state.user || !state.user.auth_token) return;
    if (state.cable) state.cable.close();

    const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const ws = new WebSocket(`${proto}//${location.host}/cable?token=${encodeURIComponent(state.user.auth_token)}`);
    const identifier = JSON.stringify({ channel: 'ReplChannel', token: state.user.auth_token });
    state.cable = { ws, identifier, connected: false };

    const sendCommand = (command, extra = {}) => {
      if (ws.readyState !== 1) return;
      ws.send(JSON.stringify({ command, identifier, ...extra }));
    };

    ws.onopen = () => { sendCommand('subscribe'); };
    ws.onmessage = (ev) => {
      let packet;
      try { packet = JSON.parse(ev.data); } catch (_) { return; }
      if (packet.type === 'confirm_subscription') {
        state.cable.connected = true;
        setStatus('IRB session ready', true);
        line('note', `Ruby REPL attached · ${packet.message ? '' : ''}`);
        return;
      }
      const msg = packet.message;
      if (!msg) return;
      if (msg.type === 'welcome') {
        line('note', `Ruby ${msg.ruby_version} · stateful REPL · type "exit" to reset`);
        if (msg.reused) line('note', 'rejoined your existing session (state preserved)');
      } else if (msg.type === 'status') {
        setStatus(msg.status, msg.status === 'idle');
        if (msg.message) line('note', msg.message);
      } else if (msg.type === 'result') {
        handleResult(msg);
      }
    };
    ws.onclose = () => {
      state.cable.connected = false;
      setStatus('console offline');
      line('note', 'console disconnected');
    };
    ws.onerror = () => line('err', 'console socket error');

    // ActionCable expects a ping every few seconds.
    state.cable.timer = setInterval(() => sendCommand('ping'), 3000);
    state.cable.send = (code) => sendCommand('message', { action: 'eval', code });
    state.cable.close = () => { clearInterval(state.cable.timer); ws.close(); };
  }

  function submitLine(code) {
    line('cmd', code, promptLabel());
    rememberHistory(code);

    if (state.lang === 'cpp' || !state.cable || !state.cable.connected) {
      runCode(code);
      return;
    }

    const combined = state.pending ? state.pending + '\n' + code : code;
    if (!code && state.pending) {           // blank line flushes a buffered block
      state.pending = '';
      state.cable.send(combined);
      return;
    }
    if (!code) return;
    state.cable.send(combined);
  }

  /* ---------------- panes, drawer, share ---------------- */

  function setPane(name) {
    document.querySelectorAll('.pane').forEach((p) => {
      const want = state.mobile ? p.dataset.pane === name : true;
      p.dataset.active = want ? 'true' : 'false';
    });
    document.querySelectorAll('.seg').forEach((b) => b.classList.toggle('is-active', b.dataset.pane === name));
    if (!state.mobile && state.editor) state.editor.layout();
  }

  function setLang(lang) {
    state.lang = lang;
    document.querySelectorAll('.tab').forEach((t) => {
      const on = t.dataset.lang === lang;
      t.classList.toggle('is-active', on);
      t.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    document.body.classList.toggle('tab-scope', lang === 'cpp');
    $('#file-name').textContent = LANGS[lang].file;
    $('#cpp-flags').parentElement.hidden = lang !== 'cpp';
    syncPrompt();
    loadDocs(lang).then(() => {
      const first = state.docs[lang][0];
      if (first) renderDoc(first, `dataset loaded for ${LANGS[lang].label}`);
    });
  }

  function buildQuickbar() {
    const bar = $('#quickbar');
    bar.textContent = '';
    QUICK[state.lang].forEach((text) => {
      const chip = el('button', 'chip', text);
      chip.addEventListener('click', () => {
        if (state.lang === 'cpp') {
          const model = state.fallback ? null : state.editor.getModel();
          if (model) model.pushEditOperations([], [{ range: model.getFullModelRange(), text }], () => null);
        } else {
          $('#cmd').value = text;
          $('#cmd').focus();
        }
      });
      bar.appendChild(chip);
    });
  }

  function renderDrawer(snippets) {
    const body = $('#drawer-body');
    body.textContent = '';
    const h = el('h4', '', 'Sample library');
    body.appendChild(h);
    SAMPLES.filter((s) => s.lang === state.lang).forEach((s) => {
      const b = el('button', 'snippet');
      b.appendChild(el('div', 't', s.title));
      b.appendChild(el('div', 'l', 'load this sample'));
      b.addEventListener('click', () => {
        if (state.fallback) $('#editor-fallback').value = s.code;
        else state.editor.getModel().setValue(s.code);
        $('#drawer').dataset.open = 'false';
        toast('sample loaded');
      });
      body.appendChild(b);
    });
    body.appendChild(el('h4', '', 'Your saved snippets'));
    if (!snippets.length) body.appendChild(el('div', 'l', state.user ? 'nothing saved yet' : 'sign in to save'));
    snippets.forEach((s) => {
      const b = el('button', 'snippet');
      b.appendChild(el('div', 't', s.title));
      b.appendChild(el('div', 'l', `${s.language} · ${s.slug}`));
      b.addEventListener('click', () => {
        setLang(s.language);
        if (state.fallback) $('#editor-fallback').value = s.code;
        else state.editor.getModel().setValue(s.code);
      });
      body.appendChild(b);
    });
  }

  async function saveSnippet() {
    if (!state.user) { toast('sign in to save'); return; }
    const title = prompt('snippet title', 'untitled');
    if (!title) return;
    try {
      const s = await api('/api/snippets', {
        method: 'POST',
        body: JSON.stringify({ title, language: state.lang, code: getCode(), public: true })
      });
      toast(`saved as ${s.slug}`);
      loadSnippets();
    } catch (err) { toast(err.message); }
  }

  async function loadSnippets() {
    if (!state.user) return renderDrawer([]);
    try { renderDrawer(await api('/api/snippets')); } catch (err) { toast(err.message); }
  }

  function shareLink() {
    const url = `${location.origin}${location.pathname}#lang=${state.lang}&s=${b64encode(getCode())}`;
    history.replaceState(null, '', url);
    if (navigator.clipboard) navigator.clipboard.writeText(url).then(() => toast('share link copied'), () => toast(url));
    else toast(url);
  }

  function getCode() {
    return state.fallback ? $('#editor-fallback').value : state.editor.getModel().getValue();
  }

  /* ---------------- auth ---------------- */

  async function bootAuth() {
    try {
      const data = await api('/api/me');
      if (data.user) enter(data.user);
    } catch (_) {}
  }

  function enter(user) {
    state.user = user;
    $('#auth').hidden = true;
    $('#me').hidden = false;
    $('#me-name').textContent = user.email;
    connectCable();
    loadSnippets();
    syncPrompt();
  }

  async function auth(path, body) {
    try {
      const data = await api(path, { method: 'POST', body: JSON.stringify(body) });
      enter(data.user);
    } catch (err) { toast(err.message); }
  }

  /* ---------------- editor ---------------- */

  function initFallbackEditor() {
    state.fallback = true;
    const ta = $('#editor-fallback');
    ta.hidden = false;
    ta.value = SAMPLES[0].code;
    ta.addEventListener('keyup', updateDocsFromCursor);
    ta.addEventListener('click', updateDocsFromCursor);
    ta.addEventListener('keydown', (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key === 'Enter') { e.preventDefault(); runCode(ta.value); }
    });
  }

  function initEditor() {
    if (!window.require) { initFallbackEditor(); return; }

    let done = false;
    const timer = setTimeout(() => {
      if (!done) { done = true; initFallbackEditor(); toast('Monaco unavailable — using plain editor'); }
    }, 8000);

    require.config({ paths: { vs: 'https://cdn.jsdelivr.net/npm/monaco-editor@0.52.2/min/vs' } });
    require(['vs/editor/editor.main'], (monaco) => {
      done = true;
      clearTimeout(timer);
      state.editor = monaco.editor.create($('#editor'), {
        value: SAMPLES[0].code,
        language: 'ruby',
        theme: 'vs-dark',
        automaticLayout: true,
        fontSize: 13,
        minimap: { enabled: false },
        scrollBeyondLastLine: false,
        padding: { top: 10, bottom: 10 }
      });
      monaco.editor.setTheme('vs-dark');
      installMonacoProviders(monaco);
      state.editor.onDidChangeCursorPosition(debounce(updateDocsFromCursor, 150));
      state.editor.addCommand(monaco.KeyMod.CtrlCmd | monaco.KeyCode.Enter, () => runCode(getCode()));
      window.addEventListener('resize', () => state.editor.layout());
      updateDocsFromCursor();
    }, (err) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      initFallbackEditor();
      toast('Monaco failed to load: ' + err);
    });
  }

  function debounce(fn, ms) {
    let t = null;
    return (...args) => { clearTimeout(t); t = setTimeout(() => fn(...args), ms); };
  }

  /* ---------------- wire up ---------------- */

  function wire() {
    document.querySelectorAll('.tab').forEach((t) => t.addEventListener('click', () => setLang(t.dataset.lang)));
    document.querySelectorAll('.seg').forEach((b) => b.addEventListener('click', () => setPane(b.dataset.pane)));

    $('#btn-run').addEventListener('click', () => runCode(getCode()));
    $('#btn-save').addEventListener('click', saveSnippet);
    $('#btn-share').addEventListener('click', shareLink);
    $('#btn-clear').addEventListener('click', () => { $('#transcript').textContent = ''; });
    $('#btn-login').addEventListener('click', () => auth('/api/login', { email: $('#email').value, password: $('#password').value }));
    $('#btn-signup').addEventListener('click', () => auth('/api/signup', { email: $('#email').value, password: $('#password').value }));
    $('#btn-logout').addEventListener('click', async () => {
      try { await api('/api/logout', { method: 'POST' }); } catch (_) {}
      if (state.cable) state.cable.close();
      state.user = null; state.cable = null;
      $('#auth').hidden = false; $('#me').hidden = true;
      syncPrompt();
    });

    $('#docs-search').addEventListener('input', (e) => renderSearch(e.target.value));
    $('#drawer-close').addEventListener('click', () => { $('#drawer').dataset.open = 'false'; });

    const cmd = $('#cmd');
    cmd.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' && !e.shiftKey) {
        e.preventDefault();
        submitLine(cmd.value.trim());
        cmd.value = '';
        return;
      }
      if (e.key === 'ArrowUp' && !e.shiftKey && !cmd.value.includes('\n')) { e.preventDefault(); recallHistory(-1); }
      if (e.key === 'ArrowDown' && !e.shiftKey && !cmd.value.includes('\n')) { e.preventDefault(); recallHistory(1); }
    });

    // Load code from the URL (#lang=ruby&s=... or ?s=slug) without fighting the share button.
    const params = new URLSearchParams(location.hash.replace(/^#/, '?'));
    const langFromHash = params.get('lang');
    const encoded = params.get('s');
    if (langFromHash && LANGS[langFromHash]) setLang(langFromHash);

    if (encoded) {
      try {
        const code = b64decode(encoded);
        if (state.fallback) $('#editor-fallback').value = code;
        else if (state.editor) state.editor.getModel().setValue(code);
      } catch (_) { toast('share link could not be decoded'); }
    }
  }

  function detectMobile() {
    state.mobile = window.matchMedia('(max-width: 900px)').matches;
    setPane('editor');
  }

  function boot() {
    for (const lang of Object.keys(LANGS)) {
      try { state.history[lang] = JSON.parse(localStorage.getItem('pg.history.' + lang) || '[]'); } catch (_) {}
    }
    wire();
    detectMobile();
    window.addEventListener('resize', debounce(detectMobile, 200));
    buildQuickbar();
    syncPrompt();
    initEditor();
    loadDocs('ruby').then((entries) => renderDoc(entries[0], 'curated dataset loaded — put the cursor on a symbol'));
    bootAuth();
  }

  boot();
})();
