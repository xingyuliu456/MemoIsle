import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { GlassSurface } from '../common/GlassSurface';
import { StorageKeys } from '../common/Constants';
import { PathUtils } from '../common/PathUtils';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { FileTreeNode, LinkEdgeRecord, TocItem } from '../models/VaultModels';
import { ConflictItem, ConflictResolution, SyncProgress } from '../models/SyncModels';
import { VaultSession } from '../services/VaultSession';
import { VaultPicker } from '../components/VaultPicker';
import { VaultManager } from '../services/VaultManager';
import { IndexService } from '../services/IndexService';
import { LinkParser } from '../services/LinkParser';
import { AttachmentService } from '../services/AttachmentService';
import { PdfExportService } from '../services/PdfExportService';
import { SyncEngine } from '../services/sync/SyncEngine';
import { FileTreeDrawer } from '../components/FileTreeDrawer';
import { OutlineDrawer } from '../components/OutlineDrawer';
import { MarkdownWebView, WebLinkClickPayload } from '../components/MarkdownWebView';
import { MarkdownEditor } from '../components/MarkdownEditor';
import { ConflictDialog } from '../components/ConflictDialog';
import { NameInputDialog } from '../components/FileActionDialogs';

@Entry
@Component
struct Index {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  @StorageProp(StorageKeys.COLOR_MODE) colorMode: number = 0;
  @StorageProp(StorageKeys.THEME_PREF) themePref: ThemePreference = 'system';
  @StorageProp(StorageKeys.READ_ONLY_MODE) @Watch('onReadOnlyChanged') readOnlyMode: boolean = false;
  @StorageLink(StorageKeys.ACTIVE_NOTE_PATH) @Watch('onExternalActiveNoteChanged') activeNotePath: string = '';
  @StorageLink(StorageKeys.PENDING_SCROLL_HEADING) pendingScrollHeading: string = '';
  @StorageProp(StorageKeys.DIRTY_COUNT) dirtyCount: number = 0;
  @StorageProp(StorageKeys.VAULT_VERSION) @Watch('refreshTree') vaultVersion: number = 0;

  @StorageProp(StorageKeys.READER_VERSION) @Watch('reloadReader') readerVersion: number = 0;
  @State vaultId: string = VaultSession.current().id;
  @State vaultName: string = VaultSession.current().name;
  @State @Watch('saveExpansion') expandedFolders: string[] = VaultSession.current().expanded.slice();
  private vaultDialog: CustomDialogController | null = null;
  @State treeNodes: FileTreeNode[] = [];
  @State fileCount: number = 0;
  @State folderCount: number = 0;
  @State allNoteNames: string[] = [];
  @State noteContent: string = '';
  @State isEditMode: boolean = false;
  @State showSidebar: boolean = false;
  @State isTabletWidth: boolean = false;

  @State tocItems: TocItem[] = [];
  @State showOutlineDrawer: boolean = false;
  @State outlineInitialTab: number = 0;
  @State backlinks: LinkEdgeRecord[] = [];
  @State outlinks: LinkEdgeRecord[] = [];

  @State isSyncing: boolean = false;
  @State syncBannerText: string = '';
  @State conflictQueue: ConflictItem[] = [];

  private readerSwipeBlocked: boolean = false;
  @State exporting: boolean = false;
  private printPath: string = '';
  private printContent: string = '';
  private printController: webview.WebviewController | null = null;
  private printReady: (() => void) | null = null;
  private webController: webview.WebviewController | null = null;
  private saveDebounceTimer: number = -1;
  private conflictDialogCtrl: CustomDialogController | null = null;
  private nameDialogCtrl: CustomDialogController | null = null;

  private getPalette(): ThemePalette {
    return ThemeManager.getPalette(this.colorMode, this.themePref, this.prefs.accent);
  }

  private pendingEditPath: string = '';

  private useDefaultView(): void {
    this.isEditMode = !!this.activeNotePath && !this.readOnlyMode && this.prefs.editFirst;
  }

  onPageHide(): void {
    this.flushPendingEdit();
  }

  aboutToDisappear(): void {
    this.flushPendingEdit();
  }

