import { FileTreeNode } from '../models/VaultModels';
import { ThemePalette } from '../common/ThemeManager';

@Component
export struct FileTreeDrawer {
  @Prop nodes: FileTreeNode[] = [];
  @Prop activePath: string = '';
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
  @Prop dirtyCount: number = 0;
  @Prop isSyncing: boolean = false;
  @Prop showCloseButton: boolean = true;

  @State expandedFolders: string[] = [];

  onSelectNote: (path: string) => void = () => {};
  onCloseDrawer: () => void = () => {};
  onCreateNote: (parentFolder: string) => void = () => {};
  onCreateFolder: (parentFolder: string) => void = () => {};
  onRenameNode: (node: FileTreeNode) => void = () => {};
  onDeleteNode: (node: FileTreeNode) => void = () => {};
  onTriggerSync: () => void = () => {};
  onOpenSearch: () => void = () => {};
  onOpenGraph: () => void = () => {};
  onOpenSettings: () => void = () => {};

  private isExpanded(folderPath: string): boolean {
    return this.expandedFolders.includes(folderPath);
  }

  private toggleFolder(folderPath: string): void {
    const idx = this.expandedFolders.indexOf(folderPath);
    if (idx >= 0) {
      const next = this.expandedFolders.slice();
      next.splice(idx, 1);
      this.expandedFolders = next;
    } else {
      this.expandedFolders = this.expandedFolders.concat([folderPath]);
    }
  }

  @Builder
  NodeActionMenu(node: FileTreeNode) {
    Menu() {
      if (node.isDirectory) {
        MenuItem({ content: '在此新建笔记' })
          .onClick(() => this.onCreateNote(node.path))
        MenuItem({ content: '在此新建文件夹' })
          .onClick(() => this.onCreateFolder(node.path))
      }
      MenuItem({ content: '重命名' })
        .onClick(() => this.onRenameNode(node))
      MenuItem({ content: '删除' })
        .contentFontColor(this.palette.danger)
        .onClick(() => this.onDeleteNode(node))
    }
  }

  @Builder
  RenderTreeBranch(items: FileTreeNode[], depth: number) {
    ForEach(items, (node: FileTreeNode) => {
      Column() {
        Row({ space: 6 }) {
          if (node.isDirectory) {
            Text(this.isExpanded(node.path) ? '▾' : '▸')
              .fontSize(12)
              .fontColor(this.palette.textSecondary)
              .width(14)
              .textAlign(TextAlign.Center)
            Image($r('app.media.ic_folder'))
              .width(17)
              .height(17)
              .fillColor(this.palette.accent)
          } else {
            Blank().width(14)
            Image($r('app.media.ic_note'))
              .width(16)
              .height(16)
              .fillColor(this.activePath === node.path ? this.palette.accent : this.palette.textSecondary)
          }

          Text(node.name)
            .fontSize(15)
            .fontWeight(
              node.isDirectory || this.activePath === node.path ? FontWeight.Medium : FontWeight.Normal
            )
            .fontColor(this.activePath === node.path ? this.palette.accent : this.palette.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (node.isDirty) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(4)
              .backgroundColor(this.palette.warning)
              .margin({ left: 4, right: 2 })
          }

          Image($r('app.media.ic_more'))
            .width(18)
            .height(18)
            .fillColor(this.palette.textSecondary)
            .padding(2)
            .bindMenu(this.NodeActionMenu(node))
        }
        .width('100%')
        .height(44)
        .padding({ left: 12 + depth * 18, right: 12 })
        .borderRadius(10)
        .backgroundColor(this.activePath === node.path ? this.palette.accentSoft : Color.Transparent)
        .onClick(() => {
          if (node.isDirectory) {
            this.toggleFolder(node.path);
          } else {
            this.onSelectNote(node.path);
          }
        })

        if (node.isDirectory && this.isExpanded(node.path) && node.children.length > 0) {
          this.RenderTreeBranch(node.children, depth + 1)
        }
      }
      .width('100%')
    }, (node: FileTreeNode) => `${node.path}_${node.isDirty}`)
  }

  build() {
    Column() {
      // Top Vault Header with Quick Actions + Close Button
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('知屿 · 仓库')
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.textPrimary)
          Text(this.showCloseButton ? '向左滑动或点击右上角关闭返回笔记' : 'MemoIsle 知识库')
            .fontSize(11)
            .fontColor(this.palette.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_search'))
            .width(18)
            .height(18)
            .fillColor(this.palette.textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(this.palette.surfaceElevated)
        .onClick(() => this.onOpenSearch())

        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_graph'))
            .width(18)
            .height(18)
            .fillColor(this.palette.textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(this.palette.surfaceElevated)
        .onClick(() => this.onOpenGraph())

        if (this.showCloseButton) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_close'))
              .width(18)
              .height(18)
              .fillColor(this.palette.textPrimary)
          }
          .width(36)
          .height(36)
          .backgroundColor(this.palette.surfaceElevated)
          .onClick(() => this.onCloseDrawer())
        }
      }
      .width('100%')
      .padding({ left: 16, right: 14, top: 14, bottom: 10 })

      // Secondary Create Bar
      Row({ space: 8 }) {
        Button('+ 新建笔记')
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(12)
          .fontColor(this.palette.accent)
          .backgroundColor(this.palette.accentSoft)
          .layoutWeight(1)
          .onClick(() => this.onCreateNote(''))

        Button('+ 新建文件夹')
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(12)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceElevated)
          .layoutWeight(1)
          .onClick(() => this.onCreateFolder(''))
      }
      .width('100%')
      .padding({ left: 14, right: 14, bottom: 10 })

      Divider().color(this.palette.border)

      // File Tree List
      Scroll() {
        Column() {
          if (this.nodes.length === 0) {
            Text('仓库暂无 Markdown 笔记\n点击下方「同步仓库」拉取你的 Gitee 知识库')
              .fontSize(13)
              .fontColor(this.palette.textSecondary)
              .textAlign(TextAlign.Center)
              .margin({ top: 64 })
          } else {
            this.RenderTreeBranch(this.nodes, 0)
          }
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 8, bottom: 24 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)

      Divider().color(this.palette.border)

      // Bottom Sync + Settings Bar
      Row({ space: 10 }) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 6 }) {
            Image($r('app.media.ic_sync'))
              .width(16)
              .height(16)
              .fillColor('#FFFFFF')
            Text(this.isSyncing ? '同步中...' : (this.dirtyCount > 0 ? `同步仓库 (${this.dirtyCount}待推)` : '同步仓库'))
              .fontSize(13)
              .fontColor('#FFFFFF')
          }
        }
        .height(40)
        .backgroundColor(this.palette.accent)
        .enabled(!this.isSyncing)
        .layoutWeight(1)
        .onClick(() => this.onTriggerSync())

        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_settings'))
            .width(20)
            .height(20)
            .fillColor(this.palette.textPrimary)
        }
        .width(40)
        .height(40)
        .backgroundColor(this.palette.surfaceElevated)
        .onClick(() => this.onOpenSettings())
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 16 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.surface)
    .parallelGesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 35 })
        .onActionEnd((event: GestureEvent) => {
          // Swipe left to dismiss the left-side file browser
          if (this.showCloseButton && event.offsetX < -65 && Math.abs(event.offsetY) < 60) {
            this.onCloseDrawer();
          }
        })
    )
  }
}
