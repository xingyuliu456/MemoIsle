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

function createMarkdownEngine(): MarkdownIt {
  const md = new MarkdownIt({
    html: true,
    linkify: true,
    typographer: false,
    breaks: false,
    highlight(str: string, lang: string): string {
      const normalized = (lang || '').trim().toLowerCase();
      if (normalized === 'mermaid') {
        const escaped = md.utils.escapeHtml(str);
        return `<div class="mi-mermaid-wrap"><div class="mermaid">${escaped}</div></div>`;
      }
      if (normalized && hljs.getLanguage(normalized)) {
        try {
          return `<pre class="hljs"><code class="language-${normalized}">${
            hljs.highlight(str, { language: normalized, ignoreIllegals: true }).value
          }</code></pre>`;
        } catch {
          // fallback
        }
      }
      return `<pre class="hljs"><code>${md.utils.escapeHtml(str)}</code></pre>`;
    }
  });

  // Ensure mermaid fenced block doesn't get double-wrapped in <pre>
  const defaultFence = md.renderer.rules.fence!;
  md.renderer.rules.fence = (tokens, idx, options, env, self) => {
    const token = tokens[idx];
    const info = token.info ? token.info.trim().toLowerCase() : '';
    if (info === 'mermaid') {
      return `<div class="mi-mermaid-wrap"><div class="mermaid">${md.utils.escapeHtml(
        token.content
      )}</div></div>\n`;
    }
    return defaultFence(tokens, idx, options, env, self);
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
