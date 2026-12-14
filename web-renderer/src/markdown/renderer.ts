import MarkdownIt from 'markdown-it';
import hljs from 'highlight.js';
import { mathPlugin } from './mathPlugin';
import { calloutPlugin } from './calloutPlugin';
import { wikilinkPlugin, toVaultAssetUrl } from './wikilinkPlugin';

export interface TocItem {
  id: string;
  level: number;
  text: string;
}

export interface RenderedNote {
  html: string;
  toc: TocItem[];
  hasMermaid: boolean;
}

function slugifyHeading(text: string, seen: Map<string, number>): string {
  const base =
    text
      .trim()
      .toLowerCase()
      .replace(/[^\p{L}\p{N}\s_-]+/gu, '')
      .replace(/\s+/g, '-') || 'section';
  const count = seen.get(base) ?? 0;
  seen.set(base, count + 1);
  return count === 0 ? base : `${base}-${count}`;
}

function extractFrontmatter(markdown: string): { frontmatterHtml: string; body: string } {
  const match = /^---\r?\n([\s\S]*?)\r?\n---\r?\n?/.exec(markdown);
  if (!match) {
    return { frontmatterHtml: '', body: markdown };
  }
  const lines = match[1].split(/\r?\n/);
  const rows: Array<{ key: string; value: string }> = [];
  for (const line of lines) {
    const colonIdx = line.indexOf(':');
    if (colonIdx > 0) {
      const key = line.slice(0, colonIdx).trim();
      const value = line.slice(colonIdx + 1).trim();
      if (key && value) {
        rows.push({ key, value });
      }
    }
  }
  const body = markdown.slice(match[0].length);
  if (rows.length === 0) {
    return { frontmatterHtml: '', body };
  }
  const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const html =
    `<section class="mi-frontmatter">` +
    rows
      .map(
        (r) =>
          `<div class="mi-frontmatter-row"><span class="mi-frontmatter-key">${esc(
            r.key
          )}</span><span class="mi-frontmatter-val">${esc(r.value)}</span></div>`
      )
      .join('') +
    `</section>\n`;
  return { frontmatterHtml: html, body };
}

const LANG_DISPLAY_NAMES: Record<string, string> = {
  js: 'JavaScript',
  javascript: 'JavaScript',
  ts: 'TypeScript',
  typescript: 'TypeScript',
  ets: 'ArkTS',
  arkts: 'ArkTS',
  java: 'Java',
  py: 'Python',
  python: 'Python',
  cpp: 'C++',
  'c++': 'C++',
  cc: 'C++',
  cxx: 'C++',
  c: 'C',
  cs: 'C#',
  csharp: 'C#',
  go: 'Go',
  rs: 'Rust',
  rust: 'Rust',
  sh: 'Shell',
  bash: 'Bash',
  zsh: 'Shell',
  shell: 'Shell',
  ps1: 'PowerShell',
  powershell: 'PowerShell',
  json: 'JSON',
  json5: 'JSON5',
  yaml: 'YAML',
  yml: 'YAML',
  xml: 'XML',
  html: 'HTML',
  css: 'CSS',
  scss: 'SCSS',
  sql: 'SQL',
  md: 'Markdown',
  markdown: 'Markdown',
  latex: 'LaTeX',
  tex: 'LaTeX',
  dockerfile: 'Dockerfile',
  kotlin: 'Kotlin',
  swift: 'Swift',
  dart: 'Dart',
  php: 'PHP',
  ruby: 'Ruby',
  r: 'R',
  matlab: 'MATLAB',
  asm: 'Assembly',
  verilog: 'Verilog'
};

function formatLangLabel(rawLang: string): string {
  const key = rawLang.trim().toLowerCase();
  if (!key) return 'TEXT';
  return LANG_DISPLAY_NAMES[key] || rawLang.trim().toUpperCase();
}

const COPY_ICON_SVG =
  '<svg class="mi-copy-icon" viewBox="0 0 24 24" width="13" height="13" aria-hidden="true">' +
  '<path fill="currentColor" d="M8 4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-1v-2h1V4h-8v1H8V4Zm-2 4h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V10a2 2 0 0 1 2-2Zm0 2v10h8V10H6Z"/>' +
  '</svg>';

