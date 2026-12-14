import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { StorageKeys } from '../common/Constants';
import { PathUtils } from '../common/PathUtils';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { FileTreeNode, LinkEdgeRecord, TocItem } from '../models/VaultModels';
import { ConflictItem, ConflictResolution, SyncProgress } from '../models/SyncModels';
import { VaultManager } from '../services/VaultManager';
import { IndexService } from '../services/IndexService';
import { LinkParser } from '../services/LinkParser';
import { AttachmentService } from '../services/AttachmentService';
import { PdfExportService } from '../services/PdfExportService';
import { SyncEngine } from '../services/sync/SyncEngine';
import { FileTreeDrawer } from '../components/FileTreeDrawer';
import { MarkdownWebView, WebLinkClickPayload } from '../components/MarkdownWebView';
import { MarkdownEditor } from '../components/MarkdownEditor';
import { BacklinksSheet } from '../components/BacklinksSheet';
import { ConflictDialog } from '../components/ConflictDialog';
import { NameInputDialog } from '../components/FileActionDialogs';

@Entry
@Component
struct Index {
  @StorageProp(StorageKeys.COLOR_MODE) colorMode: number = 0;
  @StorageProp(StorageKeys.THEME_PREF) themePref: ThemePreference = 'system';
  @StorageLink(StorageKeys.ACTIVE_NOTE_PATH) @Watch('onExternalActiveNoteChanged') activeNotePath: string = '';
  @StorageLink(StorageKeys.PENDING_SCROLL_HEADING) pendingScrollHeading: string = '';
  @StorageProp(StorageKeys.DIRTY_COUNT) dirtyCount: number = 0;
  @StorageProp(StorageKeys.VAULT_VERSION) @Watch('refreshTree') vaultVersion: number = 0;

  @State treeNodes: FileTreeNode[] = [];
  @State allNoteNames: string[] = [];
  @State noteContent: string = '';
  @State isEditMode: boolean = false;
  @State showSidebar: boolean = false;
  @State isTabletWidth: boolean = false;

  @State tocItems: TocItem[] = [];
  @State showTocSheet: boolean = false;
  @State showBacklinksSheet: boolean = false;
  @State backlinks: LinkEdgeRecord[] = [];
  @State outlinks: LinkEdgeRecord[] = [];

  @State isSyncing: boolean = false;
  @State syncBannerText: string = '';
  @State conflictQueue: ConflictItem[] = [];

  private webController: webview.WebviewController | null = null;
  private saveDebounceTimer: number = -1;
  private conflictDialogCtrl: CustomDialogController | null = null;
  private nameDialogCtrl: CustomDialogController | null = null;

  private getPalette(): ThemePalette {
    return ThemeManager.getPalette(this.colorMode, this.themePref);
  }

  aboutToAppear(): void {
    this.refreshTree();
    if (!this.activeNotePath) {
      const notes = VaultManager.getInstance().listMarkdownFiles();
      if (notes.length > 0) {
        this.openNote(notes[0]);
      }
    } else {
      this.loadNoteFromDisk(this.activeNotePath);
    }
  }

  // Intercept system back gesture so back closes sheets/file drawer before exiting app
  onBackPress(): boolean {
    if (this.showTocSheet) {
      this.showTocSheet = false;
      return true;
    }
    if (this.showBacklinksSheet) {
      this.showBacklinksSheet = false;
      return true;
    }
    if (!this.isTabletWidth && this.showSidebar) {
      this.setSidebarVisible(false);
      return true;
    }
    if (this.isEditMode) {
      this.flushPendingEdit();
      this.isEditMode = false;
      return true;
    }
    return false;
  }

