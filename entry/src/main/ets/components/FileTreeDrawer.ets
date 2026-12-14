import { FileTreeNode } from '../models/VaultModels';
import { ThemePalette } from '../common/ThemeManager';

interface FlatTreeRow {
  node: FileTreeNode;
  depth: number;
  isExpanded: boolean;
}

@Component
export struct FileTreeDrawer {
  @Prop nodes: FileTreeNode[] = [];
  @Prop treeVersion: number = 0;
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
  @Prop readOnlyMode: boolean = false;
  @Prop fileCount: number = 0;
  @Prop folderCount: number = 0;

  @Link expandedFolders: string[];
  @Prop vaultName: string = '';
  onManageVaults: () => void = () => {};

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

  private collectAllFolderPaths(items: FileTreeNode[], out: string[]): void {
    for (let i = 0; i < items.length; i++) {
      const n = items[i];
      if (n.isDirectory) {
        out.push(n.path);
        if (n.children.length > 0) {
          this.collectAllFolderPaths(n.children, out);
        }
      }
    }
  }

  private toggleExpandAll(): void {
    if (this.expandedFolders.length > 0) {
      this.expandedFolders = [];
    } else {
      const all: string[] = [];
      this.collectAllFolderPaths(this.nodes, all);
      this.expandedFolders = all;
    }
  }

  private ensureFolderExpanded(folderPath: string): void {
    if (folderPath && !this.expandedFolders.includes(folderPath)) {
      this.expandedFolders = this.expandedFolders.concat([folderPath]);
    }
  }

  private getVisibleRows(): FlatTreeRow[] {
    const rows: FlatTreeRow[] = [];
    this.flattenNodes(this.nodes, 0, rows);
    return rows;
  }

  private flattenNodes(items: FileTreeNode[], depth: number, out: FlatTreeRow[]): void {
    for (let i = 0; i < items.length; i++) {
      const node = items[i];
      const expanded = node.isDirectory && this.isExpanded(node.path);
      out.push({ node, depth, isExpanded: expanded });
      if (expanded && node.children.length > 0) {
        this.flattenNodes(node.children, depth + 1, out);
      }
    }
  }

  private glassBg(): string {
    return this.palette.isDark ? '#CC1F2327' : '#D9FFFFFF';
  }

  private glassBorder(): string {
    return this.palette.isDark ? '#26FFFFFF' : '#18000000';
  }

  @Builder
  NodeActionMenu(node: FileTreeNode) {
    Menu() {
      if (node.isDirectory) {
        MenuItem({ content: '在此新建笔记' })
          .onClick(() => {
            this.ensureFolderExpanded(node.path);
            this.onCreateNote(node.path);
          })
        MenuItem({ content: '在此新建文件夹' })
          .onClick(() => {
            this.ensureFolderExpanded(node.path);
            this.onCreateFolder(node.path);
          })
      }
      MenuItem({ content: '重命名' })
        .onClick(() => this.onRenameNode(node))
      MenuItem({ content: '删除' })
        .contentFontColor(this.palette.danger)
        .onClick(() => this.onDeleteNode(node))
    }
  }

