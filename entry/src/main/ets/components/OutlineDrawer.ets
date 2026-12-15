import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { DrawerTapGuard } from '../common/DrawerTapGuard';
import { GlassSurface } from '../common/GlassSurface';
import { LinkEdgeRecord, TocItem } from '../models/VaultModels';
import { PathUtils } from '../common/PathUtils';
import { ThemePalette } from '../common/ThemeManager';

interface TextMatchItem {
  matchIndex: number;
  lineNumber: number;
  snippet: string;
}

@Component
export struct OutlineDrawer {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  private tapGuard: DrawerTapGuard = new DrawerTapGuard();
  @Prop noteTitle: string = '';
  @Prop noteContent: string = '';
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
  @State searchQuery: string = '';
  @State collapsedIds: string[] = [];

  onSelectHeading: (headingId: string) => void = () => {};
  onSelectSearchMatch: (query: string, matchIndex: number) => void = () => {};
  onSelectNote: (path: string) => void = () => {};
  onCloseDrawer: () => void = () => {};

  aboutToAppear(): void {
    this.activeTab = this.initialTab;
  }

  private hasChildren(index: number): boolean {
    if (index < 0 || index + 1 >= this.tocItems.length) {
      return false;
    }
    return this.tocItems[index + 1].level > this.tocItems[index].level;
  }

  private isCollapsed(id: string): boolean {
    return this.collapsedIds.includes(id);
  }

  private toggleCollapse(id: string): void {
    const idx = this.collapsedIds.indexOf(id);
    if (idx >= 0) {
      const next = this.collapsedIds.slice();
      next.splice(idx, 1);
      this.collapsedIds = next;
    } else {
      this.collapsedIds = this.collapsedIds.concat([id]);
    }
  }

  private toggleCollapseAll(): void {
    if (this.collapsedIds.length > 0) {
      this.collapsedIds = [];
      return;
    }
    const parents: string[] = [];
    for (let i = 0; i < this.tocItems.length; i++) {
      if (this.hasChildren(i)) {
        parents.push(this.tocItems[i].id);
      }
    }
    this.collapsedIds = parents;
  }

  private getVisibleTocItems(): TocItem[] {
    const q = this.searchQuery.trim().toLowerCase();
    if (q.length > 0) {
      return this.tocItems.filter((item: TocItem) => item.text.toLowerCase().includes(q));
    }
    const visible: TocItem[] = [];
    let skipBelowLevel = 99;
    for (let i = 0; i < this.tocItems.length; i++) {
      const item = this.tocItems[i];
      if (item.level <= skipBelowLevel) {
        skipBelowLevel = 99;
      }
      if (skipBelowLevel !== 99) {
        continue;
      }
      visible.push(item);
      if (this.isCollapsed(item.id)) {
        skipBelowLevel = item.level;
      }
    }
    return visible;
  }

