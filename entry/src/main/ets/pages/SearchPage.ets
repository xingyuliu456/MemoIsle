import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { router } from '@kit.ArkUI';
import { StorageKeys } from '../common/Constants';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { SearchHit, SearchMatchArea } from '../models/VaultModels';
import { IndexService } from '../services/IndexService';

@Entry
@Component
struct SearchPage {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  @StorageProp(StorageKeys.COLOR_MODE) colorMode: number = 0;
  @StorageProp(StorageKeys.THEME_PREF) themePref: ThemePreference = 'system';

  @State query: string = '';
  @State results: SearchHit[] = [];
  @State isSearching: boolean = false;
  private debounceTimer: number = -1;

  private getPalette(): ThemePalette {
    return ThemeManager.getPalette(this.colorMode, this.themePref, this.prefs.accent);
  }

  private runSearch(text: string): void {
    this.query = text;
    if (this.debounceTimer !== -1) {
      clearTimeout(this.debounceTimer);
    }
    if (!text.trim()) {
      this.results = [];
      return;
    }
    this.debounceTimer = setTimeout(async () => {
      this.isSearching = true;
      this.results = await IndexService.getInstance().searchNotes(text);
      this.isSearching = false;
    }, 180);
  }

  private areaBadge(area: SearchMatchArea): string {
    if (area === 'title') {
      return '标题';
    }
    if (area === 'heading') {
      return '大纲';
    }
    return '正文';
  }

  build() {
    Column() {
      // Search top bar
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_back'))
            .width(20)
            .height(20)
            .fillColor(this.getPalette().textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(this.getPalette().surface)
        .onClick(() => router.back())

        Search({ value: this.query, placeholder: '搜索文件名、标题或正文关键词...' })
          .height(40)
          .backgroundColor(this.getPalette().surface)
          .fontColor(this.getPalette().textPrimary)
          .placeholderColor(this.getPalette().textSecondary)
          .layoutWeight(1)
          .onChange((val: string) => this.runSearch(val))
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })

      Divider().color(this.getPalette().border)

      if (this.isSearching) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.getPalette().accent)
          Text('正在检索知识库...').fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textSecondary)
        }
        .margin({ top: 32 })
      } else if (this.query.trim().length === 0) {
        Text('输入关键词以检索整个知识库（支持标题、大纲与全文）')
          .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.getPalette().textSecondary)
          .margin({ top: 48 })
      } else if (this.results.length === 0) {
        Text(`未找到包含「${this.query}」的笔记`)
          .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.getPalette().textSecondary)
          .margin({ top: 48 })
      } else {
        List({ space: 8 }) {
          ForEach(this.results, (hit: SearchHit) => {
            ListItem() {
              Column({ space: 5 }) {
                Row({ space: 6 }) {
                  Text(hit.title)
                    .fontSize(this.prefs.uiSize * 15 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.getPalette().textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  Text(this.areaBadge(hit.matchArea))
                    .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontColor(this.getPalette().accent)
                    .backgroundColor(this.getPalette().accentSoft)
                    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    .borderRadius(6)
                }
                .width('100%')

                Text(hit.path)
                  .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.getPalette().textSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                Text(hit.snippet)
                  .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.getPalette().textSecondary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(12)
              .borderRadius(12)
              .backgroundColor(this.getPalette().surface)
              .onClick(() => {
                AppStorage.setOrCreate<string>(StorageKeys.ACTIVE_NOTE_PATH, hit.path);
                router.back();
              })
            }
          }, (hit: SearchHit) => hit.path)
        }
        .padding({ left: 14, right: 14, top: 10, bottom: 24 })
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
  }
}
