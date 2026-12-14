import type MarkdownIt from 'markdown-it';

const CALLOUT_LABELS: Record<string, string> = {
  note: '笔记',
  info: '信息',
  tip: '提示',
  hint: '提示',
  important: '重要',
  warning: '注意',
  caution: '警告',
  attention: '注意',
  danger: '危险',
  error: '错误',
  bug: '缺陷',
  example: '示例',
  quote: '引用',
  abstract: '摘要',
  summary: '总结',
  success: '成功',
  check: '确认',
  question: '问题'
};

const CALLOUT_ICONS: Record<string, string> = {
  note: '✎',
  info: 'ℹ',
  tip: '✦',
  hint: '✦',
  important: '★',
  warning: '▲',
  caution: '▲',
  attention: '▲',
  danger: '✕',
  error: '✕',
  bug: '◉',
  example: '◈',
  quote: '❝',
  abstract: '▤',
  summary: '▤',
  success: '✓',
  check: '✓',
  question: '?'
};

const CALLOUT_RE = /^\[!([a-zA-Z0-9_-]+)\]([+-])?(?:\s+(.*))?$/;

export function calloutPlugin(md: MarkdownIt): void {
  md.core.ruler.after('block', 'memoisle_callout', (state) => {
    const tokens = state.tokens;

    for (let i = 0; i < tokens.length; i++) {
      if (tokens[i].type !== 'blockquote_open') continue;

      // Find matching blockquote_close
      let depth = 0;
      let closeIdx = -1;
      for (let j = i; j < tokens.length; j++) {
        if (tokens[j].type === 'blockquote_open') depth++;
        else if (tokens[j].type === 'blockquote_close') {
          depth--;
          if (depth === 0) {
            closeIdx = j;
            break;
          }
        }
      }
      if (closeIdx === -1) continue;

      // Expect paragraph_open -> inline right after blockquote_open
      const pOpen = tokens[i + 1];
      const inlineToken = tokens[i + 2];
      if (!pOpen || pOpen.type !== 'paragraph_open' || !inlineToken || inlineToken.type !== 'inline') {
        continue;
      }

      const firstLineEnd = inlineToken.content.indexOf('\n');
      const firstLine = firstLineEnd === -1 ? inlineToken.content : inlineToken.content.slice(0, firstLineEnd);
      const match = CALLOUT_RE.exec(firstLine.trim());
      if (!match) continue;

      const rawType = match[1].toLowerCase();
      const foldMarker = match[2] || '';
      const customTitle = (match[3] || '').trim();
      const title = customTitle || CALLOUT_LABELS[rawType] || rawType.toUpperCase();
      const icon = CALLOUT_ICONS[rawType] || '✎';

      // Strip the [!type] line from the first inline token
      const rest = firstLineEnd === -1 ? '' : inlineToken.content.slice(firstLineEnd + 1);
      inlineToken.content = rest;

      const openToken = new state.Token('callout_open', foldMarker ? 'details' : 'div', 1);
      openToken.meta = { type: rawType, title, icon, foldable: Boolean(foldMarker), defaultOpen: foldMarker !== '-' };

      const closeToken = new state.Token('callout_close', foldMarker ? 'details' : 'div', -1);
      closeToken.meta = { foldable: Boolean(foldMarker) };

      tokens[i] = openToken;
      tokens[closeIdx] = closeToken;

      // If first paragraph became empty, remove it cleanly
      if (!rest.trim() && tokens[i + 3]?.type === 'paragraph_close') {
        tokens.splice(i + 1, 3);
      }
    }
  });

  md.renderer.rules.callout_open = (tokens, idx) => {
    const { type, title, icon, foldable, defaultOpen } = tokens[idx].meta as {
      type: string;
      title: string;
      icon: string;
      foldable: boolean;
      defaultOpen: boolean;
    };
    const safeTitle = md.utils.escapeHtml(title);
    if (foldable) {
      return `<details class="mi-callout" data-callout="${type}"${defaultOpen ? ' open' : ''}>\n<summary class="mi-callout-title"><span>${icon}</span><span>${safeTitle}</span></summary>\n<div class="mi-callout-body">\n`;
    }
    return `<div class="mi-callout" data-callout="${type}">\n<div class="mi-callout-title"><span>${icon}</span><span>${safeTitle}</span></div>\n<div class="mi-callout-body">\n`;
  };

  md.renderer.rules.callout_close = (tokens, idx) => {
    const { foldable } = tokens[idx].meta as { foldable: boolean };
    return foldable ? `</div>\n</details>\n` : `</div>\n</div>\n`;
  };
}
