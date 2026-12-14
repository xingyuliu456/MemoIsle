import 'katex/dist/katex.min.css';
import 'highlight.js/styles/github.css';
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
