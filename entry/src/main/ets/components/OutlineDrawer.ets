import { LinkEdgeRecord, TocItem } from '../models/VaultModels';
import { PathUtils } from '../common/PathUtils';
import { ThemePalette } from '../common/ThemeManager';

@Component
export struct OutlineDrawer {
  @Prop noteTitle: string = '';
  @Prop tocItems: TocItem[] = [];
  @Prop backlinks: LinkEdgeRecord[] = [];
  @Prop outlinks: LinkEdgeRecord[] = [];
  @Prop initialTab: number = 0;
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

  @State activeTab: number = 0;

  onSelectHeading: (headingId: string) => void = () => {};
  onSelectNote: (path: string) => void = () => {};
  onCloseDrawer: () => void = () => {};

  aboutToAppear(): void {
    this.activeTab = this.initialTab;
  }

  private levelBadge(level: number): string {
    return `H${Math.max(1, Math.min(6, level))}`;
  }

  build() {
    Column() {
      // Top Header
      Row({ space: 10 }) {
        Image($r('app.media.ic_outline'))
          .width(20)
          .height(20)
          .fillColor(this.palette.accent)

        Column({ space: 2 }) {
          Text(this.noteTitle || '当前笔记')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('向右滑动或点击标题跳转')
            .fontSize(11)
            .fontColor(this.palette.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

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
      .width('100%')
      .padding({ left: 16, right: 14, top: 14, bottom: 10 })

      // Segmented Tabs: Outline / Backlinks / Outlinks
      Row({ space: 8 }) {
        Button(`大纲 (${this.tocItems.length})`)
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(12)
          .layoutWeight(1)
          .fontColor(this.activeTab === 0 ? '#FFFFFF' : this.palette.textPrimary)
          .backgroundColor(this.activeTab === 0 ? this.palette.accent : this.palette.surfaceElevated)
          .onClick(() => {
            this.activeTab = 0;
          })

        Button(`反链 (${this.backlinks.length})`)
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(12)
          .layoutWeight(1)
          .fontColor(this.activeTab === 1 ? '#FFFFFF' : this.palette.textPrimary)
          .backgroundColor(this.activeTab === 1 ? this.palette.accent : this.palette.surfaceElevated)
          .onClick(() => {
            this.activeTab = 1;
          })

        Button(`出链 (${this.outlinks.length})`)
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(12)
          .layoutWeight(1)
          .fontColor(this.activeTab === 2 ? '#FFFFFF' : this.palette.textPrimary)
          .backgroundColor(this.activeTab === 2 ? this.palette.accent : this.palette.surfaceElevated)
          .onClick(() => {
            this.activeTab = 2;
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, bottom: 10 })

      Divider().color(this.palette.border)

      // Tab Content
      if (this.activeTab === 0) {
        if (this.tocItems.length === 0) {
          Column({ space: 8 }) {
            Text('当前笔记暂无标题大纲')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.textSecondary)
            Text('使用 # / ## / ### 编写标题后即可在此快速定位')
              .fontSize(12)
              .fontColor(this.palette.textSecondary)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding(24)
        } else {
          List({ space: 4 }) {
            ForEach(this.tocItems, (item: TocItem) => {
              ListItem() {
                Row({ space: 8 }) {
                  Text(this.levelBadge(item.level))
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(item.level <= 2 ? this.palette.accent : this.palette.textSecondary)
                    .backgroundColor(item.level <= 2 ? this.palette.accentSoft : this.palette.surfaceElevated)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(6)

                  Text(item.text)
                    .fontSize(item.level === 1 ? 15 : (item.level === 2 ? 14 : 13))
                    .fontWeight(item.level <= 2 ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(item.level <= 2 ? this.palette.textPrimary : this.palette.textSecondary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({
                  left: 12 + Math.min(4, Math.max(0, item.level - 1)) * 14,
                  right: 14,
                  top: 10,
                  bottom: 10
                })
                .borderRadius(10)
                .backgroundColor(Color.Transparent)
                .onClick(() => this.onSelectHeading(item.id))
              }
            }, (item: TocItem) => item.id)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 8, right: 8, top: 8, bottom: 24 })
        }
      } else if (this.activeTab === 1) {
        List({ space: 8 }) {
          if (this.backlinks.length === 0) {
            ListItem() {
              Text('暂无其他笔记引用当前页面')
                .fontSize(13)
                .fontColor(this.palette.textSecondary)
                .padding(36)
                .width('100%')
                .textAlign(TextAlign.Center)
            }
          } else {
            ForEach(this.backlinks, (edge: LinkEdgeRecord, idx: number) => {
              ListItem() {
                Column({ space: 4 }) {
                  Text(PathUtils.stem(edge.sourcePath))
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.accent)
                  Text(edge.sourcePath)
                    .fontSize(11)
                    .fontColor(this.palette.textSecondary)
                  if (edge.contextSnippet) {
                    Text(edge.contextSnippet)
                      .fontSize(12)
                      .fontColor(this.palette.textPrimary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding(12)
                .borderRadius(10)
                .backgroundColor(this.palette.surfaceElevated)
                .onClick(() => this.onSelectNote(edge.sourcePath))
              }
            }, (edge: LinkEdgeRecord, idx: number) => `in_${edge.sourcePath}_${idx}`)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 24 })
      } else {
        List({ space: 8 }) {
          if (this.outlinks.length === 0) {
            ListItem() {
              Text('当前笔记未链接到其他内部笔记')
                .fontSize(13)
                .fontColor(this.palette.textSecondary)
                .padding(36)
                .width('100%')
                .textAlign(TextAlign.Center)
            }
          } else {
            ForEach(this.outlinks, (edge: LinkEdgeRecord, idx: number) => {
              ListItem() {
                Column({ space: 4 }) {
                  Text(PathUtils.stem(edge.targetPath))
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.accent)
                  Text(edge.targetPath)
                    .fontSize(11)
                    .fontColor(this.palette.textSecondary)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding(12)
                .borderRadius(10)
                .backgroundColor(this.palette.surfaceElevated)
                .onClick(() => this.onSelectNote(edge.targetPath))
              }
            }, (edge: LinkEdgeRecord, idx: number) => `out_${edge.targetPath}_${idx}`)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 24 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.surface)
    .parallelGesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 35 })
        .onActionEnd((event: GestureEvent) => {
          // Swipe right to dismiss the right-side outline drawer
          if (event.offsetX > 65 && Math.abs(event.offsetY) < 60) {
            this.onCloseDrawer();
          }
        })
    )
  }
}
