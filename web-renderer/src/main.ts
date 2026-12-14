import 'katex/dist/katex.min.css';
import './styles/paper-ink.css';
import mermaid from 'mermaid';
import { renderMarkdown, type TocItem } from './markdown/renderer';

export interface RenderPayload {
  markdown: string;
  notePath: string;
  theme?: 'light' | 'dark';
  scrollToHeading?: string;
}

interface NativeBridge {
  onLinkClick?: (payloadJson: string) => void;
  onTocReady?: (tocJson: string) => void;
  onRenderDone?: (notePath: string) => void;
  onExternalLink?: (url: string) => void;
  onSwipeGesture?: (direction: string) => void;
  onReady?: () => void;
}

declare global {
  interface Window {
    memoIsleBridge?: NativeBridge;
    MemoIsleReader?: {
      renderNote: (payload: RenderPayload | string) => Promise<void>;
      setTheme: (theme: 'light' | 'dark') => void;
      scrollToHeading: (headingId: string) => void;
      prepareForPrint: (lightMode: boolean) => void;
      restoreAfterPrint: () => void;
    };
  }
}

let currentTheme: 'light' | 'dark' = 'light';
let lastPayload: RenderPayload | null = null;
let savedThemeBeforePrint: 'light' | 'dark' | null = null;

function configureMermaid(theme: 'light' | 'dark'): void {
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: 'strict',
    theme: theme === 'dark' ? 'dark' : 'neutral',
    fontFamily: '"HarmonyOS Sans SC", "HarmonyOS Sans", sans-serif',
    flowchart: { useMaxWidth: true, htmlLabels: true },
    sequence: { useMaxWidth: true }
  });
}

function applyTheme(theme: 'light' | 'dark'): void {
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

  const rendered = renderMarkdown(payload.markdown || '', payload.notePath || '');
  root.innerHTML = rendered.html;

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
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        node.innerHTML = `<pre class="mi-math-error">Mermaid 渲染失败: ${msg}</pre>`;
      }
    }
  }

  if (payload.scrollToHeading) {
    scrollToHeadingByIdOrText(payload.scrollToHeading);
  } else {
    window.scrollTo({ top: 0 });
  }

  window.memoIsleBridge?.onRenderDone?.(payload.notePath || '');
}

function setupInteractions(): void {
  const root = document.getElementById('note-root');
  const lightbox = document.getElementById('image-lightbox');
  const lightboxImg = document.getElementById('lightbox-img') as HTMLImageElement | null;

  root?.addEventListener('click', (ev) => {
    const targetEl = ev.target as HTMLElement | null;
    if (!targetEl) return;

    // Image tap -> open lightbox
    if (targetEl.tagName === 'IMG') {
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
      window.memoIsleBridge?.onExternalLink?.(href);
    }
  });

  lightbox?.addEventListener('click', () => {
    lightbox.hidden = true;
  });

  setupSwipeGestures(lightbox);
}

/**
 * Check whether the touch target sits inside a horizontally scrollable element
 * (e.g. long code blocks <pre>, wide tables, wide KaTeX display math, or Mermaid diagrams).
 * When true, horizontal swipes stay strictly for scrolling that element and never trigger side drawers.
 */
function isInsideHorizontallyScrollable(target: EventTarget | null): boolean {
  let cur: HTMLElement | null =
    target instanceof HTMLElement
      ? target
      : target instanceof Node
      ? target.parentElement
      : null;
  while (cur && cur !== document.body && cur !== document.documentElement) {
    const overflowsX = cur.scrollWidth > cur.clientWidth + 2;
    if (overflowsX) {
      const tag = cur.tagName;
      if (
        tag === 'PRE' ||
        cur.classList.contains('mi-table-wrap') ||
        cur.classList.contains('mi-math-block') ||
        cur.classList.contains('mi-mermaid-wrap')
      ) {
        return true;
      }
      const style = window.getComputedStyle(cur);
      const ox = style.overflowX;
      if (ox === 'auto' || ox === 'scroll' || ox === 'overlay') {
        return true;
      }
    }
    cur = cur.parentElement;
  }
  return false;
}

function setupSwipeGestures(lightbox: HTMLElement | null): void {
  let startX = 0;
  let startY = 0;
  let startTime = 0;
  let tracking = false;
  let blockedByScrollable = false;

  document.addEventListener(
    'touchstart',
    (ev: TouchEvent) => {
      if (lightbox && !lightbox.hidden) {
        tracking = false;
        return;
      }
      if (ev.touches.length !== 1) {
        tracking = false;
        return;
      }
      // If the user has pinch-zoomed the page, horizontal pan should scroll the page
      if (window.visualViewport && window.visualViewport.scale > 1.05) {
        tracking = false;
        return;
      }
      const t = ev.touches[0];
      startX = t.clientX;
      startY = t.clientY;
      startTime = Date.now();
      blockedByScrollable = isInsideHorizontallyScrollable(ev.target);
      tracking = !blockedByScrollable;
    },
    { passive: true }
  );

  document.addEventListener(
    'touchmove',
    (ev: TouchEvent) => {
      if (!tracking) return;
      if (ev.touches.length !== 1) {
        tracking = false;
      }
    },
    { passive: true }
  );

  document.addEventListener(
    'touchcancel',
    () => {
      tracking = false;
      blockedByScrollable = false;
    },
    { passive: true }
  );

  document.addEventListener(
    'touchend',
    (ev: TouchEvent) => {
      if (!tracking || blockedByScrollable) {
        tracking = false;
        return;
      }
      tracking = false;
      const t = ev.changedTouches[0];
      if (!t) return;

      // Do not trigger drawer when user is actively selecting text
      const sel = window.getSelection();
      if (sel && sel.toString().length > 0) {
        return;
      }

      const dx = t.clientX - startX;
      const dy = t.clientY - startY;
      const dt = Date.now() - startTime;

      if (Math.abs(dx) >= 64 && Math.abs(dy) < 70 && Math.abs(dx) > Math.abs(dy) * 1.6 && dt < 650) {
        const direction = dx > 0 ? 'right' : 'left';
        window.memoIsleBridge?.onSwipeGesture?.(direction);
      }
    },
    { passive: true }
  );
}

window.MemoIsleReader = {
  renderNote,
  setTheme(theme: 'light' | 'dark') {
    const changed = theme !== currentTheme;
    applyTheme(theme);
    if (changed && lastPayload && lastPayload.markdown.includes('```mermaid')) {
      void renderNote({ ...lastPayload, theme });
    }
  },
  scrollToHeading: scrollToHeadingByIdOrText,
  prepareForPrint(lightMode: boolean) {
    if (lightMode && currentTheme === 'dark') {
      savedThemeBeforePrint = currentTheme;
      applyTheme('light');
    }
  },
  restoreAfterPrint() {
    if (savedThemeBeforePrint) {
      applyTheme(savedThemeBeforePrint);
      savedThemeBeforePrint = null;
    }
  }
};

setupInteractions();
configureMermaid('light');
window.memoIsleBridge?.onReady?.();
