import { DISPLAY_KEY, DisplayPrefs, ACCENT_NAMES, DARK_ACCENTS, LIGHT_ACCENTS } from '../common/DisplayPrefs';
import { promptAction, router } from '@kit.ArkUI';
import { StorageKeys } from '../common/Constants';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { UnusedAttachment } from '../models/VaultModels';
import { VaultManager } from '../services/VaultManager';
import { IndexService } from '../services/IndexService';
import { SyncEngine } from '../services/sync/SyncEngine';
import { VaultSession } from '../services/VaultSession';
import { FontChoice, basicFonts, loadSystemFonts } from '../services/SystemFonts';
import { AppPrefsService } from '../services/AppPrefsService';

interface ThemeOption {
  key: ThemePreference;
  label: string;
}

const THEME_OPTIONS: ThemeOption[] = [
  { key: 'system', label: '跟随系统' },
  { key: 'light', label: '浅色纸面' },
  { key: 'dark', label: '深色炭灰' }
];

@Entry
@Component
struct SettingsPage {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  @StorageProp(StorageKeys.COLOR_MODE) colorMode: number = 0;
  @StorageLink(StorageKeys.THEME_PREF) themePref: ThemePreference = 'system';
  @StorageLink(StorageKeys.READ_ONLY_MODE) readOnlyMode: boolean = false;
  @StorageProp(StorageKeys.LAST_SYNC_TIME) lastSyncTime: number = 0;
  @StorageProp(StorageKeys.DIRTY_COUNT) dirtyCount: number = 0;

  @State unusedItems: UnusedAttachment[] = [];
  @State scannedUnused: boolean = false;
  @State isRebuilding: boolean = false;
  @State repoLabel: string = '未配置';
  @State branchLabel: string = '-';

  private getPalette(): ThemePalette {
    return ThemeManager.getPalette(this.colorMode, this.themePref, this.prefs.accent);
  }

  aboutToAppear(): void {
    this.refreshSyncSummary();
  }

  onPageShow(): void {
    this.refreshSyncSummary();
  }

  private refreshSyncSummary(): void {
    const cfg = SyncEngine.getInstance().getConfig();
    if (cfg.owner && cfg.repo) {
      this.repoLabel = `${cfg.owner}/${cfg.repo}`;
      this.branchLabel = cfg.branch || 'main';
    } else {
      this.repoLabel = '未配置仓库';
      this.branchLabel = '-';
    }
  }

