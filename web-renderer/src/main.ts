import 'katex/dist/katex.min.css';
import './styles/paper-ink.css';
import mermaid from 'mermaid';
import { renderMarkdown, type TocItem } from './markdown/renderer';

export interface RenderPayload {
  markdown: string;
  embeds?: { path: string; markdown: string }[];
  notePath: string;
  theme?: 'light' | 'dark';
  scrollToHeading?: string;
}

interface NativeBridge {
  onLinkClick?: (payloadJson: string) => void;
  onTocReady?: (tocJson: string) => void;
  onRenderDone?: (notePath: string) => void;
  onExternalLink?: (url: string) => void;
  onCopyText?: (text: string) => void;
  setSwipeBlocked?: (blocked: boolean) => void;
  onReady?: () => void;
}

declare global {
  interface Window {
    memoIsleBridge?: NativeBridge;
    MemoIsleReader?: {
      renderNote: (payload: RenderPayload | string) => Promise<void>;
      setTheme: (theme: 'light' | 'dark') => void;
      scrollToHeading: (headingId: string) => void;
      scrollToSearchMatch: (query: string, matchIndex?: number) => void;
    };
  }
}

const printPage = document.documentElement.hasAttribute('data-print');
let currentTheme: 'light' | 'dark' = document.documentElement.dataset.theme === 'dark' ? 'dark' : 'light';
let lastPayload: RenderPayload | null = null;

function configureMermaid(theme: 'light' | 'dark'): void {
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: 'strict',
    theme: theme === 'dark' ? 'dark' : 'neutral',
    themeVariables: theme === 'dark' ? {
      background: '#23272b', primaryColor: '#203d40', primaryBorderColor: '#64b9b2',
      primaryTextColor: '#eef5f5', lineColor: '#92a6b1', edgeLabelBackground: '#23272b',
      clusterBkg: '#1d2227', clusterBorder: '#47565e'
    } : {},
    fontFamily: '"HarmonyOS Sans SC", "HarmonyOS Sans", sans-serif',
    flowchart: { useMaxWidth: true, htmlLabels: true },
    sequence: { useMaxWidth: true }
  });
}

// Inline Mermaid "style" and "classDef" fills override the diagram theme.
function adaptDarkFlowchart(container: HTMLElement): void {
  for (const node of container.querySelectorAll<SVGGElement>('svg g.node, svg g.cluster')) {
    const shape = node.querySelector<SVGElement>('.label-container, rect, polygon, circle, ellipse, path');
    if (!shape) continue;
    const rgb = getComputedStyle(shape).fill.match(/^rgb\((\d+),\s*(\d+),\s*(\d+)\)$/);
    if (!rgb) continue;
    const [r, g, b] = rgb.slice(1).map(Number);
    const lightness = Math.max(r, g, b) + Math.min(r, g, b);
    if (lightness > 230) {
      // Keep the original hue, but bring pastel and vivid fills down to dark surfaces.
      const min = Math.min(r, g, b);
      const range = Math.max(52, r - min, g - min, b - min);
      const channels = [r, g, b].map(c => (c - min) / range);
      const tint = (base: number, amount: number) =>
        `rgb(${channels.map(c => Math.round(base + c * amount)).join(',')})`;
      shape.style.setProperty('fill', tint(36, 34), 'important');
      shape.style.setProperty('stroke', tint(121, 93), 'important');
    }
    for (const label of node.querySelectorAll<SVGElement | HTMLElement>('text, tspan, .nodeLabel, .nodeLabel *, .cluster-label span')) {
      label.style.setProperty('color', '#eef5f5', 'important');
      label.style.setProperty('fill', '#eef5f5', 'important');
    }
  }
}

function applyTheme(theme: 'light' | 'dark'): void {
  if (printPage) theme = 'light';
  currentTheme = theme;
  document.documentElement.setAttribute('data-theme', theme);
  configureMermaid(theme);
}

function scrollToHeadingByIdOrText(target: string): void {
  if (!target) return;
  const byId = document.getElementById(target);
  if (byId) {
    byId.scrollIntoView({ behavior: 'smooth', block: 'start' });
    return;
  }
  const normalized = target.trim().toLowerCase();
  const headings = document.querySelectorAll('h1, h2, h3, h4, h5, h6');
  for (const h of headings) {
    if ((h.textContent || '').trim().toLowerCase() === normalized) {
      h.scrollIntoView({ behavior: 'smooth', block: 'start' });
      return;
    }
  }
}