  aboutToAppear(): void {
    this.refreshTree();
    this.ensureValidActiveNote();
    this.useDefaultView();
  }

  onPageShow(): void {
    if (this.readOnlyMode && this.isEditMode) {
      this.flushPendingEdit();
      this.isEditMode = false;
    }
    this.refreshTree();
    this.ensureValidActiveNote();
  }

  private reloadReader(): void {
    if (!this.isEditMode && this.saveDebounceTimer === -1) {
      this.loadNoteFromDisk(this.activeNotePath);
    }
  }

  private saveExpansion(): void {
    const info = VaultSession.current();
    try {
      VaultSession.update(info.id, info.readOnly, this.expandedFolders);
    } catch {
      promptAction.showToast({ message: '未能保存文件树展开状态' });
    }
  }

  private manageVaults(): void {
    this.flushPendingEdit();
    this.isEditMode = false;
    let busy = false;
    this.vaultDialog = new CustomDialogController({
      builder: VaultPicker({
        onBusyChange: (value: boolean) => { busy = value; },
        palette: this.getPalette(),
        onRename: (name: string) => { this.vaultName = name; },
        onSwitched: () => {
          this.vaultId = VaultSession.current().id;
          this.vaultName = VaultSession.current().name;
          this.expandedFolders = VaultSession.current().expanded.slice();
          this.noteContent = '';
          this.tocItems = [];
          this.outlinks = [];
          this.backlinks = [];
          this.conflictQueue = [];
          this.showOutlineDrawer = false;
          this.refreshTree();
          this.ensureValidActiveNote();
          this.useDefaultView();
          this.showSidebar = true;
        }
      }),
      autoCancel: true,
      onWillDismiss: (action: DismissDialogAction) => {
        if (!busy) {
          action.dismiss();
        }
      },
      customStyle: true
    });
    this.vaultDialog.open();
  }

  private onReadOnlyChanged(): void {
    if (this.readOnlyMode && this.isEditMode) {
      this.flushPendingEdit();
      this.isEditMode = false;
    }
  }

  private ensureValidActiveNote(): void {
    const vault = VaultManager.getInstance();
    if (!this.activeNotePath || !vault.exists(this.activeNotePath)) {
      const notes = vault.listMarkdownFiles();
      if (notes.length > 0) {
        this.openNote(notes[0]);
      } else {
        this.activeNotePath = '';
        this.noteContent = '';
      }
    } else if (!this.noteContent) {
      this.loadNoteFromDisk(this.activeNotePath);
    }
  }

