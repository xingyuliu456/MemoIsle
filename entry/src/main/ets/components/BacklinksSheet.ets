import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { LinkEdgeRecord } from '../models/VaultModels';
import { PathUtils } from '../common/PathUtils';
import { ThemePalette } from '../common/ThemeManager';

@Component
export struct BacklinksSheet {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  @Prop backlinks: LinkEdgeRecord[] = [];
  @Prop outlinks: LinkEdgeRecord[] = [];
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

  onSelectNote: (path: string) => void = () => {};
  onClose: () => void = () => {};

  @State activeTab: number = 0;

  build() {
    Column() {
      Row() {
        Text('双链关系')
          .fontSize(this.prefs.uiSize * 17 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)

        Button('关闭')
          .type(ButtonType.Capsule)
          .height(30)
          .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.palette.textSecondary)
          .backgroundColor(this.palette.surface)
          .onClick(() => this.onClose())
      }
      .width('100%')
      .padding({ left: 18, right: 14, top: 14, bottom: 10 })

      Row({ space: 8 }) {
        Button(`反向链接 (${this.backlinks.length})`)
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.activeTab === 0 ? '#FFFFFF' : this.palette.textPrimary)
          .backgroundColor(this.activeTab === 0 ? this.palette.accent : this.palette.surface)
          .onClick(() => {
            this.activeTab = 0;
          })

        Button(`出链 (${this.outlinks.length})`)
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.activeTab === 1 ? '#FFFFFF' : this.palette.textPrimary)
          .backgroundColor(this.activeTab === 1 ? this.palette.accent : this.palette.surface)
          .onClick(() => {
            this.activeTab = 1;
          })
      }
      .width('100%')
      .padding({ left: 18, right: 18, bottom: 10 })

      Divider().color(this.palette.border)

      List({ space: 8 }) {
        if (this.activeTab === 0) {
          if (this.backlinks.length === 0) {
            ListItem() {
              Text('暂无其他笔记引用当前页面')
                .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.palette.textSecondary)
                .padding(24)
                .width('100%')
                .textAlign(TextAlign.Center)
            }
          } else {
            ForEach(this.backlinks, (edge: LinkEdgeRecord, idx: number) => {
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
                .borderRadius(10)
                .backgroundColor(this.palette.surface)
                .onClick(() => this.onSelectNote(edge.sourcePath))
              }
            }, (edge: LinkEdgeRecord, idx: number) => `in_${edge.sourcePath}_${idx}`)
          }
        } else {
          if (this.outlinks.length === 0) {
            ListItem() {
              Text('当前笔记未链接到其他内部笔记')
                .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.palette.textSecondary)
                .padding(24)
                .width('100%')
                .textAlign(TextAlign.Center)
            }
          } else {
            ForEach(this.outlinks, (edge: LinkEdgeRecord, idx: number) => {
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
                .borderRadius(10)
                .backgroundColor(this.palette.surface)
                .onClick(() => this.onSelectNote(edge.targetPath))
              }
            }, (edge: LinkEdgeRecord, idx: number) => `out_${edge.targetPath}_${idx}`)
          }
        }
      }
      .padding({ left: 16, right: 16, top: 10, bottom: 20 })
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('65%')
    .backgroundColor(this.palette.bg)
    .borderRadius({ topLeft: 20, topRight: 20 })
  }
}