async function renderNote(raw: RenderPayload | string): Promise<void> {
  const payload: RenderPayload = typeof raw === 'string' ? JSON.parse(raw) : raw;
  lastPayload = payload;

  if (payload.theme) {
    applyTheme(payload.theme);
  } else {
    configureMermaid(currentTheme);
  }

  const root = document.getElementById('note-root');
  if (!root) return;

  const rendered = renderMarkdown(payload.markdown || '', payload.notePath || '', payload.embeds);
  root.innerHTML = rendered.html;
  document.documentElement.removeAttribute('data-booting');

  window.memoIsleBridge?.onTocReady?.(JSON.stringify(rendered.toc satisfies TocItem[]));

  if (rendered.hasMermaid) {
    const nodes = Array.from(root.querySelectorAll<HTMLElement>('.mermaid'));
    for (let i = 0; i < nodes.length; i++) {
      const node = nodes[i];
      const def = node.textContent || '';
      try {
        const id = `mi-mermaid-${Date.now()}-${i}`;
        const { svg } = await mermaid.render(id, def);
        node.innerHTML = svg;
        if (currentTheme === 'dark') adaptDarkFlowchart(node);
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        node.innerHTML = `<pre class="mi-math-error">Mermaid 渲染失败: ${msg}</pre>`;
      }
    }
  }

  if (lastPayload !== payload) return;
  if (printPage) {
    // Off-screen images are normally lazy. Include them in the print layout
    // and wait for fonts (including KaTeX) and diagram/image dimensions.
    const images = Array.from(root.querySelectorAll('img'));
    for (const image of images) image.loading = 'eager';
    root.getBoundingClientRect();
    await Promise.all([document.fonts.ready, ...images.map(img => img.decode().catch(() => {}))]);
    root.getBoundingClientRect();
  }
  if (payload.scrollToHeading) {
    scrollToHeadingByIdOrText(payload.scrollToHeading);
  } else {
    window.scrollTo({ top: 0 });
  }

  window.memoIsleBridge?.onRenderDone?.(payload.notePath || '');
}

function clearSearchHighlights(): void {
  const marks = document.querySelectorAll('mark.mi-search-hit');
  marks.forEach((mark) => {
    const parent = mark.parentNode;
    if (parent) {
      parent.replaceChild(document.createTextNode(mark.textContent || ''), mark);
      parent.normalize();
    }
  });
}

function scrollToSearchMatch(query: string, matchIndex: number = 0): void {
  clearSearchHighlights();
  const clean = (query || '').trim();
  if (!clean) return;
  const root = document.getElementById('note-root');
  if (!root) return;

  const lowerQ = clean.toLowerCase();
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  let seen = 0;
  let targetNode: Text | null = null;
  let targetOffset = -1;

  while (walker.nextNode()) {
    const node = walker.currentNode as Text;
    const parentEl = node.parentElement;
    if (!parentEl || parentEl.closest('.mi-code-header')) continue;
    const text = node.data || '';
    const lowerText = text.toLowerCase();
    let searchFrom = 0;
    while (searchFrom < lowerText.length) {
      const pos = lowerText.indexOf(lowerQ, searchFrom);
      if (pos === -1) break;
      if (seen === matchIndex) {
        targetNode = node;
        targetOffset = pos;
        break;
      }
      seen++;
      searchFrom = pos + lowerQ.length;
    }
    if (targetNode) break;
  }

  if (targetNode && targetOffset >= 0) {
    try {
      const range = document.createRange();
      range.setStart(targetNode, targetOffset);
      range.setEnd(targetNode, targetOffset + clean.length);
      const mark = document.createElement('mark');
      mark.className = 'mi-search-hit';
      range.surroundContents(mark);
      mark.scrollIntoView({ behavior: 'smooth', block: 'center' });
    } catch {
      targetNode.parentElement?.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }
  }
}

const CHECK_ICON_SVG =
  '<svg class="mi-copy-icon" viewBox="0 0 24 24" width="13" height="13" aria-hidden="true">' +
  '<path fill="currentColor" d="M9.55 18.2 4.3 12.95a1 1 0 1 1 1.4-1.42l3.85 3.84 8.75-8.75a1 1 0 1 1 1.4 1.42L9.55 18.2Z"/>' +
  '</svg>';

const COPY_BTN_ICON_SVG =
  '<svg class="mi-copy-icon" viewBox="0 0 24 24" width="13" height="13" aria-hidden="true">' +
  '<path fill="currentColor" d="M8 4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2h-1v-2h1V4h-8v1H8V4Zm-2 4h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V10a2 2 0 0 1 2-2Zm0 2v10h8V10H6Z"/>' +
  '</svg>';