  build() {
    Column() {
      // Top Minimal Global Search Bar + Close
      Row({ space: 8 }) {
        Row({ space: 8 }) {
          Image($r('app.media.ic_search'))
            .width(16)
            .height(16)
            .fillColor(this.palette.textSecondary)
          Text('全局搜索笔记、标题与正文...')
            .fontSize(14)
            .fontColor(this.palette.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .height(38)
        .padding({ left: 12, right: 12 })
        .borderRadius(19)
        .backgroundColor(this.glassBg())
        .border({ width: 0.6, color: this.glassBorder() })
        .layoutWeight(1)
        .onClick(() => this.onOpenSearch())

        if (this.showCloseButton) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_close'))
              .width(17)
              .height(17)
              .fillColor(this.palette.textPrimary)
          }
          .width(38)
          .height(38)
          .backgroundColor(this.glassBg())
          .border({ width: 0.6, color: this.glassBorder() })
          .onClick(() => this.onCloseDrawer())
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 10 })

      // Flattened Reactive File Tree List (instant updates on every create/rename/delete)
      if (this.nodes.length === 0) {
        Column() {
          Text('仓库暂无笔记\n点击下方同步图标拉取你的远程仓库')
            .fontSize(13)
            .fontColor(this.palette.textSecondary)
            .textAlign(TextAlign.Center)
            .margin({ top: 72 })
        }
        .layoutWeight(1)
        .width('100%')
      } else {
        List({ space: 1 }) {
          ForEach(
            this.getVisibleRows(),
            (row: FlatTreeRow) => {
              ListItem() {
                Row({ space: 6 }) {
                  if (row.depth > 0) {
                    Row()
                      .width(1)
                      .height(26)
                      .backgroundColor(this.palette.border)
                      .margin({ right: 4 })
                  }

                  if (row.node.isDirectory) {
                    Image(row.isExpanded ? $r('app.media.ic_chevron_down') : $r('app.media.ic_chevron_right'))
                      .width(13)
                      .height(13)
                      .fillColor(this.palette.textSecondary)
                    Image($r('app.media.ic_folder'))
                      .width(16)
                      .height(16)
                      .fillColor(this.palette.accent)
                  } else {
                    Blank().width(13)
                    Image($r('app.media.ic_note'))
                      .width(15)
                      .height(15)
                      .fillColor(this.activePath === row.node.path ? this.palette.accent : this.palette.textSecondary)
                  }

                  Text(row.node.name)
                    .fontSize(15)
                    .fontWeight(
                      row.node.isDirectory || this.activePath === row.node.path ? FontWeight.Medium : FontWeight.Normal
                    )
                    .fontColor(this.activePath === row.node.path ? this.palette.accent : this.palette.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  if (row.node.isDirty && !this.readOnlyMode) {
                    Row()
                      .width(6)
                      .height(6)
                      .borderRadius(3)
                      .backgroundColor(this.palette.warning)
                      .margin({ left: 4, right: 2 })
                  }

                  if (!this.readOnlyMode) {
                    Image($r('app.media.ic_more'))
                      .width(18)
                      .height(18)
                      .fillColor(this.palette.textSecondary)
                      .padding(2)
                      .bindMenu(this.NodeActionMenu(row.node))
                  }
                }
                .width('100%')
                .height(42)
                .padding({ left: 10 + row.depth * 16, right: 10 })
                .borderRadius(11)
                .backgroundColor(this.activePath === row.node.path ? this.palette.accentSoft : Color.Transparent)
                .onClick(() => {
                  if (row.node.isDirectory) {
                    this.toggleFolder(row.node.path);
                  } else {
                    this.onSelectNote(row.node.path);
                  }
                })
              }
            },
            (row: FlatTreeRow) =>
              `${row.node.path}_${row.depth}_${row.isExpanded}_${row.node.isDirty}_${this.treeVersion}_${this.activePath === row.node.path}_${this.readOnlyMode}`
          )
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 8, right: 8, top: 4, bottom: 16 })
        .scrollBar(BarState.Auto)
      }

      // Bottom Floating Glass Action Dock (Obsidian-inspired icon rhythm + HarmonyOS frosted material)
      Column({ space: 10 }) {
        // Icon Action Row
        Row() {
          if (!this.readOnlyMode) {
            Button({ type: ButtonType.Circle }) {
              Image($r('app.media.ic_new_note'))
                .width(26)
                .height(26)
                .fillColor(this.palette.textPrimary)
            }
            .width(48)
            .height(48)
            .backgroundColor(Color.Transparent)
            .onClick(() => this.onCreateNote(''))

            Button({ type: ButtonType.Circle }) {
              Image($r('app.media.ic_new_folder'))
                .width(26)
                .height(26)
                .fillColor(this.palette.textPrimary)
            }
            .width(48)
            .height(48)
            .backgroundColor(Color.Transparent)
            .onClick(() => this.onCreateFolder(''))
          }

          Button({ type: ButtonType.Circle }) {
            Image(
              this.expandedFolders.length > 0
                ? $r('app.media.ic_collapse_all')
                : $r('app.media.ic_expand_all')
            )
              .width(26)
              .height(26)
              .fillColor(this.palette.textPrimary)
          }
          .width(48)
          .height(48)
          .backgroundColor(Color.Transparent)
          .onClick(() => this.toggleExpandAll())

          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_graph'))
              .width(26)
              .height(26)
              .fillColor(this.palette.textPrimary)
          }
          .width(48)
          .height(48)
          .backgroundColor(Color.Transparent)
          .onClick(() => this.onOpenGraph())

          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.TopEnd }) {
              if (this.isSyncing) {
                LoadingProgress()
                  .width(26)
                  .height(26)
                  .color(this.palette.accent)
              } else {
                Image($r('app.media.ic_sync'))
                  .width(26)
                  .height(26)
                  .fillColor(this.dirtyCount > 0 && !this.readOnlyMode ? this.palette.accent : this.palette.textPrimary)
              }
              if (!this.isSyncing && this.dirtyCount > 0 && !this.readOnlyMode) {
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(4)
                  .backgroundColor(this.palette.warning)
              }
            }
          }
          .width(48)
          .height(48)
          .backgroundColor(Color.Transparent)
          .enabled(!this.isSyncing)
          .onClick(() => this.onTriggerSync())
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceEvenly)
        .padding({ top: 4, bottom: 4 })
        .borderRadius(28)
        .backgroundColor(this.glassBg())
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 0.6, color: this.glassBorder() })
        .shadow({
          radius: 16,
          color: this.palette.isDark ? '#40000000' : '#14000000',
          offsetX: 0,
          offsetY: 4
        })

        // Vault Summary + Settings Row
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text(this.vaultName)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.textPrimary)
              Image($r('app.media.ic_chevron_down')).width(16).height(16).fillColor(this.palette.textSecondary)
              if (this.readOnlyMode) {
                Text('只读')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.accent)
                  .backgroundColor(this.palette.accentSoft)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(8)
              }
            }
            Text(`${this.fileCount} 个文件，${this.folderCount} 个文件夹`)
              .fontSize(12)
              .fontColor(this.palette.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          .onClick(() => this.onManageVaults())
          .accessibilityText(`管理仓库，当前为${this.vaultName}`)

          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_settings'))
              .width(20)
              .height(20)
              .fillColor(this.palette.textPrimary)
          }
          .width(40)
          .height(40)
          .backgroundColor(this.glassBg())
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .border({ width: 0.6, color: this.glassBorder() })
          .onClick(() => this.onOpenSettings())
        }
        .width('100%')
        .padding({ left: 4, right: 2 })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 8, bottom: 16 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.bg)
    .parallelGesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 28 })
        .onActionEnd((event: GestureEvent) => {
          // Swipe left to dismiss the left-side file browser
          if (this.showCloseButton && event.offsetX < -55 && Math.abs(event.offsetX) > Math.abs(event.offsetY) * 1.3) {
            this.onCloseDrawer();
          }
        })
    )
  }
}