  private setSidebarVisible(visible: boolean): void {
    animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
      this.showSidebar = visible;
    });
  }

  private onExternalActiveNoteChanged(): void {
    if (this.activeNotePath) {
      this.isEditMode = false;
      this.loadNoteFromDisk(this.activeNotePath);
      if (!this.isTabletWidth) {
        this.showSidebar = false;
      }
    }
  }

  private refreshTree(): void {
    const vault = VaultManager.getInstance();
    const dirtySet = SyncEngine.getInstance().getDirtyPaths();
    this.treeNodes = vault.buildFileTree(dirtySet, false);
    this.allNoteNames = vault.listMarkdownFiles().map((p: string) => PathUtils.stem(p));
  }

  private openNote(relPath: string, heading: string = ''): void {
    this.flushPendingEdit();
    this.isEditMode = false;
    this.pendingScrollHeading = heading;
    this.activeNotePath = relPath;
    this.loadNoteFromDisk(relPath);
    if (!this.isTabletWidth) {
      this.setSidebarVisible(false);
    }
  }

  private loadNoteFromDisk(relPath: string): void {
    const vault = VaultManager.getInstance();
    if (!relPath || !vault.exists(relPath)) {
      this.noteContent = '';
      return;
    }
    try {
      this.noteContent = vault.readText(relPath);
      void this.refreshLinksForActiveNote();
    } catch {
      this.noteContent = '';
    }
  }

  private async refreshLinksForActiveNote(): Promise<void> {
    if (!this.activeNotePath) {
      this.backlinks = [];
      this.outlinks = [];
      return;
    }
    const idx = IndexService.getInstance();
    this.backlinks = await idx.getBacklinks(this.activeNotePath);
    this.outlinks = await idx.getOutlinks(this.activeNotePath);
  }

  private handleContentEdited(newText: string): void {
    this.noteContent = newText;
    if (this.saveDebounceTimer !== -1) {
      clearTimeout(this.saveDebounceTimer);
    }
    const targetPath = this.activeNotePath;
    this.saveDebounceTimer = setTimeout(() => {
      this.saveDebounceTimer = -1;
      if (targetPath) {
        VaultManager.getInstance().writeText(targetPath, newText);
        SyncEngine.getInstance().markLocalModified(targetPath);
        void IndexService.getInstance().indexNote(targetPath);
      }
    }, 400);
  }

  private flushPendingEdit(): void {
    if (this.saveDebounceTimer !== -1 && this.activeNotePath) {
      clearTimeout(this.saveDebounceTimer);
      this.saveDebounceTimer = -1;
      VaultManager.getInstance().writeText(this.activeNotePath, this.noteContent);
      SyncEngine.getInstance().markLocalModified(this.activeNotePath);
      void IndexService.getInstance().indexNote(this.activeNotePath);
    }
  }

  private handleWebLinkClick(payload: WebLinkClickPayload): void {
    const allNotes = VaultManager.getInstance().listMarkdownFiles();
    const resolved = LinkParser.resolveTargetNote(payload.target, this.activeNotePath, allNotes);
    if (resolved) {
      this.openNote(resolved, payload.heading);
    } else {
      promptAction.showToast({ message: `未找到链接笔记: ${payload.target}` });
    }
  }

  private async triggerSync(): Promise<void> {
    this.flushPendingEdit();
    const engine = SyncEngine.getInstance();
    if (!engine.isConfigured()) {
      void router.pushUrl({ url: 'pages/SyncConfigPage' });
      return;
    }
    this.isSyncing = true;
    this.syncBannerText = '正在连接 Gitee...';
    const res = await engine.sync(false, (prog: SyncProgress) => {
      this.syncBannerText = prog.message;
    });
    this.isSyncing = false;
    this.syncBannerText = '';
    this.refreshTree();
    if (this.activeNotePath && VaultManager.getInstance().exists(this.activeNotePath)) {
      this.loadNoteFromDisk(this.activeNotePath);
    }

    if (res.errorMessage) {
      promptAction.showToast({ message: res.errorMessage, duration: 3000 });
    } else {
      promptAction.showToast({
        message: `同步完成：拉取 ${res.pulledCount}，推送 ${res.pushedCount}`,
        duration: 2500
      });
    }

    if (res.conflicts.length > 0) {
      this.conflictQueue = res.conflicts;
      this.showNextConflict();
    }
  }

  private showNextConflict(): void {
    if (this.conflictQueue.length === 0) {
      this.refreshTree();
      if (this.activeNotePath) {
        this.loadNoteFromDisk(this.activeNotePath);
      }
      return;
    }
    const item = this.conflictQueue[0];
    this.conflictDialogCtrl = new CustomDialogController({
      builder: ConflictDialog({
        conflict: item,
        palette: this.getPalette(),
        onResolve: async (choice: ConflictResolution) => {
          try {
            await SyncEngine.getInstance().resolveConflict(item, choice);
            promptAction.showToast({ message: `已处理冲突: ${PathUtils.basename(item.path)}` });
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            promptAction.showToast({ message: `冲突处理失败: ${msg}` });
          }
          this.conflictQueue = this.conflictQueue.slice(1);
          this.showNextConflict();
        }
      }),
      autoCancel: false,
      customStyle: true
    });
    this.conflictDialogCtrl.open();
  }

  private promptCreateNote(parentFolder: string): void {
    this.nameDialogCtrl = new CustomDialogController({
      builder: NameInputDialog({
        title: parentFolder ? `在「${parentFolder}」新建笔记` : '新建笔记',
        placeholder: '输入笔记标题（无需 .md 后缀）',
        initialValue: '',
        confirmLabel: '创建',
        palette: this.getPalette(),
        onConfirm: (rawName: string) => {
          const clean = rawName.endsWith('.md') ? rawName : `${rawName}.md`;
          const relPath = parentFolder ? `${parentFolder}/${clean}` : clean;
          VaultManager.getInstance().writeText(relPath, `# ${PathUtils.stem(clean)}\n\n`);
          SyncEngine.getInstance().markLocalModified(relPath);
          void IndexService.getInstance().indexNote(relPath);
          this.refreshTree();
          this.openNote(relPath);
          this.isEditMode = true;
        }
      }),
      autoCancel: true,
      customStyle: true
    });
    this.nameDialogCtrl.open();
  }

  private promptCreateFolder(parentFolder: string): void {
    this.nameDialogCtrl = new CustomDialogController({
      builder: NameInputDialog({
        title: parentFolder ? `在「${parentFolder}」新建文件夹` : '新建文件夹',
        placeholder: '输入文件夹名称',
        initialValue: '',
        confirmLabel: '创建',
        palette: this.getPalette(),
        onConfirm: (folderName: string) => {
          const relPath = parentFolder ? `${parentFolder}/${folderName}` : folderName;
          VaultManager.getInstance().createFolder(relPath);
          this.refreshTree();
        }
      }),
      autoCancel: true,
      customStyle: true
    });
    this.nameDialogCtrl.open();
  }

  private promptRenameNode(node: FileTreeNode): void {
    this.nameDialogCtrl = new CustomDialogController({
      builder: NameInputDialog({
        title: '重命名',
        placeholder: '输入新名称',
        initialValue: node.name,
        confirmLabel: '保存',
        palette: this.getPalette(),
        onConfirm: (newName: string) => {
          const parent = PathUtils.dirname(node.path);
          const finalName = node.isDirectory
            ? newName
            : (newName.endsWith('.md') ? newName : `${newName}.md`);
          const newRel = parent ? `${parent}/${finalName}` : finalName;
          try {
            VaultManager.getInstance().renamePath(node.path, newRel);
            if (!node.isDirectory) {
              SyncEngine.getInstance().markLocalDeleted(node.path);
              SyncEngine.getInstance().markLocalModified(newRel);
              void IndexService.getInstance().removeNoteFromIndex(node.path);
              void IndexService.getInstance().indexNote(newRel);
              if (this.activeNotePath === node.path) {
                this.activeNotePath = newRel;
              }
            }
            this.refreshTree();
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            promptAction.showToast({ message: `重命名失败: ${msg}` });
          }
        }
      }),
      autoCancel: true,
      customStyle: true
    });
    this.nameDialogCtrl.open();
  }

  private confirmDeleteNode(node: FileTreeNode): void {
    AlertDialog.show({
      title: '确认删除',
      message: `确定删除「${node.name}」吗？删除将在下次同步时同步至远端。`,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '删除',
        fontColor: this.getPalette().danger,
        action: () => {
          try {
            VaultManager.getInstance().deletePath(node.path);
            if (!node.isDirectory) {
              SyncEngine.getInstance().markLocalDeleted(node.path);
              void IndexService.getInstance().removeNoteFromIndex(node.path);
              if (this.activeNotePath === node.path) {
                this.activeNotePath = '';
                this.noteContent = '';
              }
            }
            this.refreshTree();
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            promptAction.showToast({ message: `删除失败: ${msg}` });
          }
        }
      }
    });
  }

  private delayMs(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      setTimeout(() => resolve(), ms);
    });
  }

  private async exportCurrentNoteToPdf(shareMode: boolean): Promise<void> {
    if (this.isEditMode) {
      promptAction.showToast({ message: '请先点击右上角书本图标切回阅读模式再导出 PDF' });
      return;
    }
    if (!this.webController || !this.activeNotePath) {
      promptAction.showToast({ message: '当前没有可导出的笔记' });
      return;
    }
    const ctrl = this.webController;
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      await ctrl.runJavaScript('window.MemoIsleReader && window.MemoIsleReader.prepareForPrint(true)');
      await this.delayMs(140);
      const pdfBuf = await PdfExportService.generatePdfBuffer(ctrl);

      const baseName = PathUtils.stem(this.activeNotePath) || '知屿笔记';
      if (shareMode) {
        await PdfExportService.sharePdf(ctx, pdfBuf, `${baseName}.pdf`);
      } else {
        const saved = await PdfExportService.savePdfToUserFiles(ctx, pdfBuf, `${baseName}.pdf`);
        if (saved) {
          promptAction.showToast({ message: 'PDF 已保存到系统文件' });
        }
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      promptAction.showToast({ message: `导出 PDF 失败: ${msg}`, duration: 3500 });
    } finally {
      try {
        await ctrl.runJavaScript('window.MemoIsleReader && window.MemoIsleReader.restoreAfterPrint()');
      } catch {
        // Ignore restore failure
      }
    }
  }

  @Builder
  MoreOptionsMenu() {
    Menu() {
      MenuItem({ content: `文章大纲 (${this.tocItems.length})` })
        .onClick(() => {
          this.showTocSheet = true;
        })
      MenuItem({ content: `出链与反链 (${this.backlinks.length}/${this.outlinks.length})` })
        .onClick(() => {
          void this.refreshLinksForActiveNote();
          this.showBacklinksSheet = true;
        })
      MenuItem({ content: '关系图谱' })
        .onClick(() => {
          void router.pushUrl({ url: 'pages/GraphPage' });
        })
      MenuItem({ content: '导出 PDF 到文件' })
        .onClick(() => {
          void this.exportCurrentNoteToPdf(false);
        })
      MenuItem({ content: '导出并分享 PDF' })
        .onClick(() => {
          void this.exportCurrentNoteToPdf(true);
        })
      MenuItem({ content: '立即同步仓库' })
        .onClick(() => {
          void this.triggerSync();
        })
      MenuItem({ content: 'Gitee 同步配置' })
        .onClick(() => {
          void router.pushUrl({ url: 'pages/SyncConfigPage' });
        })
      MenuItem({ content: '应用设置' })
        .onClick(() => {
          void router.pushUrl({ url: 'pages/SettingsPage' });
        })
    }
  }

  @Builder
  TocModalContent() {
    Column() {
      Row() {
        Text('文章大纲')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.getPalette().textPrimary)
          .layoutWeight(1)
        Button('关闭')
          .type(ButtonType.Capsule)
          .height(30)
          .fontSize(12)
          .fontColor(this.getPalette().textSecondary)
          .backgroundColor(this.getPalette().surface)
          .onClick(() => {
            this.showTocSheet = false;
          })
      }
      .width('100%')
      .padding({ left: 18, right: 14, top: 14, bottom: 10 })

      Divider().color(this.getPalette().border)

      List() {
        ForEach(this.tocItems, (item: TocItem) => {
          ListItem() {
            Text(item.text)
              .fontSize(item.level <= 2 ? 15 : 13)
              .fontWeight(item.level === 1 ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.getPalette().textPrimary)
              .padding({ left: 16 + (item.level - 1) * 14, right: 16, top: 10, bottom: 10 })
              .width('100%')
              .onClick(() => {
                this.showTocSheet = false;
                if (this.webController) {
                  const idJson = JSON.stringify(item.id);
                  void this.webController.runJavaScript(
                    `window.MemoIsleReader && window.MemoIsleReader.scrollToHeading(${idJson})`
                  );
                }
              })
          }
        }, (item: TocItem) => item.id)
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('60%')
    .backgroundColor(this.getPalette().bg)
    .borderRadius({ topLeft: 20, topRight: 20 })
  }

  @Builder
  FileDrawerContent(showClose: boolean) {
    FileTreeDrawer({
      nodes: this.treeNodes,
      activePath: this.activeNotePath,
      palette: this.getPalette(),
      dirtyCount: this.dirtyCount,
      isSyncing: this.isSyncing,
      showCloseButton: showClose,
      onSelectNote: (path: string) => this.openNote(path),
      onCloseDrawer: () => this.setSidebarVisible(false),
      onCreateNote: (folder: string) => this.promptCreateNote(folder),
      onCreateFolder: (folder: string) => this.promptCreateFolder(folder),
      onRenameNode: (node: FileTreeNode) => this.promptRenameNode(node),
      onDeleteNode: (node: FileTreeNode) => this.confirmDeleteNode(node),
      onTriggerSync: () => {
        void this.triggerSync();
      },
      onOpenSearch: () => {
        void router.pushUrl({ url: 'pages/SearchPage' });
      },
      onOpenGraph: () => {
        void router.pushUrl({ url: 'pages/GraphPage' });
      },
      onOpenSettings: () => {
        void router.pushUrl({ url: 'pages/SettingsPage' });
      }
    })
  }

  @Builder
  MainWorkspacePane() {
    Column() {
      // Top Navigation Bar (Obsidian-inspired clean icon rhythm)
      Row({ space: 6 }) {
        // Left: Open full-screen file browser
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_menu'))
            .width(20)
            .height(20)
            .fillColor(this.getPalette().textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.setSidebarVisible(!this.showSidebar);
        })

        // Center: Note Title & Folder Path
        Column() {
          Text(this.activeNotePath ? PathUtils.stem(this.activeNotePath) : '知屿')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getPalette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.activeNotePath) {
            Text(PathUtils.dirname(this.activeNotePath) || '根目录')
              .fontSize(11)
              .fontColor(this.getPalette().textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // Right 1: Search icon
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_search'))
            .width(19)
            .height(19)
            .fillColor(this.getPalette().textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          void router.pushUrl({ url: 'pages/SearchPage' });
        })

        // Right 2: Book / Pen icon toggle (Read <-> Edit)
        if (this.activeNotePath) {
          Button({ type: ButtonType.Circle }) {
            Image(this.isEditMode ? $r('app.media.ic_read_book') : $r('app.media.ic_edit_pen'))
              .width(19)
              .height(19)
              .fillColor(this.isEditMode ? '#FFFFFF' : this.getPalette().accent)
          }
          .width(36)
          .height(36)
          .backgroundColor(this.isEditMode ? this.getPalette().accent : this.getPalette().accentSoft)
          .onClick(() => {
            if (this.isEditMode) {
              this.flushPendingEdit();
            }
            this.isEditMode = !this.isEditMode;
          })
        }

        // Right 3: More menu
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_more'))
            .width(20)
            .height(20)
            .fillColor(this.getPalette().textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(Color.Transparent)
        .bindMenu(this.MoreOptionsMenu())
      }
      .width('100%')
      .height(54)
      .padding({ left: 8, right: 8 })
      .backgroundColor(this.getPalette().bg)

      Divider().color(this.getPalette().border)

      // Sync progress strip
      if (this.isSyncing && this.syncBannerText) {
        Row({ space: 8 }) {
          LoadingProgress().width(16).height(16).color(this.getPalette().accent)
          Text(this.syncBannerText)
            .fontSize(12)
            .fontColor(this.getPalette().accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 6, bottom: 6 })
        .backgroundColor(this.getPalette().accentSoft)
      }

      // Main Content Viewport
      Stack() {
        if (this.isEditMode) {
          MarkdownEditor({
            content: $noteContent,
            palette: this.getPalette(),
            allNoteNames: this.allNoteNames,
            onContentEdited: (text: string) => this.handleContentEdited(text),
            onPickImage: async (): Promise<string> => {
              try {
                const res = await AttachmentService.pickAndSaveImage(this.activeNotePath);
                if (res) {
                  SyncEngine.getInstance().markLocalModified(res.relativeVaultPath);
                  promptAction.showToast({ message: '图片已保存至 ./assets' });
                  return res.markdownSnippet;
                }
              } catch (err) {
                const msg = err instanceof Error ? err.message : String(err);
                promptAction.showToast({ message: `插入图片失败: ${msg}` });
              }
              return '';
            }
          })
        } else {
          MarkdownWebView({
            markdown: this.noteContent,
            notePath: this.activeNotePath,
            isDark: this.getPalette().isDark,
            scrollToHeading: this.pendingScrollHeading,
            onLinkClick: (payload: WebLinkClickPayload) => this.handleWebLinkClick(payload),
            onTocReady: (toc: TocItem[]) => {
              this.tocItems = toc;
            },
            onControllerReady: (ctrl: webview.WebviewController) => {
              this.webController = ctrl;
            }
          })
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
    .parallelGesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 35 })
        .onActionEnd((event: GestureEvent) => {
          // Horizontal swipe in read mode opens full-screen file browser on phone
          if (
            !this.isTabletWidth &&
            !this.isEditMode &&
            !this.showSidebar &&
            Math.abs(event.offsetX) > 75 &&
            Math.abs(event.offsetY) < 55
          ) {
            this.setSidebarVisible(true);
          }
        })
    )
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.isTabletWidth) {
        // Tablet Split Layout
        Row() {
          if (this.showSidebar) {
            Column() {
              this.FileDrawerContent(false)
            }
            .width(300)
            .height('100%')
            Divider().vertical(true).color(this.getPalette().border)
          }
          Column() {
            this.MainWorkspacePane()
          }
          .layoutWeight(1)
          .height('100%')
        }
        .width('100%')
        .height('100%')
      } else {
        // Phone Full-Screen Stack Layout (No awkward half-peek!)
        Stack() {
          this.MainWorkspacePane()

          if (this.showSidebar) {
            Column() {
              this.FileDrawerContent(true)
            }
            .width('100%')
            .height('100%')
            .transition(TransitionEffect.move(TransitionEdge.START))
          }
        }
        .width('100%')
        .height('100%')
      }

      // Bottom Backlinks Sheet Overlay
      if (this.showBacklinksSheet) {
        Column() {
          Blank().onClick(() => {
            this.showBacklinksSheet = false;
          })
          BacklinksSheet({
            backlinks: this.backlinks,
            outlinks: this.outlinks,
            palette: this.getPalette(),
            onSelectNote: (path: string) => {
              this.showBacklinksSheet = false;
              this.openNote(path);
            },
            onClose: () => {
              this.showBacklinksSheet = false;
            }
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
      }

      // Bottom TOC Sheet Overlay
      if (this.showTocSheet) {
        Column() {
          Blank().onClick(() => {
            this.showTocSheet = false;
          })
          this.TocModalContent()
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
    .onAreaChange((_oldVal, newVal) => {
      const w = Number(newVal.width);
      const nextTablet = w >= 720;
      if (nextTablet !== this.isTabletWidth) {
        this.isTabletWidth = nextTablet;
        this.showSidebar = nextTablet;
      }
    })
  }
}