function setupInteractions(): void {
  const root = document.getElementById('note-root');
  const lightbox = document.getElementById('image-lightbox');
  const lightboxImg = document.getElementById('lightbox-img') as HTMLImageElement | null;

  root?.addEventListener('click', (ev) => {
    const targetEl = ev.target as HTMLElement | null;
    if (!targetEl) return;

    // Code block copy button
    const copyBtn = targetEl.closest('.mi-code-copy') as HTMLButtonElement | null;
    if (copyBtn) {
      ev.preventDefault();
      ev.stopPropagation();
      const block = copyBtn.closest('.mi-code-block');
      const codeEl = block?.querySelector('pre code');
      const rawCode = codeEl?.textContent ?? '';
      if (window.memoIsleBridge?.onCopyText) {
        window.memoIsleBridge.onCopyText(rawCode);
      } else if (navigator.clipboard?.writeText) {
        void navigator.clipboard.writeText(rawCode);
      }
      copyBtn.classList.add('copied');
      copyBtn.innerHTML = `${CHECK_ICON_SVG}<span class="mi-copy-label">已复制</span>`;
      window.setTimeout(() => {
        copyBtn.classList.remove('copied');
        copyBtn.innerHTML = `${COPY_BTN_ICON_SVG}<span class="mi-copy-label">复制</span>`;
      }, 1800);
      return;
    }

    // Image tap -> open lightbox
    if (targetEl.tagName === 'IMG' && !targetEl.closest('a[href]')) {
      const img = targetEl as HTMLImageElement;
      if (lightbox && lightboxImg && img.src) {
        lightboxImg.src = img.src;
        lightbox.hidden = false;
      }
      return;
    }

    const anchor = targetEl.closest('a');
    if (!anchor) return;

    const linkType = anchor.getAttribute('data-link-type');
    if (linkType === 'wikilink' || linkType === 'mdlink') {
      ev.preventDefault();
      const target = anchor.getAttribute('data-target') || '';
      const heading = anchor.getAttribute('data-heading') || '';
      if (!target && heading) {
        scrollToHeadingByIdOrText(heading);
        return;
      }
      window.memoIsleBridge?.onLinkClick?.(
        JSON.stringify({ type: linkType, target, heading })
      );
      return;
    }

    const href = anchor.getAttribute('href') || '';
    if (href.startsWith('#')) {
      ev.preventDefault();
      scrollToHeadingByIdOrText(decodeURIComponent(href.slice(1)));
    } else if (/^https?:\/\//i.test(href)) {
      ev.preventDefault();
      if (!printPage && ev.isTrusted) window.memoIsleBridge?.onExternalLink?.(href);
    }
  });

  lightbox?.addEventListener('click', () => {
    lightbox.hidden = true;
  });

  setupCodeBlockTouchGuard();
}

/**
 * Only block global left/right drawer swipes when the touch starts inside a
 * horizontally overflowing <pre> code block. All other elements (prose, tables,
 * callouts, headings, blank area) stay 100% swipeable via native ArkUI PanGesture.
 */
function isInsideOverflowingCodeBlock(target: EventTarget | null): boolean {
  let cur: HTMLElement | null =
    target instanceof HTMLElement
      ? target
      : target instanceof Node
      ? target.parentElement
      : null;
  while (cur && cur !== document.body && cur !== document.documentElement) {
    if (cur.tagName === 'PRE') {
      return cur.scrollWidth > cur.clientWidth + 2;
    }
    cur = cur.parentElement;
  }
  return false;
}

function setupCodeBlockTouchGuard(): void {
  let releaseTimer: number | null = null;

  document.addEventListener(
    'touchstart',
    (ev: TouchEvent) => {
      if (releaseTimer !== null) {
        window.clearTimeout(releaseTimer);
        releaseTimer = null;
      }
      const blocked = isInsideOverflowingCodeBlock(ev.target);
      window.memoIsleBridge?.setSwipeBlocked?.(blocked);
    },
    { passive: true, capture: true }
  );

  const scheduleRelease = () => {
    if (releaseTimer !== null) {
      window.clearTimeout(releaseTimer);
    }
    releaseTimer = window.setTimeout(() => {
      releaseTimer = null;
      window.memoIsleBridge?.setSwipeBlocked?.(false);
    }, 180);
  };

  document.addEventListener('touchend', scheduleRelease, { passive: true, capture: true });
  document.addEventListener('touchcancel', scheduleRelease, { passive: true, capture: true });
}

window.MemoIsleReader = {
  renderNote,
  setTheme(theme: 'light' | 'dark') {
    const changed = theme !== currentTheme;
    applyTheme(theme);
    if (changed && lastPayload && document.querySelector('.mermaid')) {
      void renderNote({ ...lastPayload, theme });
    }
  },
  scrollToHeading: scrollToHeadingByIdOrText,
  scrollToSearchMatch
};

setupInteractions();
configureMermaid(currentTheme);
window.memoIsleBridge?.onReady?.();
