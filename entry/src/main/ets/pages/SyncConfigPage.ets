import { promptAction, router } from '@kit.ArkUI';
import { AppConstants, StorageKeys } from '../common/Constants';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { SyncConfig, SyncProgress } from '../models/SyncModels';
import { SecretStore } from '../services/SecretStore';
import { GiteeSyncProvider } from '../services/sync/GiteeSyncProvider';
import { SyncEngine } from '../services/sync/SyncEngine';

@Entry
@Component
struct SyncConfigPage {
  @StorageProp(StorageKeys.COLOR_MODE) colorMode: number = 0;
  @StorageProp(StorageKeys.THEME_PREF) themePref: ThemePreference = 'system';

  @State repoUrl: string = '';
  @State branch: string = AppConstants.DEFAULT_BRANCH;
  @State tokenInput: string = '';
  @State hasSavedToken: boolean = false;
  @State autoPull: boolean = true;

  @State statusMessage: string = '';
  @State suggestedBranch: string = '';
  @State isBusy: boolean = false;
  @State progressValue: number = 0;
  @State progressTotal: number = 1;

  private getPalette(): ThemePalette {
    return ThemeManager.getPalette(this.colorMode, this.themePref);
  }

  aboutToAppear(): void {
    const cfg = SyncEngine.getInstance().getConfig();
    this.repoUrl = cfg.repoUrl;
    this.branch = cfg.branch || AppConstants.DEFAULT_BRANCH;
    this.autoPull = cfg.autoPullOnForeground;
    void this.checkSavedToken();
  }

  private async checkSavedToken(): Promise<void> {
    const saved = await SecretStore.getToken();
    this.hasSavedToken = saved.length > 0;
  }

  private buildConfigFromForm(): SyncConfig | null {
    const parsed = GiteeSyncProvider.parseRepoUrl(this.repoUrl);
    if (!parsed) {
      promptAction.showToast({ message: '请输入合法的 Gitee 仓库链接，例如 https://gitee.com/用户名/仓库名.git' });
      return null;
    }
    return {
      provider: 'gitee',
      repoUrl: this.repoUrl.trim(),
      owner: parsed.owner,
      repo: parsed.repo,
      branch: this.branch.trim() || AppConstants.DEFAULT_BRANCH,
      autoPullOnForeground: this.autoPull
    };
  }

  private async resolveEffectiveToken(): Promise<string> {
    if (this.tokenInput.trim().length > 0) {
      return this.tokenInput.trim();
    }
    return await SecretStore.getToken();
  }

  private async handleTestConnection(): Promise<void> {
    const cfg = this.buildConfigFromForm();
    if (!cfg) {
      return;
    }
    const token = await this.resolveEffectiveToken();
    if (!token) {
      promptAction.showToast({ message: '请填写 Gitee 私人令牌（Personal Access Token）' });
      return;
    }
    this.isBusy = true;
    this.suggestedBranch = '';
    this.statusMessage = '正在连接 Gitee 并校验分支...';
    try {
      const info = await SyncEngine.getInstance().testConnection(cfg, token);
      this.statusMessage = info.branchExists
        ? `连接成功：${info.summary}`
        : `分支不匹配：${info.summary}`;
      if (!info.branchExists && info.defaultBranch) {
        this.suggestedBranch = info.defaultBranch;
      }
      promptAction.showToast({ message: info.branchExists ? '连接与分支校验通过' : '分支名不匹配，请核对' });
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.statusMessage = `连接失败：${msg}`;
    } finally {
      this.isBusy = false;
    }
  }

