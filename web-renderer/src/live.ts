import 'katex/dist/katex.min.css';
import './styles/paper-ink.css';
import './styles/live.css';
import { EditorState, StateField, type Range } from '@codemirror/state';
import { EditorView, Decoration, type DecorationSet, WidgetType, keymap, placeholder } from '@codemirror/view';
import { defaultKeymap, history, historyKeymap, redo, undo } from '@codemirror/commands';
import { syntaxTree } from '@codemirror/language';
import { markdown } from '@codemirror/lang-markdown';
import { GFM } from '@lezer/markdown';
import DOMPurify from 'dompurify';
import { renderMarkdown } from './markdown/renderer';
import { applyTypography } from './typography';
import type { RenderPayload } from './main';

let editor: EditorView | undefined;
let note: RenderPayload;
let diagramId = 0;

function setTheme(theme: 'dark' | 'light') {
  document.documentElement.dataset.theme = theme;
}
setTheme(new URLSearchParams(location.search).get('theme') === 'dark' ? 'dark' : 'light');

async function drawDiagram(el: HTMLElement) {
  const [{ default: mermaid }, { configureMermaid, adaptDarkFlowchart }] =
    await Promise.all([import('mermaid'), import('./diagrams')]);
  if (!el.isConnected) return;
  const dark = document.documentElement.dataset.theme === 'dark';
  configureMermaid(dark ? 'dark' : 'light');
  const { svg } = await mermaid.render('live-diagram-' + (++diagramId), el.textContent || '');
  if (!el.isConnected) return;
  el.innerHTML = svg;
  if (dark) adaptDarkFlowchart(el);
}

class Preview extends WidgetType {
  constructor(readonly source: string) { super(); }

  eq(other: Preview) { return other.source === this.source; }

  toDOM(view: EditorView): HTMLElement {
    const block = document.createElement('div');
    block.className = 'mi-article';
    try {
      const result = renderMarkdown(this.source, note.notePath, note.embeds);
      block.innerHTML = DOMPurify.sanitize(result.html, {
        FORBID_TAGS: ['style', 'iframe', 'object', 'form', 'audio', 'video'],
        FORBID_ATTR: ['contenteditable', 'autofocus', 'href', 'xlink:href']
      });
      for (const el of block.querySelectorAll<HTMLElement>('.mermaid')) {
        void drawDiagram(el).then(() => view.requestMeasure()).catch(() => {});
      }
      block.querySelectorAll('img').forEach(img => img.addEventListener('load', () => view.requestMeasure()));
    } catch {
      block.textContent = this.source;
    }
    if (!block.textContent && !block.childElementCount) block.textContent = this.source;
    block.addEventListener('click', event => {
      event.preventDefault();
      const rect = block.getBoundingClientRect();
      const fraction = Math.max(0, Math.min(1, (event.clientY - rect.top) / Math.max(1, rect.height)));
      const lines = this.source.split('\n');
      const index = Math.min(lines.length - 1, Math.floor(fraction * lines.length));
      const offset = lines.slice(0, index + 1).join('\n').length;
      view.dispatch({ selection: { anchor: view.posAtDOM(block) + offset }, scrollIntoView: true });
      view.focus();
    });
    return block;
  }
}

// Leave the active Markdown block as ordinary editable text, including during IME composition.
// Decorations never replace the underlying document or participate in serialization.
function previews(state: EditorState): DecorationSet {
  const ranges: Range<Decoration>[] = [];
  const selection = state.selection.main;
  const root = syntaxTree(state).topNode;
  let cursor = root.firstChild;
  while (cursor) {
    const from = cursor.from;
    let to = cursor.to;
    cursor = cursor.nextSibling;
    if (from === 0 && state.doc.line(1).text === '---' && cursor?.name === 'SetextHeading2') {
      to = cursor.to;
      cursor = cursor.nextSibling;
    }
    if (selection.from <= to && selection.to >= from) continue;
    if (from === to || state.doc.lineAt(from).from !== from || state.doc.lineAt(to).to !== to) continue;
    const source = state.doc.sliceString(from, to);
    ranges.push(Decoration.replace({ block: true, widget: new Preview(source) }).range(from, to));
  }
  return Decoration.set(ranges);
}

const previewField = StateField.define<DecorationSet>({
  create: previews,
  update(old, tr) {
    if (tr.docChanged || syntaxTree(tr.state) !== syntaxTree(tr.startState)) return previews(tr.state);
    if (!tr.selection) return old;
    const before = tr.startState.selection.main, after = tr.state.selection.main;
    if (before.empty && after.empty &&
        tr.state.doc.lineAt(before.head).from === tr.state.doc.lineAt(after.head).from) return old;
    return previews(tr.state);
  },
  provide: field => EditorView.decorations.from(field)
});

function renderNote(raw: string | RenderPayload) {
  if (editor) return;
  note = typeof raw === 'string' ? JSON.parse(raw) : raw;
  setTheme(note.theme || 'light');
  applyTypography(note);
  const state = EditorState.create({
    doc: note.markdown,
    extensions: [
      ...(note.markdown.includes('\r\n') ? [EditorState.lineSeparator.of('\r\n')] : []),
      markdown({ extensions: [GFM] }), history(), keymap.of([...defaultKeymap, ...historyKeymap]),
      EditorView.lineWrapping, placeholder('开始编写 Markdown 笔记…'), previewField,
      EditorView.updateListener.of(update => {
        if (update.docChanged) window.memoIsleBridge?.onEdit?.(update.state.sliceDoc());
      })
    ]
  });
  editor = new EditorView({ state, parent: document.getElementById('editor')! });
}

function command(action: string, snippet: string) {
  if (!editor) return;
  if (action === 'undo') undo(editor);
  else if (action === 'redo') redo(editor);
  else if (action === 'insert') {
    const text = editor.state.toText(snippet.replace(/\r?\n/g, editor.state.lineBreak));
    editor.dispatch({ ...editor.state.replaceSelection(text), scrollIntoView: true, userEvent: 'input' });
  }
  editor.focus();
}

Object.assign(window, { MemoIsleReader: { renderNote, command, setTheme, style: applyTypography } });
window.memoIsleBridge?.onReady?.();