  private getSingleFileTextMatches(): TextMatchItem[] {
    const q = this.searchQuery.trim();
    if (!q || !this.noteContent) {
      return [];
    }
    const lowerQ = q.toLowerCase();
    const lines = this.noteContent.split(/\r?\n/);
    const matches: TextMatchItem[] = [];
    let globalIdx = 0;
    for (let li = 0; li < lines.length && matches.length < 40; li++) {
      const rawLine = lines[li];
      const lowerLine = rawLine.toLowerCase();
      let from = 0;
      while (from < lowerLine.length && matches.length < 40) {
        const pos = lowerLine.indexOf(lowerQ, from);
        if (pos === -1) {
          break;
        }
        const start = Math.max(0, pos - 24);
        const end = Math.min(rawLine.length, pos + q.length + 48);
        const prefix = start > 0 ? '...' : '';
        const suffix = end < rawLine.length ? '...' : '';
        const cleanSnippet = rawLine.slice(start, end).replace(/[#*`>]/g, '').trim();
        matches.push({
          matchIndex: globalIdx,
          lineNumber: li + 1,
          snippet: `${prefix}${cleanSnippet}${suffix}`
        });
        globalIdx++;
        from = pos + lowerQ.length;
      }
    }
    return matches;
  }

  private getFilteredBacklinks(): LinkEdgeRecord[] {
    const q = this.searchQuery.trim().toLowerCase();
    if (!q) {
      return this.backlinks;
    }
    return this.backlinks.filter(
      (e: LinkEdgeRecord) =>
        e.sourcePath.toLowerCase().includes(q) || e.contextSnippet.toLowerCase().includes(q)
    );
  }

  private getFilteredOutlinks(): LinkEdgeRecord[] {
    const q = this.searchQuery.trim().toLowerCase();
    if (!q) {
      return this.outlinks;
    }
    return this.outlinks.filter((e: LinkEdgeRecord) => e.targetPath.toLowerCase().includes(q));
  }

  private getStatsLabel(): string {
    const text = this.noteContent || '';
    const chars = text.replace(/\s+/g, '').length;
    const cjk = (text.match(/[\u4e00-\u9fa5]/g) || []).length;
    const latinWords = (text.replace(/[\u4e00-\u9fa5]/g, ' ').match(/[A-Za-z0-9_]+/g) || []).length;
    const words = cjk + latinWords;
    return `${words} 个词，${chars} 个字符`;
  }

  private findOriginalIndex(id: string): number {
    for (let i = 0; i < this.tocItems.length; i++) {
      if (this.tocItems[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  @Builder
  OutlineTitle() {
    // Top Single-File Search Bar (filters outline + searches note content)
    Row({ space: 8 }) {
      Row({ space: 6 }) {
        Image($r('app.media.ic_search'))
          .width(16)
          .height(16)
          .fillColor(this.palette.textSecondary)
          .margin({ left: 10 })

        TextInput({ text: this.searchQuery, placeholder: '输入并搜索本文大纲或正文...' })
          .height(38)
          .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.palette.textPrimary)
          .placeholderColor(this.palette.textSecondary)
          .backgroundColor(Color.Transparent)
          .layoutWeight(1)
          .onChange((val: string) => {
            this.searchQuery = val;
          })

        if (this.searchQuery.length > 0) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.ic_close'))
              .width(13)
              .height(13)
              .fillColor(this.palette.textSecondary)
          }
          .width(26)
          .height(26)
          .margin({ right: 6 })
          .backgroundColor(this.palette.surface)
          .onClick(() => {
            if (!this.tapGuard.allow()) return;
            this.searchQuery = '';
          })
        }
      }
      .height(38)
      .borderRadius(19)
      .attributeModifier(new GlassSurface<RowAttribute>(this.palette))
      .layoutWeight(1)

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_close'))
          .width(17)
          .height(17)
          .fillColor(this.palette.textPrimary)
      }
      .width(38)
      .height(38)
      .buttonStyle(ButtonStyleMode.NORMAL)
      .attributeModifier(new GlassSurface<ButtonAttribute>(this.palette))
      .onClick(() => { if (this.tapGuard.allow()) this.onCloseDrawer(); })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 10 })
  }

  build() {
    Navigation() {
      // Main Content Area
      if (this.activeTab === 0) {
        Scroll() {
          Column({ space: 2 }) {
            // Outline Headings
            if (this.getVisibleTocItems().length === 0 && this.searchQuery.trim().length === 0) {
              Column({ space: 6 }) {
                Text('当前笔记暂无标题大纲')
                  .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.textSecondary)
                Text('在顶部输入框可直接搜索本文正文关键词')
                  .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.palette.textSecondary)
              }
              .width('100%')
              .padding({ top: 24, left: 24, right: 24 })
            } else {
              if (this.searchQuery.trim().length > 0 && this.getVisibleTocItems().length > 0) {
                Text(`匹配大纲 (${this.getVisibleTocItems().length})`)
                  .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.textSecondary)
                  .padding({ left: 12, top: 4, bottom: 4 })
                  .width('100%')
              }

              ForEach(
                this.getVisibleTocItems(),
                (item: TocItem) => {
                  Row({ space: 6 }) {
                    if (item.level > 1) {
                      Row()
                        .width(1)
                        .height(22)
                        .backgroundColor(this.palette.border)
                        .margin({ right: 4 })
                    }

                    if (this.searchQuery.trim().length === 0 && this.hasChildren(this.findOriginalIndex(item.id))) {
                      Image(
                        this.isCollapsed(item.id)
                          ? $r('app.media.ic_chevron_right')
                          : $r('app.media.ic_chevron_down')
                      )
                        .width(13)
                        .height(13)
                        .fillColor(this.palette.textSecondary)
                        .padding(2)
                        .onClick(() => { if (this.tapGuard.allow()) this.toggleCollapse(item.id); })
                    } else {
                      Blank().width(13)
                    }

                    Text(item.text)
                      .fontSize(item.level === 1 ? 15 : (item.level === 2 ? 14.5 : 13.5))
                      .fontWeight(item.level <= 2 ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(item.level <= 2 ? this.palette.textPrimary : this.palette.textSecondary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .onClick(() => { if (this.tapGuard.allow()) this.onSelectHeading(item.id); })
                  }
                  .width('100%')
                  .padding({
                    left: 10 + Math.min(4, Math.max(0, item.level - 1)) * 16,
                    right: 12,
                    top: 9,
                    bottom: 9
                  })
                  .borderRadius(10)
                  .backgroundColor(item.level === 1 ? this.palette.surface : Color.Transparent)
                },
                (item: TocItem) => `${item.id}_${this.isCollapsed(item.id)}_${this.searchQuery}`
              )
            }

            // Single-file full-text search matches when user types a query
            if (this.searchQuery.trim().length > 0) {
              Text(`本文正文匹配 (${this.getSingleFileTextMatches().length})`)
                .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.accent)
                .padding({ left: 12, top: 14, bottom: 6 })
                .width('100%')

              if (this.getSingleFileTextMatches().length === 0) {
                Text(`当前笔记正文中未找到「${this.searchQuery.trim()}」`)
                  .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.palette.textSecondary)
                  .padding({ left: 12, top: 4, bottom: 12 })
                  .width('100%')
              } else {
                ForEach(
                  this.getSingleFileTextMatches(),
                  (hit: TextMatchItem) => {
                    Column({ space: 3 }) {
                      Text(`第 ${hit.lineNumber} 行`)
                        .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                        .fontColor(this.palette.accent)
                      Text(hit.snippet)
                        .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                        .fontColor(this.palette.textPrimary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                    .margin({ bottom: 6 })
                    .borderRadius(10)
                    .backgroundColor(this.palette.surface)
                    .onClick(() => { if (this.tapGuard.allow()) this.onSelectSearchMatch(this.searchQuery.trim(), hit.matchIndex); })
                  },
                  (hit: TextMatchItem) => `m_${hit.matchIndex}_${hit.lineNumber}`
                )
              }
            }
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 4, bottom: 20 })
        }
        .layoutWeight(1)
        .align(Alignment.TopStart)
        .width('100%')
        .scrollBar(BarState.Auto)
      } else if (this.activeTab === 1) {
        List({ space: 8 }) {
          if (this.getFilteredBacklinks().length === 0) {
            ListItem() {
              Text('暂无反向链接')
                .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.palette.textSecondary)
                .padding(48)
                .width('100%')
                .textAlign(TextAlign.Center)
            }
          } else {
            ForEach(
              this.getFilteredBacklinks(),
              (edge: LinkEdgeRecord, idx: number) => {
                ListItem() {
                  Column({ space: 4 }) {
                    Text(PathUtils.stem(edge.sourcePath))
                      .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.accent)
                    Text(edge.sourcePath)
                      .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                      .fontColor(this.palette.textSecondary)
                    if (edge.contextSnippet) {
                      Text(edge.contextSnippet)
                        .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                        .fontColor(this.palette.textPrimary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding(12)
                  .borderRadius(12)
                  .backgroundColor(this.palette.surface)
                  .onClick(() => { if (this.tapGuard.allow()) this.onSelectNote(edge.sourcePath); })
                }
              },
              (edge: LinkEdgeRecord, idx: number) => `in_${edge.sourcePath}_${idx}`
            )
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 14, right: 14, top: 6, bottom: 20 })
      } else {
        List({ space: 8 }) {
          if (this.getFilteredOutlinks().length === 0) {
            ListItem() {
              Text('暂无内部出链')
                .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.palette.textSecondary)
                .padding(48)
                .width('100%')
                .textAlign(TextAlign.Center)
            }
          } else {
            ForEach(
              this.getFilteredOutlinks(),
              (edge: LinkEdgeRecord, idx: number) => {
                ListItem() {
                  Column({ space: 4 }) {
                    Text(PathUtils.stem(edge.targetPath))
                      .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.accent)
                    Text(edge.targetPath)
                      .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                      .fontColor(this.palette.textSecondary)
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding(12)
                  .borderRadius(12)
                  .backgroundColor(this.palette.surface)
                  .onClick(() => { if (this.tapGuard.allow()) this.onSelectNote(edge.targetPath); })
                }
              },
              (edge: LinkEdgeRecord, idx: number) => `out_${edge.targetPath}_${idx}`
            )
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 14, right: 14, top: 6, bottom: 20 })
      }

      // Bottom Floating Glass Dock (Mode Switch + Collapse/Expand Icon + Note Word Count)
      Column({ space: 10 }) {
        Row({ space: 6 }) {
          Button(`大纲 ${this.tocItems.length}`)
            .type(ButtonType.Capsule)
            .height(34)
            .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .layoutWeight(1)
            .fontColor(this.activeTab === 0 ? '#FFFFFF' : this.palette.textPrimary)
            .backgroundColor(this.activeTab === 0 ? this.palette.accent : Color.Transparent)
            .onClick(() => {
              if (!this.tapGuard.allow()) return;
              this.activeTab = 0;
            })

          Button(`反链 ${this.backlinks.length}`)
            .type(ButtonType.Capsule)
            .height(34)
            .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .layoutWeight(1)
            .fontColor(this.activeTab === 1 ? '#FFFFFF' : this.palette.textPrimary)
            .backgroundColor(this.activeTab === 1 ? this.palette.accent : Color.Transparent)
            .onClick(() => {
              if (!this.tapGuard.allow()) return;
              this.activeTab = 1;
            })

          Button(`出链 ${this.outlinks.length}`)
            .type(ButtonType.Capsule)
            .height(34)
            .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .layoutWeight(1)
            .fontColor(this.activeTab === 2 ? '#FFFFFF' : this.palette.textPrimary)
            .backgroundColor(this.activeTab === 2 ? this.palette.accent : Color.Transparent)
            .onClick(() => {
              if (!this.tapGuard.allow()) return;
              this.activeTab = 2;
            })

          Button({ type: ButtonType.Circle }) {
              Image(
                this.collapsedIds.length > 0
                  ? $r('app.media.ic_expand_all')
                  : $r('app.media.ic_collapse_all')
              )
                .width(18)
                .height(18)
                .fillColor(this.palette.textPrimary)
            }
            .width(34)
            .height(34)
            .backgroundColor(Color.Transparent)
            .enabled(this.activeTab === 0 && this.tocItems.length > 0)
            .opacity(this.activeTab === 0 && this.tocItems.length > 0 ? 1 : 0.28)
            .accessibilityText('展开或折叠大纲')
            .onClick(() => { if (this.tapGuard.allow()) this.toggleCollapseAll(); })
        }
        .width('100%')
        .padding({ left: 6, right: 6, top: 4, bottom: 4 })
        .borderRadius(22)
        .attributeModifier(new GlassSurface<RowAttribute>(this.palette, 'bar'))

        // Current Note Title & Word Count Footer
        Column({ space: 2 }) {
          Text(this.noteTitle || '当前笔记')
            .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.getStatsLabel())
            .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .fontColor(this.palette.textSecondary)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 4, right: 4 })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 8, bottom: 16 })
    }
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .title({ builder: this.OutlineTitle, height: 60 })
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.bg)
    .onTouch((event: TouchEvent) => this.tapGuard.track(event))
    .priorityGesture(
      PanGesture({ direction: PanDirection.Horizontal, distance: 16 })
        .onActionStart(() => this.tapGuard.block())
        .onActionUpdate(() => this.tapGuard.block())
        .onActionEnd((event: GestureEvent) => {
          this.tapGuard.block();
          // Swipe right to dismiss the right-side outline drawer
          if (event.offsetX > 55 && Math.abs(event.offsetX) > Math.abs(event.offsetY) * 1.3) {
            this.onCloseDrawer();
          }
        })
    )
  }
}