  private async handleSaveAndSync(): Promise<void> {
    const cfg = this.buildConfigFromForm();
    if (!cfg) {
      return;
    }
    const token = await this.resolveEffectiveToken();
    if (!token) {
      promptAction.showToast({ message: '请填写 Gitee 私人令牌' });
      return;
    }
    this.isBusy = true;
    this.suggestedBranch = '';
    this.progressValue = 0;
    this.progressTotal = 1;
    this.statusMessage = '正在保存配置并校验分支...';

    try {
      const check = await SyncEngine.getInstance().testConnection(cfg, token);
      if (!check.branchExists) {
        this.suggestedBranch = check.defaultBranch;
        this.statusMessage = `无法同步：远端不存在分支 "${cfg.branch}"，远端默认分支为 "${check.defaultBranch}"。请点击下方切换分支后再试。`;
        return;
      }

      this.statusMessage = '正在安全保存令牌与配置...';
      await SyncEngine.getInstance().saveConfig(cfg, this.tokenInput.trim() || undefined);
      this.hasSavedToken = true;

      const res = await SyncEngine.getInstance().sync(false, (p: SyncProgress) => {
        this.statusMessage = p.message;
        this.progressValue = p.completed;
        this.progressTotal = Math.max(1, p.total);
      });

      if (res.errorMessage) {
        this.statusMessage = `同步失败：${res.errorMessage}`;
      } else {
        this.statusMessage = `同步完成：拉取 ${res.pulledCount} 个文件，推送 ${res.pushedCount} 个文件（分支：${cfg.branch}）`;
        promptAction.showToast({ message: '仓库同步成功' });
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      this.statusMessage = `同步异常：${msg}`;
    } finally {
      this.isBusy = false;
    }
  }

  build() {
    Column() {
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

        Text('Gitee 同步配置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.getPalette().textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })

      Divider().color(this.getPalette().border)

      Scroll() {
        Column({ space: 16 }) {
          Column({ space: 4 }) {
            Text('安全与隐私说明')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().accent)
            Text('笔记仓库保存在应用专属沙箱中，无需公共存储权限；私人令牌通过系统 AssetStoreKit 加密保存，仅直连 Gitee 官方 API。')
              .fontSize(12)
              .fontColor(this.getPalette().textSecondary)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .borderRadius(12)
          .backgroundColor(this.getPalette().surface)

          Column({ space: 6 }) {
            Text('Gitee 仓库地址')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
            TextInput({
              text: this.repoUrl,
              placeholder: 'https://gitee.com/你的用户名/仓库名.git'
            })
              .height(44)
              .fontSize(14)
              .fontColor(this.getPalette().textPrimary)
              .backgroundColor(this.getPalette().surface)
              .borderRadius(10)
              .onChange((val: string) => {
                this.repoUrl = val;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 6 }) {
            Text('目标分支名称（请与 Gitee 网页端实际分支一致，如 main 或 master）')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
            TextInput({ text: this.branch, placeholder: 'main 或 master' })
              .height(44)
              .fontSize(14)
              .fontColor(this.getPalette().textPrimary)
              .backgroundColor(this.getPalette().surface)
              .borderRadius(10)
              .onChange((val: string) => {
                this.branch = val;
                this.suggestedBranch = '';
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 6 }) {
            Text('Gitee 私人令牌（Personal Access Token，需勾选 projects 权限）')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
            TextInput({
              text: this.tokenInput,
              placeholder: this.hasSavedToken ? '已安全保存令牌（留空则保持不变）' : '请输入 Gitee 私人令牌'
            })
              .type(InputType.Password)
              .height(44)
              .fontSize(14)
              .fontColor(this.getPalette().textPrimary)
              .backgroundColor(this.getPalette().surface)
              .borderRadius(10)
              .onChange((val: string) => {
                this.tokenInput = val;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Row() {
            Column({ space: 2 }) {
              Text('应用切回前台时自动拉取更新')
                .fontSize(14)
                .fontColor(this.getPalette().textPrimary)
              Text('仅增量拉取远端新内容，不自动推送本地改动')
                .fontSize(12)
                .fontColor(this.getPalette().textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.autoPull })
              .selectedColor(this.getPalette().accent)
              .onChange((isOn: boolean) => {
                this.autoPull = isOn;
              })
          }
          .width('100%')
          .padding(14)
          .borderRadius(12)
          .backgroundColor(this.getPalette().surface)

          if (this.statusMessage) {
            Column({ space: 10 }) {
              Text(this.statusMessage)
                .fontSize(13)
                .fontColor(this.getPalette().textPrimary)
              if (this.suggestedBranch) {
                Button(`一键改用远端默认分支「${this.suggestedBranch}」`)
                  .type(ButtonType.Capsule)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#FFFFFF')
                  .backgroundColor(this.getPalette().warning)
                  .onClick(() => {
                    this.branch = this.suggestedBranch;
                    this.suggestedBranch = '';
                    this.statusMessage = `已将分支切换为 "${this.branch}"，请点击「保存并立即同步」`;
                  })
              }
              if (this.isBusy) {
                Progress({ value: this.progressValue, total: this.progressTotal, type: ProgressType.Linear })
                  .color(this.getPalette().accent)
                  .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .borderRadius(10)
            .backgroundColor(this.getPalette().surface)
          }

          Row({ space: 10 }) {
            Button('测试连接')
              .type(ButtonType.Capsule)
              .height(44)
              .layoutWeight(1)
              .fontColor(this.getPalette().textPrimary)
              .backgroundColor(this.getPalette().surface)
              .enabled(!this.isBusy)
              .onClick(() => {
                void this.handleTestConnection();
              })

            Button('保存并立即同步')
              .type(ButtonType.Capsule)
              .height(44)
              .layoutWeight(1.4)
              .fontColor('#FFFFFF')
              .backgroundColor(this.getPalette().accent)
              .enabled(!this.isBusy)
              .onClick(() => {
                void this.handleSaveAndSync();
              })
          }
          .width('100%')
        }
        .padding(16)
      }
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
  }
}