  private formatTime(ts: number): string {
    if (!ts) {
      return '尚未同步';
    }
    const d = new Date(ts);
    const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(
      d.getMinutes()
    )}`;
  }

  private formatBytes(bytes: number): string {
    if (bytes < 1024) {
      return `${bytes} B`;
    }
    if (bytes < 1024 * 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  @State section: string = '';
  @State fonts: FontChoice[] = basicFonts();
  @State loadingFonts: boolean = false;
  private fontsLoaded: boolean = false;

  private changeSection(name: string): void {
    this.section = name;
    if (name === '外观' && !this.fontsLoaded && !this.loadingFonts) void this.refreshFonts();
  }

  private async refreshFonts(): Promise<void> {
    this.loadingFonts = true;
    try {
      this.fonts = await loadSystemFonts();
      this.fontsLoaded = this.fonts.length > basicFonts().length;
    } catch {
      promptAction.showToast({ message: '暂时无法读取系统字体，仍可选择通用字体' });
    } finally {
      this.loadingFonts = false;
    }
  }

  private fontOptions(): SelectOption[] {
    return this.fonts.map((item: FontChoice): SelectOption => {
      return { value: item.label };
    });
  }

  private fontLabel(body: boolean): string {
    const family = body ? this.prefs.bodyFont : this.prefs.uiFont;
    return this.fonts.find((item: FontChoice) => item.family === family)?.label ?? family;
  }

  private restoreAppearance(): void {
    this.themePref = 'system';
    void AppPrefsService.setThemePref('system');
    this.prefs = DisplayPrefs.resetAppearance(this.prefs);
    this.saveDisplay();
  }

  onBackPress(): boolean {
    if (!this.section) return false;
    this.changeSection('');
    return true;
  }

  private saveDisplay(): void {
    AppPrefsService.setDisplay(this.prefs).catch(() => {
      promptAction.showToast({ message: '设置未能保存到本机' });
    });
  }

  private resizeFont(body: boolean, step: number): void {
    if (body) this.prefs.bodySize = Math.max(12, Math.min(24, this.prefs.bodySize + step));
    else this.prefs.uiSize = Math.max(12, Math.min(17, this.prefs.uiSize + step));
    this.saveDisplay();
  }

  @Builder
  FontPicker(body: boolean) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text(body ? '正文字体' : '界面字体').fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textPrimary)
        Blank()
        Select(this.fontOptions())
          .value(this.fontLabel(body))
          .enabled(!this.loadingFonts)
          .fontColor(this.getPalette().accent)
          .backgroundColor(this.getPalette().surfaceElevated)
          .constraintSize({ maxWidth: '68%' })
          .onSelect((i: number) => {
            const name = this.fonts[i]?.family ?? '';
            if (body) this.prefs.bodyFont = name;
            else this.prefs.uiFont = name;
            this.saveDisplay();
          })
      }.width('100%')
      Row({ space: 10 }) {
        Text(body ? '正文示例 Aa' : '界面示例 Aa')
          .fontFamily((body ? this.prefs.bodyFont : this.prefs.uiFont) || 'HarmonyOS Sans')
          .fontSize(body ? this.prefs.bodySize : this.prefs.uiSize)
          .fontColor(this.getPalette().textPrimary).layoutWeight(1)
        Button('−').width(36).height(36).fontColor(this.getPalette().accent)
          .backgroundColor(this.getPalette().accentSoft).onClick(() => this.resizeFont(body, -1))
        Text(String(body ? this.prefs.bodySize : this.prefs.uiSize))
          .fontColor(this.getPalette().textPrimary).fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        Button('+').width(36).height(36).fontColor(this.getPalette().accent)
          .backgroundColor(this.getPalette().accentSoft).onClick(() => this.resizeFont(body, 1))
      }.width('100%')
    }.width('100%').padding(14).borderRadius(14).backgroundColor(this.getPalette().surface)
  }

  @Builder
  EditChoice(mode: boolean) {
    Text(mode ? '默认编辑模式' : '新标签页的默认视图')
      .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textPrimary)
    Row({ space: 8 }) {
      ForEach([mode, !mode], (enabled: boolean) => {
        Button(mode ? (enabled ? '实时预览' : '源码模式') : (enabled ? '编辑' : '阅读'))
          .height(38).layoutWeight(1).fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor((mode ? this.prefs.live : this.prefs.editFirst) === enabled ?
            this.getPalette().accent : this.getPalette().textSecondary)
          .backgroundColor((mode ? this.prefs.live : this.prefs.editFirst) === enabled ?
            this.getPalette().accentSoft : this.getPalette().surfaceElevated)
          .onClick(() => {
            if (mode) this.prefs.live = enabled;
            else this.prefs.editFirst = enabled;
            this.saveDisplay();
          })
      }, (enabled: boolean) => String(enabled))
    }.width('100%')
  }

  build() {
    Column() {
      // Header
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
        .onClick(() => { if (!this.onBackPress()) router.back(); })

        Text(this.section || '设置')
          .fontSize(this.prefs.uiSize * 18 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontWeight(FontWeight.Bold)
          .fontColor(this.getPalette().textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })

      Divider().color(this.getPalette().border)

      Scroll() {
        Column({ space: 10 }) {
          if (!this.section) {
            ForEach(['外观', '编辑', '同步', '索引与存储', '关于'], (title: string) => {
              Row() {
                Text(title).fontSize(this.prefs.uiSize * 16 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textPrimary).layoutWeight(1)
                Image($r('app.media.ic_back')).width(16).height(16).rotate({ angle: 180 })
                  .fillColor(this.getPalette().textSecondary)
              }
              .width('100%').padding(16).backgroundColor(this.getPalette().surface).borderRadius(14)
              .onClick(() => this.changeSection(title))
            }, (title: string) => title)
          } else if (this.section === '外观') {
            Column({ space: 10 }) {
              Text('主题风格')
                .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontWeight(FontWeight.Medium)
                .fontColor(this.getPalette().textPrimary)

              Row({ space: 8 }) {
                ForEach(
                  THEME_OPTIONS,
                  (opt: ThemeOption) => {
                    Button(opt.label)
                      .type(ButtonType.Capsule)
                      .height(36)
                      .layoutWeight(1)
                      .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                      .fontColor(this.themePref === opt.key ? '#FFFFFF' : this.getPalette().textPrimary)
                      .backgroundColor(
                        this.themePref === opt.key ? this.getPalette().accent : this.getPalette().surfaceElevated
                      )
                      .onClick(() => {
                        this.themePref = opt.key;
                        void AppPrefsService.setThemePref(opt.key);
                      })
                  },
                  (opt: ThemeOption) => opt.key
                )
              }
              .width('100%')

              Divider().color(this.getPalette().border).margin({ top: 4, bottom: 2 })
              Text('主题色 · ' + ACCENT_NAMES[this.prefs.accent]).fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textPrimary)
              Row() {
                ForEach(ACCENT_NAMES, (label: string, i: number) => {
                  Button(this.prefs.accent === i ? '✓' : '', { type: ButtonType.Circle })
                    .width(34).height(34).accessibilityText(label)
                    .fontColor(this.getPalette().isDark ? '#16181A' : '#FFFFFF')
                    .backgroundColor(this.getPalette().isDark ? DARK_ACCENTS[i] : LIGHT_ACCENTS[i])
                    .onClick(() => { this.prefs.accent = i; this.saveDisplay(); })
                }, (label: string) => label)
              }.width('100%').justifyContent(FlexAlign.SpaceBetween)
            }
            .width('100%').padding(14).borderRadius(14)
            .alignItems(HorizontalAlign.Start).backgroundColor(this.getPalette().surface)
            if (this.loadingFonts) {
              Text('正在读取系统字体…').fontSize(12).fontColor(this.getPalette().textSecondary)
            }
            this.FontPicker(false)
            this.FontPicker(true)
            Button('恢复默认外观')
              .width('100%').height(44).fontSize(this.prefs.uiSize)
              .fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontColor(this.getPalette().accent).backgroundColor(this.getPalette().accentSoft)
              .onClick(() => this.restoreAppearance())
          } else if (this.section === '编辑') {
            Column({ space: 12 }) {
              this.EditChoice(false)
              this.EditChoice(true)
              Text('实时预览会显示当前段落的源码，其他段落按 Markdown 排版。只读仓库始终以阅读视图打开。')
                .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textSecondary)
              Divider().color(this.getPalette().border)

              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Text('当前仓库只读（禁止编辑与推送）')
                    .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.getPalette().textPrimary)
                  Text('开启后隐藏所有编辑、新建、删除入口，同步时仅拉取远端不推送')
                    .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontColor(this.getPalette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.readOnlyMode })
                  .selectedColor(this.getPalette().accent)
                  .onChange((isOn: boolean) => {
                    const info = VaultSession.current();
                    try {
                      VaultSession.update(info.id, isOn, info.expanded);
                    } catch {
                      promptAction.showToast({ message: '暂时无法修改，请稍后再试' });
                      return;
                    }
                    promptAction.showToast({
                      message: isOn ? '已开启只读防误改模式' : '已恢复编辑与推送权限'
                    });
                  })
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .borderRadius(14)
            .backgroundColor(this.getPalette().surface)
          } else if (this.section === '同步') {
            Column({ space: 10 }) {
              Row() {
                Column({ space: 3 }) {
                  Text('Git 远程仓库')
                    .fontSize(this.prefs.uiSize * 15 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.getPalette().textPrimary)
                  Text(`${this.repoLabel} · 分支 ${this.branchLabel}`)
                    .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontColor(this.getPalette().textSecondary)
                  Text(`上次同步：${this.formatTime(this.lastSyncTime)} · 待推送 ${this.dirtyCount} 项`)
                    .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontColor(this.getPalette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button('配置 ›')
                  .type(ButtonType.Capsule)
                  .height(32)
                  .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.getPalette().accent)
                  .backgroundColor(this.getPalette().accentSoft)
                  .onClick(() => {
                    void router.pushUrl({ url: 'pages/SyncConfigPage' });
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(14)
            .borderRadius(14)
            .backgroundColor(this.getPalette().surface)
          } else if (this.section === '索引与存储') {
            Column({ space: 0 }) {
              Row() {
                Column({ space: 2 }) {
                  Text('重建知识库索引')
                    .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.getPalette().textPrimary)
                  Text('刷新全文检索、双向链接与关系图谱缓存')
                    .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontColor(this.getPalette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button(this.isRebuilding ? '重建中...' : '执行')
                  .type(ButtonType.Capsule)
                  .height(30)
                  .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.getPalette().textPrimary)
                  .backgroundColor(this.getPalette().surfaceElevated)
                  .enabled(!this.isRebuilding)
                  .onClick(async () => {
                    this.isRebuilding = true;
                    await IndexService.getInstance().rebuildAll();
                    this.isRebuilding = false;
                    promptAction.showToast({ message: '索引重建完成' });
                  })
              }
              .width('100%')
              .padding({ top: 4, bottom: 12 })

              Divider().color(this.getPalette().border)

              Row() {
                Column({ space: 2 }) {
                  Text('未引用图片附件清理')
                    .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.getPalette().textPrimary)
                  Text('扫描 ./assets 中不再被笔记引用的孤立图片')
                    .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                    .fontColor(this.getPalette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button('扫描')
                  .type(ButtonType.Capsule)
                  .height(30)
                  .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                  .fontColor(this.getPalette().textPrimary)
                  .backgroundColor(this.getPalette().surfaceElevated)
                  .onClick(() => {
                    this.unusedItems = VaultManager.getInstance().findUnusedAttachments();
                    this.scannedUnused = true;
                  })
              }
              .width('100%')
              .padding({ top: 12, bottom: 4 })

              if (this.scannedUnused) {
                Column({ space: 6 }) {
                  if (this.unusedItems.length === 0) {
                    Text('很干净！当前没有未被任何笔记引用的图片附件。')
                      .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                      .fontColor(this.getPalette().accent)
                      .padding({ top: 8 })
                  } else {
                    Text(`发现 ${this.unusedItems.length} 个未引用附件：`)
                      .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                      .fontColor(this.getPalette().warning)
                      .padding({ top: 8 })
                    ForEach(this.unusedItems, (item: UnusedAttachment) => {
                      Row() {
                        Column({ space: 2 }) {
                          Text(item.path)
                            .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                            .fontColor(this.getPalette().textPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(this.formatBytes(item.sizeBytes))
                            .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                            .fontColor(this.getPalette().textSecondary)
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        if (!this.readOnlyMode) {
                          Button('删除')
                            .type(ButtonType.Capsule)
                            .height(28)
                            .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                            .fontColor(this.getPalette().danger)
                            .backgroundColor(this.getPalette().surfaceElevated)
                            .onClick(() => {
                              VaultManager.getInstance().deletePath(item.path);
                              SyncEngine.getInstance().markLocalDeleted(item.path);
                              this.unusedItems = this.unusedItems.filter(
                                (x: UnusedAttachment) => x.path !== item.path
                              );
                            })
                        }
                      }
                      .width('100%')
                      .padding({ top: 4, bottom: 4 })
                    }, (item: UnusedAttachment) => item.path)
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')
            .padding(14)
            .borderRadius(14)
            .backgroundColor(this.getPalette().surface)
          } else if (this.section === '关于') {
            Column({ space: 4 }) {
              Text('知屿（MemoIsle）v1.2.0')
                .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontWeight(FontWeight.Medium)
                .fontColor(this.getPalette().textPrimary)
              Text('纯血鸿蒙原生离线优先 Markdown 知识库客户端')
                .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.getPalette().textSecondary)
              Text('独立原创项目，兼容标准 Markdown 与常见双链语法，与第三方笔记软件无隶属关系。')
                .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.getPalette().textSecondary)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .borderRadius(14)
            .backgroundColor(this.getPalette().surface)
          }
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 28 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
  }
}