  // Intercept system back gesture so back closes drawers before exiting app
  onBackPress(): boolean {
    if (this.exporting) {
      return true;
    }
    if (this.showOutlineDrawer) {
      this.setOutlineVisible(false);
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
      if (visible) {
        this.showOutlineDrawer = false;
      }
      this.showSidebar = visible;
    });
  }

  private setOutlineVisible(visible: boolean, tab: number = 0): void {
    if (visible) {
      if (this.isEditMode) {
        this.flushPendingEdit();
        this.isEditMode = false;
      }
      this.outlineInitialTab = tab;
      void this.refreshLinksForActiveNote();
    }
    animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
      if (visible && !this.isTabletWidth) {
        this.showSidebar = false;
      }
      this.showOutlineDrawer = visible;
    });
  }

  private handleReaderSwipe(direction: 'left' | 'right'): void {
    if (this.isEditMode) {
      return;
    }
    if (direction === 'right') {
      if (!this.isTabletWidth && !this.showSidebar && !this.showOutlineDrawer) {
        this.setSidebarVisible(true);
      }
    } else if (direction === 'left') {
      if (!this.showOutlineDrawer && (!this.showSidebar || this.isTabletWidth)) {
        this.setOutlineVisible(true, 0);
      }
    }
  }

  private scrollToHeading(headingId: string): void {
    this.setOutlineVisible(false);
    if (this.webController) {
      const idJson = JSON.stringify(headingId);
      void this.webController.runJavaScript(
        `window.MemoIsleReader && window.MemoIsleReader.scrollToHeading(${idJson})`
      );
    }
  }

  private scrollToSearchMatch(query: string, matchIndex: number): void {
    this.setOutlineVisible(false);
    if (this.webController) {
      const qJson = JSON.stringify(query);
      void this.webController.runJavaScript(
        `window.MemoIsleReader && window.MemoIsleReader.scrollToSearchMatch(${qJson}, ${matchIndex})`
      );
    }
  }

  private onExternalActiveNoteChanged(): void {
    this.flushPendingEdit();
    this.useDefaultView();
    if (this.activeNotePath) {
      this.loadNoteFromDisk(this.activeNotePath);
      if (!this.isTabletWidth) {
        this.showSidebar = false;
      }
    }
  }

  private refreshTree(): void {
    const vault = VaultManager.getInstance();
    const dirtySet = SyncEngine.getInstance().getDirtyPaths();
    const built = vault.buildFileTree(dirtySet, false);
    const stats = vault.countTreeStats(built);
    this.treeNodes = built;
    this.fileCount = stats.fileCount;
    this.folderCount = stats.folderCount;
    this.allNoteNames = vault.listMarkdownFiles().map((p: string) => PathUtils.stem(p));
  }

  private openNote(relPath: string, heading: string = ''): void {
    this.flushPendingEdit();
    this.isEditMode = false;
    this.pendingScrollHeading = heading;
    this.activeNotePath = relPath;
    this.loadNoteFromDisk(relPath);
    if (!heading) this.useDefaultView();
    else this.isEditMode = false;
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
      VaultSession.rememberView(VaultSession.current().id, relPath);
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
    const path = this.activeNotePath;
    const back = await idx.getBacklinks(path);
    const out = await idx.getOutlinks(path);
    if (idx === IndexService.getInstance() && path === this.activeNotePath) {
      this.backlinks = back;
      this.outlinks = out;
    }
  }

  private handleContentEdited(newText: string): void {
    if (this.readOnlyMode) {
      return;
    }
    this.noteContent = newText;
    if (this.saveDebounceTimer !== -1) {
      clearTimeout(this.saveDebounceTimer);
    }
    this.pendingEditPath = this.activeNotePath;
    this.saveDebounceTimer = setTimeout(() => this.flushPendingEdit(), 400);
  }

  private flushPendingEdit(): void {
    if (this.saveDebounceTimer === -1) return;
    clearTimeout(this.saveDebounceTimer);
    this.saveDebounceTimer = -1;
    const path = this.pendingEditPath;
    if (path) {
      VaultManager.getInstance().writeText(path, this.noteContent);
      SyncEngine.getInstance().markLocalModified(path);
      void IndexService.getInstance().indexNote(path);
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
    this.isEditMode = false;
    const engine = SyncEngine.getInstance();
    if (!engine.isConfigured()) {
      void router.pushUrl({ url: 'pages/SyncConfigPage' });
      return;
    }
    this.isSyncing = true;
    this.syncBannerText = this.readOnlyMode ? '正在拉取远端更新（只读模式）...' : '正在连接远端...';
    const res = await engine.sync(this.readOnlyMode, (prog: SyncProgress) => {
      this.syncBannerText = prog.message;
    });
    this.isSyncing = false;
    this.syncBannerText = '';
    this.refreshTree();
    if (this.activeNotePath && VaultManager.getInstance().exists(this.activeNotePath)) {
      this.loadNoteFromDisk(this.activeNotePath);
    } else {
      this.ensureValidActiveNote();
    }

    if (res.errorMessage) {
      promptAction.showToast({ message: res.errorMessage, duration: 3000 });
    } else if (this.readOnlyMode) {
      promptAction.showToast({
        message: res.conflicts.length ? `只读拉取完成，保留 ${res.conflicts.length} 个冲突文件` :
          `只读拉取完成：更新 ${res.pulledCount} 项`,
        duration: 2500
      });
    } else {
      promptAction.showToast({
        message: `同步完成：拉取 ${res.pulledCount}，推送 ${res.pushedCount}`,
        duration: 2500
      });
    }

    if (!this.readOnlyMode && res.conflicts.length > 0) {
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
    if (this.readOnlyMode) {
      return;
    }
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
          try {
            VaultManager.getInstance().writeText(relPath, `# ${PathUtils.stem(clean)}\n\n`);
            SyncEngine.getInstance().markLocalModified(relPath);
            void IndexService.getInstance().indexNote(relPath);
            this.refreshTree();
            this.openNote(relPath);
            this.isEditMode = true;
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            promptAction.showToast({ message: `创建笔记失败: ${msg}` });
          }
        }
      }),
      autoCancel: true,
      customStyle: true
    });
    this.nameDialogCtrl.open();
  }

  private promptCreateFolder(parentFolder: string): void {
    if (this.readOnlyMode) {
      return;
    }
    this.nameDialogCtrl = new CustomDialogController({
      builder: NameInputDialog({
        title: parentFolder ? `在「${parentFolder}」新建文件夹` : '新建文件夹',
        placeholder: '输入文件夹名称',
        initialValue: '',
        confirmLabel: '创建',
        palette: this.getPalette(),
        onConfirm: (folderName: string) => {
          const relPath = parentFolder ? `${parentFolder}/${folderName}` : folderName;
          try {
            VaultManager.getInstance().createFolder(relPath);
            this.refreshTree();
            promptAction.showToast({ message: `已创建文件夹「${folderName}」` });
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            promptAction.showToast({ message: `创建文件夹失败: ${msg}` });
          }
        }
      }),
      autoCancel: true,
      customStyle: true
    });
    this.nameDialogCtrl.open();
  }

  private promptRenameNode(node: FileTreeNode): void {
    if (this.readOnlyMode) {
      return;
    }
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
            const vault = VaultManager.getInstance();
            const oldChildFiles = node.isDirectory ? vault.listFilesUnder(node.path) : [];
            this.flushPendingEdit();
            vault.renamePath(node.path, newRel);
            if (node.isDirectory) {
              this.expandedFolders = this.expandedFolders.map((p: string) =>
                p === node.path || p.startsWith(node.path + '/') ? newRel + p.slice(node.path.length) : p);
            }
            if (!node.isDirectory) {
              SyncEngine.getInstance().markLocalDeleted(node.path);
              SyncEngine.getInstance().markLocalModified(newRel);
              void IndexService.getInstance().removeNoteFromIndex(node.path);
              void IndexService.getInstance().indexNote(newRel);
              if (this.activeNotePath === node.path) {
                this.activeNotePath = newRel;
              }
            } else {
              const prefix = `${node.path}/`;
              for (let i = 0; i < oldChildFiles.length; i++) {
                const oldP = oldChildFiles[i];
                const newP = oldP.startsWith(prefix) ? `${newRel}/${oldP.slice(prefix.length)}` : oldP;
                SyncEngine.getInstance().markLocalDeleted(oldP);
                SyncEngine.getInstance().markLocalModified(newP);
                void IndexService.getInstance().removeNoteFromIndex(oldP);
                if (PathUtils.isMarkdownFile(newP)) {
                  void IndexService.getInstance().indexNote(newP);
                }
              }
              if (this.activeNotePath.startsWith(prefix)) {
                this.activeNotePath = `${newRel}/${this.activeNotePath.slice(prefix.length)}`;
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
    if (this.readOnlyMode) {
      return;
    }
    AlertDialog.show({
      title: '确认删除',
      message: node.isDirectory
        ? `确定删除文件夹「${node.name}」及其全部内容吗？删除将立即生效并在下次同步时同步至远端。`
        : `确定删除「${node.name}」吗？删除将立即生效并在下次同步时同步至远端。`,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '删除',
        fontColor: this.getPalette().danger,
        action: () => {
          try {
            const vault = VaultManager.getInstance();
            if (node.isDirectory) {
              const nestedFiles = vault.listFilesUnder(node.path);
              for (let i = 0; i < nestedFiles.length; i++) {
                const fp = nestedFiles[i];
                SyncEngine.getInstance().markLocalDeleted(fp);
                if (PathUtils.isMarkdownFile(fp)) {
                  void IndexService.getInstance().removeNoteFromIndex(fp);
                }
              }
              this.flushPendingEdit();
              vault.deletePath(node.path);
              this.expandedFolders = this.expandedFolders.filter((p: string) =>
                p !== node.path && !p.startsWith(node.path + '/'));
              if (this.activeNotePath === node.path || this.activeNotePath.startsWith(`${node.path}/`)) {
                this.activeNotePath = '';
                this.noteContent = '';
              }
            } else {
              this.flushPendingEdit();
              vault.deletePath(node.path);
              SyncEngine.getInstance().markLocalDeleted(node.path);
              void IndexService.getInstance().removeNoteFromIndex(node.path);
              if (this.activeNotePath === node.path) {
                this.activeNotePath = '';
                this.noteContent = '';
              }
            }
            this.refreshTree();
            this.ensureValidActiveNote();
            promptAction.showToast({ message: `已删除「${node.name}」` });
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            promptAction.showToast({ message: `删除失败: ${msg}` });
          }
        }
      }
    });
  }

  private async renderLightPdf(): Promise<ArrayBuffer> {
    let timer = -1;
    try {
      await new Promise<void>((resolve, reject) => {
        this.printReady = resolve;
        timer = setTimeout(() => reject(new Error('等待打印页面加载超时，请重试')), 45000);
        this.exporting = true;
      });
      if (!this.printController) {
        throw new Error('无法打开打印页面');
      }
      return await PdfExportService.generatePdfBuffer(this.printController);
    } finally {
      clearTimeout(timer);
      this.printReady = null;
      this.printController = null;
      this.exporting = false;
      this.printContent = '';
    }
  }

  private async exportCurrentNoteToPdf(shareMode: boolean): Promise<void> {
    if (this.exporting) {
      return;
    }
    if (this.isEditMode) {
      promptAction.showToast({ message: '请先点击右上角书本图标切回阅读模式再导出 PDF' });
      return;
    }
    if (!this.activeNotePath) {
      promptAction.showToast({ message: '当前没有可导出的笔记' });
      return;
    }
    this.printPath = this.activeNotePath;
    this.printContent = this.noteContent;
    const baseName = PathUtils.stem(this.printPath) || '知屿笔记';
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const pdfBuf = await this.renderLightPdf();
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
    }
  }

  @Builder
  MoreOptionsMenu() {
    Menu() {
      MenuItem({ content: `文章大纲 (${this.tocItems.length})` })
        .onClick(() => {
          this.setOutlineVisible(true, 0);
        })
      MenuItem({ content: `出链与反链 (${this.backlinks.length}/${this.outlinks.length})` })
        .onClick(() => {
          this.setOutlineVisible(true, 1);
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
      MenuItem({ content: this.readOnlyMode ? '拉取远端更新' : '立即同步仓库' })
        .onClick(() => {
          void this.triggerSync();
        })
      MenuItem({ content: 'Git 同步配置' })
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
  WorkspaceTitle() {
    // Top Navigation Bar with subtle HarmonyOS translucent glass material
    Row({ space: 6 }) {
      // Left: Open full-screen file browser
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_menu'))
          .width(24)
          .height(24)
          .fillColor(this.getPalette().textPrimary)
      }
      .width(42)
      .height(42)
      .buttonStyle(ButtonStyleMode.NORMAL)
      .attributeModifier(new GlassSurface<ButtonAttribute>(this.getPalette()))
      .onClick(() => {
        this.setSidebarVisible(!this.showSidebar);
      })

      // Center: Note Title & Folder Path
      Column() {
        Text(this.activeNotePath ? PathUtils.stem(this.activeNotePath) : '知屿')
          .fontSize(this.prefs.uiSize * 16 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontWeight(FontWeight.Bold)
          .fontColor(this.getPalette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.activeNotePath) {
          Text(PathUtils.dirname(this.activeNotePath) || '根目录')
            .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .fontColor(this.getPalette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      // Right 1: Quick Outline / Single-File Search button
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_outline'))
          .width(23)
          .height(23)
          .fillColor(this.getPalette().textPrimary)
      }
      .width(42)
      .height(42)
      .buttonStyle(ButtonStyleMode.NORMAL)
      .attributeModifier(new GlassSurface<ButtonAttribute>(this.getPalette()))
      .onClick(() => {
        this.setOutlineVisible(true, 0);
      })

      // Right 2: Book / Pen icon toggle (hidden in Read-Only Lock Mode)
      if (this.activeNotePath && !this.readOnlyMode) {
        Button({ type: ButtonType.Circle }) {
          Image(this.isEditMode ? $r('app.media.ic_read_book') : $r('app.media.ic_edit_pen'))
            .width(23)
            .height(23)
            .fillColor(this.getPalette().accent)
        }
        .width(42)
        .height(42)
        .buttonStyle(ButtonStyleMode.NORMAL)
        .attributeModifier(new GlassSurface<ButtonAttribute>(this.getPalette(), 'accent'))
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
          .width(24)
          .height(24)
          .fillColor(this.getPalette().textPrimary)
      }
      .width(42)
      .height(42)
      .buttonStyle(ButtonStyleMode.NORMAL)
      .attributeModifier(new GlassSurface<ButtonAttribute>(this.getPalette()))
      .bindMenu(this.MoreOptionsMenu())
    }
    .width('100%')
    .height(60)
    .padding({ left: 8, right: 8 })
    .backgroundColor(this.getPalette().bg)
  }

  @Builder
  MainWorkspacePane() {
    Navigation() {
      Divider().color(this.getPalette().border)

      // Sync progress strip
      if (this.isSyncing && this.syncBannerText) {
        Row({ space: 8 }) {
          LoadingProgress().width(16).height(16).color(this.getPalette().accent)
          Text(this.syncBannerText)
            .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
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
        MarkdownWebView({
          version: this.readerVersion,
          paused: this.isEditMode && !this.readOnlyMode,
          markdown: this.noteContent,
          notePath: this.activeNotePath,
          isDark: this.getPalette().isDark,
          scrollToHeading: this.pendingScrollHeading,
          onLinkClick: (payload: WebLinkClickPayload) => this.handleWebLinkClick(payload),
          onTocReady: (toc: TocItem[]) => {
            this.tocItems = toc;
          },
          onSwipeBlockedChange: (blocked: boolean) => {
            this.readerSwipeBlocked = blocked;
          },
          onControllerReady: (ctrl: webview.WebviewController) => {
            this.webController = ctrl;
          }
        })
        if (this.isEditMode && !this.readOnlyMode) {
          ForEach([this.vaultId + ':' + this.activeNotePath], (key: string) => {
            MarkdownEditor({
              content: this.noteContent,
              notePath: this.activeNotePath,
              palette: this.getPalette(),
              allNoteNames: this.allNoteNames,
              onContentEdited: (text: string) => {
                if (this.isEditMode && key === this.vaultId + ':' + this.activeNotePath) this.handleContentEdited(text);
              },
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
          }, (key: string) => key)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .clip(true)
    }
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .title({ builder: this.WorkspaceTitle, height: 60 })
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
    .parallelGesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 25 })
        .onActionEnd((event: GestureEvent) => {
          // Swipe right -> Left File Tree; Swipe left -> Right Outline Drawer
          if (this.isEditMode || this.readerSwipeBlocked) {
            return;
          }
          if (Math.abs(event.offsetX) > 55 && Math.abs(event.offsetX) > Math.abs(event.offsetY) * 1.35) {
            if (event.offsetX > 0) {
              this.handleReaderSwipe('right');
            } else {
              this.handleReaderSwipe('left');
            }
          }
        })
    )
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.isTabletWidth) {
        // Tablet Split Layout (FileTreeDrawer mounted directly for immediate reactivity)
        Row() {
          if (this.showSidebar) {
            Column() {
              FileTreeDrawer({
                nodes: this.treeNodes,
                expandedFolders: $expandedFolders,
                vaultId: this.vaultId,
                vaultName: this.vaultName,
                onManageVaults: () => this.manageVaults(),
                treeVersion: this.vaultVersion,
                activePath: this.activeNotePath,
                palette: this.getPalette(),
                dirtyCount: this.dirtyCount,
                isSyncing: this.isSyncing,
                showCloseButton: false,
                readOnlyMode: this.readOnlyMode,
                fileCount: this.fileCount,
                folderCount: this.folderCount,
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
        // Phone Full-Screen Stack Layout (Mounted directly so tree mutations reflect instantaneously)
        Stack() {
          this.MainWorkspacePane()

          if (this.showSidebar) {
            Column() {
              FileTreeDrawer({
                nodes: this.treeNodes,
                expandedFolders: $expandedFolders,
                vaultId: this.vaultId,
                vaultName: this.vaultName,
                onManageVaults: () => this.manageVaults(),
                treeVersion: this.vaultVersion,
                activePath: this.activeNotePath,
                palette: this.getPalette(),
                dirtyCount: this.dirtyCount,
                isSyncing: this.isSyncing,
                showCloseButton: true,
                readOnlyMode: this.readOnlyMode,
                fileCount: this.fileCount,
                folderCount: this.folderCount,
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
            .width('100%')
            .height('100%')
            .backgroundColor(this.getPalette().bg)
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
            .transition(TransitionEffect.move(TransitionEdge.START))
          }
        }
        .width('100%')
        .height('100%')
      }

      // Right Full-Screen Outline & Single-File Search Drawer
      if (this.showOutlineDrawer) {
        if (this.isTabletWidth) {
          Row() {
            Blank()
              .layoutWeight(1)
              .height('100%')
              .backgroundColor('#55000000')
              .onClick(() => this.setOutlineVisible(false))
            Column() {
              OutlineDrawer({
                noteTitle: this.activeNotePath ? PathUtils.stem(this.activeNotePath) : '知屿',
                noteContent: this.noteContent,
                tocItems: this.tocItems,
                backlinks: this.backlinks,
                outlinks: this.outlinks,
                initialTab: this.outlineInitialTab,
                palette: this.getPalette(),
                onSelectHeading: (headingId: string) => this.scrollToHeading(headingId),
                onSelectSearchMatch: (q: string, idx: number) => this.scrollToSearchMatch(q, idx),
                onSelectNote: (path: string) => {
                  this.setOutlineVisible(false);
                  this.openNote(path);
                },
                onCloseDrawer: () => this.setOutlineVisible(false)
              })
            }
            .width(320)
            .height('100%')
            .backgroundColor(this.getPalette().bg)
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
            .transition(TransitionEffect.move(TransitionEdge.END))
          }
          .width('100%')
          .height('100%')
        } else {
          Column() {
            OutlineDrawer({
              noteTitle: this.activeNotePath ? PathUtils.stem(this.activeNotePath) : '知屿',
              noteContent: this.noteContent,
              tocItems: this.tocItems,
              backlinks: this.backlinks,
              outlinks: this.outlinks,
              initialTab: this.outlineInitialTab,
              palette: this.getPalette(),
              onSelectHeading: (headingId: string) => this.scrollToHeading(headingId),
              onSelectSearchMatch: (q: string, idx: number) => this.scrollToSearchMatch(q, idx),
              onSelectNote: (path: string) => {
                this.setOutlineVisible(false);
                this.openNote(path);
              },
              onCloseDrawer: () => this.setOutlineVisible(false)
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.getPalette().bg)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
          .transition(TransitionEffect.move(TransitionEdge.END))
        }
      }

      if (this.exporting) {
        // The print WebView stays laid out behind an opaque progress layer.
        // The original reader keeps its theme, document and scroll position.
        Stack() {
          MarkdownWebView({
            markdown: this.printContent,
            notePath: this.printPath,
            printMode: true,
            isDark: false,
            onControllerReady: (ctrl: webview.WebviewController) => {
              this.printController = ctrl;
            },
            onPrintReady: (ctrl: webview.WebviewController) => {
              if (ctrl === this.printController && this.printReady) {
                this.printReady();
              }
            }
          })
          Column({ space: 12 }) {
            LoadingProgress().width(32).height(32).color(this.getPalette().accent)
            Text('正在生成 PDF…').fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textSecondary)
          }
          .width('100%').height('100%').justifyContent(FlexAlign.Center)
          .backgroundColor(this.getPalette().bg).hitTestBehavior(HitTestMode.Block)
        }
        .width('100%').height('100%')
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
