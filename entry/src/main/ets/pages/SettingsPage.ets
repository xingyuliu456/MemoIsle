import { promptAction, router } from '@kit.ArkUI';
import { StorageKeys } from '../common/Constants';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { UnusedAttachment } from '../models/VaultModels';
import { VaultManager } from '../services/VaultManager';
import { IndexService } from '../services/IndexService';
import { SyncEngine } from '../services/sync/SyncEngine';
import { VaultSession } from '../services/VaultSession';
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
    return ThemeManager.getPalette(this.colorMode, this.themePref);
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

  @Builder
  SectionTitle(title: string) {
    Text(title)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.getPalette().textSecondary)
      .padding({ left: 6, top: 6, bottom: 2 })
      .width('100%')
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
        .onClick(() => router.back())

        Text('设置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.getPalette().textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })

      Divider().color(this.getPalette().border)

      Scroll() {
        Column({ space: 10 }) {
          // Group 1: Appearance
          this.SectionTitle('外观与阅读')
          Column({ space: 10 }) {
            Text('主题风格')
              .fontSize(14)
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
                    .fontSize(13)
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

            Row({ space: 10 }) {
              Column({ space: 3 }) {
                Text('当前仓库只读（禁止编辑与推送）')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.getPalette().textPrimary)
                Text('开启后隐藏所有编辑、新建、删除入口，同步时仅拉取远端不推送')
                  .fontSize(12)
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

          // Group 2: Sync & Vault
          this.SectionTitle('同步与仓库')
          Column({ space: 10 }) {
            Row() {
              Column({ space: 3 }) {
                Text('Git 远程仓库')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.getPalette().textPrimary)
                Text(`${this.repoLabel} · 分支 ${this.branchLabel}`)
                  .fontSize(12)
                  .fontColor(this.getPalette().textSecondary)
                Text(`上次同步：${this.formatTime(this.lastSyncTime)} · 待推送 ${this.dirtyCount} 项`)
                  .fontSize(11)
                  .fontColor(this.getPalette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button('配置 ›')
                .type(ButtonType.Capsule)
                .height(32)
                .fontSize(12)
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

          // Group 3: Indexing & Storage Maintenance
          this.SectionTitle('索引与存储维护')
          Column({ space: 0 }) {
            Row() {
              Column({ space: 2 }) {
                Text('重建知识库索引')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.getPalette().textPrimary)
                Text('刷新全文检索、双向链接与关系图谱缓存')
                  .fontSize(12)
                  .fontColor(this.getPalette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button(this.isRebuilding ? '重建中...' : '执行')
                .type(ButtonType.Capsule)
                .height(30)
                .fontSize(12)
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
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.getPalette().textPrimary)
                Text('扫描 ./assets 中不再被笔记引用的孤立图片')
                  .fontSize(12)
                  .fontColor(this.getPalette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button('扫描')
                .type(ButtonType.Capsule)
                .height(30)
                .fontSize(12)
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
                    .fontSize(12)
                    .fontColor(this.getPalette().accent)
                    .padding({ top: 8 })
                } else {
                  Text(`发现 ${this.unusedItems.length} 个未引用附件：`)
                    .fontSize(12)
                    .fontColor(this.getPalette().warning)
                    .padding({ top: 8 })
                  ForEach(this.unusedItems, (item: UnusedAttachment) => {
                    Row() {
                      Column({ space: 2 }) {
                        Text(item.path)
                          .fontSize(12)
                          .fontColor(this.getPalette().textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(this.formatBytes(item.sizeBytes))
                          .fontSize(11)
                          .fontColor(this.getPalette().textSecondary)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      if (!this.readOnlyMode) {
                        Button('删除')
                          .type(ButtonType.Capsule)
                          .height(28)
                          .fontSize(11)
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

          // Group 4: About
          this.SectionTitle('关于')
          Column({ space: 4 }) {
            Text('知屿（MemoIsle）v1.1.2')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
            Text('纯血鸿蒙原生离线优先 Markdown 知识库客户端')
              .fontSize(12)
              .fontColor(this.getPalette().textSecondary)
            Text('独立原创项目，兼容标准 Markdown 与常见双链语法，与第三方笔记软件无隶属关系。')
              .fontSize(11)
              .fontColor(this.getPalette().textSecondary)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .borderRadius(14)
          .backgroundColor(this.getPalette().surface)
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 28 })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
  }
}
