import { MarkdownWebView } from './MarkdownWebView';
import { webview } from '@kit.ArkWeb';
import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { ThemePalette } from '../common/ThemeManager';

interface ToolbarAction {
  label: string;
  insert: string;
  actionType: 'insert' | 'undo' | 'redo' | 'image' | 'wikilink';
}

const TOOLBAR_ACTIONS: ToolbarAction[] = [
  { label: '撤销', insert: '', actionType: 'undo' },
  { label: '重做', insert: '', actionType: 'redo' },
  { label: 'H2', insert: '\n## ', actionType: 'insert' },
  { label: '加粗', insert: '**文本**', actionType: 'insert' },
  { label: '行内公式', insert: '$x$', actionType: 'insert' },
  { label: '公式块', insert: '\n$$\n\n$$\n', actionType: 'insert' },
  { label: '代码块', insert: '\n```\n\n```\n', actionType: 'insert' },
  { label: '双链', insert: '', actionType: 'wikilink' },
  { label: 'Callout', insert: '\n> [!note]\n> ', actionType: 'insert' },
  { label: '待办', insert: '\n- [ ] ', actionType: 'insert' },
  { label: '插图', insert: '', actionType: 'image' }
];

@Component
export struct MarkdownEditor {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  @Prop content: string = '';
  @Prop notePath: string = '';
  @State live: boolean = false;
  private liveController: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    this.live = this.prefs.live;
  }

  private command(action: string, snippet: string = ''): void {
    void this.liveController.runJavaScript(
      `window.MemoIsleReader?.command(${JSON.stringify(action)}, ${JSON.stringify(snippet)})`
    );
  }

  @Prop palette: ThemePalette = {
    bg: '#FAF8F5',
    surface: '#F2EFE9',
    surfaceElevated: '#FFFFFF',
    border: '#E5E0D6',
    textPrimary: '#1F2328',
    textSecondary: '#656D76',
    accent: '#2E6F6D',
    accentSoft: '#1F2E6F6D',
    danger: '#C53030',
    warning: '#B7791F',
    isDark: false
  };
  @Prop allNoteNames: string[] = [];

  onContentEdited: (newText: string) => void = () => {};
  onPickImage: () => Promise<string> = async () => '';

  @State undoStack: string[] = [];
  @State redoStack: string[] = [];
  @State showWikiPicker: boolean = false;
  @State wikiQuery: string = '';

  private pushHistory(prev: string): void {
    const next = this.undoStack.slice(-39);
    next.push(prev);
    this.undoStack = next;
    this.redoStack = [];
  }

  private applySnippet(snippet: string): void {
    if (this.live) {
      this.command('insert', snippet);
      return;
    }
    this.pushHistory(this.content);
    const updated = this.content + snippet;
    this.content = updated;
    this.onContentEdited(updated);
  }

  private handleUndo(): void {
    if (this.live) { this.command('undo'); return; }
    if (this.undoStack.length === 0) {
      return;
    }
    const prev = this.undoStack[this.undoStack.length - 1];
    this.undoStack = this.undoStack.slice(0, -1);
    this.redoStack = this.redoStack.concat([this.content]);
    this.content = prev;
    this.onContentEdited(prev);
  }

  private handleRedo(): void {
    if (this.live) { this.command('redo'); return; }
    if (this.redoStack.length === 0) {
      return;
    }
    const next = this.redoStack[this.redoStack.length - 1];
    this.redoStack = this.redoStack.slice(0, -1);
    this.undoStack = this.undoStack.concat([this.content]);
    this.content = next;
    this.onContentEdited(next);
  }

  private getFilteredWikiNames(): string[] {
    const q = this.wikiQuery.trim().toLowerCase();
    if (!q) {
      return this.allNoteNames.slice(0, 30);
    }
    return this.allNoteNames
      .filter((name: string) => name.toLowerCase().includes(q))
      .slice(0, 30);
  }

  build() {
    Column() {
      // Edit mode warning strip
      Row() {
        Text(this.live ? '实时预览 · 本地自动保存' : '源码模式 · 本地自动保存')
          .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.palette.textSecondary).layoutWeight(1)
        Button(this.live ? '切换到源码' : '切换到实时预览')
          .fontSize(this.prefs.uiSize - 2).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.palette.accent).backgroundColor(this.palette.accentSoft).height(32)
          .onClick(() => {
            this.undoStack = [];
            this.redoStack = [];
            if (!this.live) this.liveController = new webview.WebviewController();
            this.live = !this.live;
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 6, bottom: 6 })
      .backgroundColor(this.palette.surface)

      if (this.live) {
        MarkdownWebView({
          liveMode: true,
          controller: this.liveController,
          markdown: this.content,
          notePath: this.notePath,
          isDark: this.palette.isDark,
          onEdit: (text: string) => {
            this.content = text;
            this.onContentEdited(text);
          }
        }).layoutWeight(1)
      } else {
        // Source TextArea
        TextArea({ text: this.content, placeholder: '开始编写 Markdown 笔记...' })
          .fontSize(this.prefs.bodySize).fontFamily(this.prefs.bodyFont || 'HarmonyOS Sans')
          .fontColor(this.palette.textPrimary)
          .placeholderColor(this.palette.textSecondary)
          .backgroundColor(this.palette.bg)
          .caretColor(this.palette.accent)
          .padding({ left: 16, right: 16, top: 12, bottom: 20 })
          .width('100%')
          .layoutWeight(1)
          .onChange((val: string) => {
            if (val !== this.content) {
              this.pushHistory(this.content);
              this.content = val;
              this.onContentEdited(val);
            }
          })
      }

      // Optional inline Wikilink candidate bar
      if (this.showWikiPicker) {
        Column() {
          Row() {
            TextInput({ placeholder: '搜索要插入的双链笔记...', text: this.wikiQuery })
              .height(34)
              .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .layoutWeight(1)
              .onChange((v: string) => {
                this.wikiQuery = v;
              })
            Button('关闭')
              .type(ButtonType.Normal)
              .height(32)
              .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontColor(this.palette.textSecondary)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.showWikiPicker = false;
                this.wikiQuery = '';
              })
          }
          .width('100%')
          .padding({ left: 12, right: 8, top: 8, bottom: 6 })

          List() {
            ForEach(this.getFilteredWikiNames(), (name: string) => {
              ListItem() {
                Text(`[[${name}]]`)
                  .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.palette.accent)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .width('100%')
                  .onClick(() => {
                    this.applySnippet(`[[${name}]]`);
                    this.showWikiPicker = false;
                    this.wikiQuery = '';
                  })
              }
            }, (name: string) => name)
          }
          .height(150)
          .width('100%')
        }
        .width('100%')
        .backgroundColor(this.palette.surfaceElevated)
        .border({ width: { top: 1 }, color: this.palette.border })
      }

      Divider().color(this.palette.border)

      // Bottom Markdown quick-insert toolbar
      Scroll() {
        Row({ space: 8 }) {
          ForEach(TOOLBAR_ACTIONS, (item: ToolbarAction) => {
            Button(item.label)
              .type(ButtonType.Capsule)
              .height(32)
              .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontColor(this.palette.textPrimary)
              .backgroundColor(this.palette.surfaceElevated)
              .border({ width: 1, color: this.palette.border })
              .onClick(async () => {
                if (item.actionType === 'undo') {
                  this.handleUndo();
                } else if (item.actionType === 'redo') {
                  this.handleRedo();
                } else if (item.actionType === 'wikilink') {
                  this.showWikiPicker = !this.showWikiPicker;
                } else if (item.actionType === 'image') {
                  const mdImg = await this.onPickImage();
                  if (mdImg) {
                    this.applySnippet(`\n${mdImg}\n`);
                  }
                } else {
                  this.applySnippet(item.insert);
                }
              })
          }, (item: ToolbarAction) => item.label)
        }
        .padding({ left: 12, right: 12, top: 8, bottom: 10 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .backgroundColor(this.palette.surface)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.bg)
  }
}