function createMarkdownEngine(): MarkdownIt {
  const md = new MarkdownIt({
    html: true,
    linkify: true,
    typographer: false,
    breaks: false
  });

  // Custom fenced code block renderer: Mermaid wrap + titled/copyable code block
  md.renderer.rules.fence = (tokens, idx) => {
    const token = tokens[idx];
    const rawInfo = token.info ? token.info.trim() : '';
    const langToken = rawInfo.split(/\s+/)[0] || '';
    const normalized = langToken.toLowerCase();

    if (normalized === 'mermaid') {
      return `<div class="mi-mermaid-wrap"><div class="mermaid">${md.utils.escapeHtml(
        token.content
      )}</div></div>\n`;
    }

    let highlighted: string;
    if (normalized && hljs.getLanguage(normalized)) {
      try {
        highlighted = hljs.highlight(token.content, { language: normalized, ignoreIllegals: true }).value;
      } catch {
        highlighted = md.utils.escapeHtml(token.content);
      }
    } else {
      highlighted = md.utils.escapeHtml(token.content);
    }

    const langLabel = md.utils.escapeHtml(formatLangLabel(langToken));
    const langClass = normalized ? ` class="language-${md.utils.escapeHtml(normalized)}"` : '';
    return (
      `<div class="mi-code-block">` +
      `<div class="mi-code-header">` +
      `<span class="mi-code-lang">${langLabel}</span>` +
      `<button type="button" class="mi-code-copy" aria-label="复制代码">${COPY_ICON_SVG}<span class="mi-copy-label">复制</span></button>` +
      `</div>` +
      `<pre class="hljs"><code${langClass}>${highlighted}</code></pre>` +
      `</div>\n`
    );
  };

  // Wrap tables for horizontal scrolling on phones
  md.renderer.rules.table_open = () => '<div class="mi-table-wrap"><table>\n';
  md.renderer.rules.table_close = () => '</table></div>\n';

  // Simple GitHub task list support (- [ ] / - [x])
  md.core.ruler.after('inline', 'memoisle_task_list', (state) => {
    for (let i = 2; i < state.tokens.length; i++) {
      const tok = state.tokens[i];
      if (tok.type !== 'inline') continue;
      if (state.tokens[i - 1]?.type !== 'paragraph_open' || state.tokens[i - 2]?.type !== 'list_item_open') {
        continue;
      }
      const m = /^\[([ xX])\]\s+/.exec(tok.content);
      if (!m) continue;
      const checked = m[1].toLowerCase() === 'x';
      state.tokens[i - 2].attrJoin('class', 'task-list-item');
      tok.content = tok.content.slice(m[0].length);
      if (tok.children && tok.children.length > 0 && tok.children[0].type === 'text') {
        tok.children[0].content = tok.children[0].content.slice(m[0].length);
        const checkbox = new state.Token('html_inline', '', 0);
        checkbox.content = `<input type="checkbox" disabled${checked ? ' checked' : ''} />`;
        tok.children.unshift(checkbox);
      }
    }
  });

  md.use(mathPlugin);
  md.use(calloutPlugin);
  md.use(wikilinkPlugin);

  return md;
}

const mdEngine = createMarkdownEngine();

export function renderMarkdown(markdown: string, notePath: string): RenderedNote {
  const { frontmatterHtml, body } = extractFrontmatter(markdown);
  const toc: TocItem[] = [];
  const seenSlugs = new Map<string, number>();

  const env = { notePath };
  const tokens = mdEngine.parse(body, env);

  // Inject heading IDs and build TOC
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].type === 'heading_open') {
      const level = Number(tokens[i].tag.slice(1)) || 1;
      const inlineTok = tokens[i + 1];
      const text = inlineTok ? inlineTok.content.replace(/[`*_~]/g, '').trim() : '';
      const id = slugifyHeading(text, seenSlugs);
      tokens[i].attrSet('id', id);
      toc.push({ id, level, text });
    }
  }

  let bodyHtml = mdEngine.renderer.render(tokens, mdEngine.options, env);

  // Rewrite raw HTML <img src="./assets/..."> tags inside notes as well
  bodyHtml = bodyHtml.replace(
    /<img\b([^>]*?)\bsrc=["']([^"']+)["']([^>]*)>/gi,
    (_full, before: string, src: string, after: string) => {
      const resolved = toVaultAssetUrl(notePath, src);
      return `<img${before}src="${resolved}"${after}>`;
    }
  );

  const hasMermaid = bodyHtml.includes('class="mermaid"');
  return {
    html: frontmatterHtml + bodyHtml,
    toc,
    hasMermaid
  };
}
