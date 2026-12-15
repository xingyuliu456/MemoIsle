import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { promptAction, router } from '@kit.ArkUI';
import { AppConstants, StorageKeys } from '../common/Constants';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { SyncConfig, SyncProgress } from '../models/SyncModels';
import { parseRepoUrl, tokenHint, endpoint } from '../services/sync/RepoAddress';
import { VaultSession } from '../services/VaultSession';
import { SyncEngine } from '../services/sync/SyncEngine';

@Entry
@Component
struct SyncConfigPage {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  @StorageProp(StorageKeys.COLOR_MODE) colorMode: number = 0;
  @StorageProp(StorageKeys.THEME_PREF) themePref: ThemePreference = 'system';

  private engine: SyncEngine = SyncEngine.getInstance();
  @State mirror: string = '';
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
    return ThemeManager.getPalette(this.colorMode, this.themePref, this.prefs.accent);
  }

  aboutToAppear(): void {
    const cfg = SyncEngine.getInstance().getConfig();
    this.repoUrl = cfg.repoUrl;
    this.mirror = cfg.provider === 'github' && cfg.apiBase !== 'https://api.github.com' ? cfg.apiBase || '' : '';
    this.branch = cfg.branch || AppConstants.DEFAULT_BRANCH;
    this.autoPull = cfg.autoPullOnForeground;
    void this.checkSavedToken();
  }

  private async checkSavedToken(): Promise<void> {
    const saved = await this.engine.savedToken(this.engine.getConfig());
    this.hasSavedToken = saved.length > 0;
  }

  private buildConfigFromForm(): SyncConfig | null {
    const parsed = parseRepoUrl(this.repoUrl, this.mirror);
    if (!parsed) {
      promptAction.showToast({ message: '请检查 HTTPS 仓库地址和 API 地址' });
      return null;
    }
    return {
      provider: parsed.provider,
      apiBase: parsed.apiBase,
      repoUrl: this.repoUrl.trim(),
      owner: parsed.owner,
      repo: parsed.repo,
      branch: this.branch.trim() || AppConstants.DEFAULT_BRANCH,
      autoPullOnForeground: this.autoPull
    };
  }

  private description(): string {
    const parsed = parseRepoUrl(this.repoUrl, this.mirror);
    return parsed ? `${tokenHint(parsed.provider)}\n${parsed.owner}/${parsed.repo}  →  ${parsed.apiBase}` :
      '支持 Gitee、GitHub、GitCode 和 GitLab（含自建服务）';
  }

  private canReuse(): boolean {
    const parsed = parseRepoUrl(this.repoUrl, this.mirror);
    return !!parsed && this.hasSavedToken && parsed.apiBase === endpoint(this.engine.getConfig());
  }

  onBackPress(): boolean {
    return this.isBusy;
  }

  private async resolveEffectiveToken(cfg: SyncConfig): Promise<string> {
    if (this.tokenInput.trim().length > 0) {
      return this.tokenInput.trim();
    }
    return await this.engine.savedToken(cfg);
  }

  private async handleTestConnection(): Promise<void> {
    const cfg = this.buildConfigFromForm();
    if (!cfg) {
      return;
    }
    this.isBusy = true;
    const token = await this.resolveEffectiveToken(cfg);
    if (!token) {
      this.isBusy = false;
      promptAction.showToast({ message: '请为当前地址填写私人令牌（Personal Access Token）' });
      return;
    }
    this.suggestedBranch = '';
    this.statusMessage = '正在连接远端并校验分支...';
    try {
      const info = await this.engine.testConnection(cfg, token);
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
    this.isBusy = true;
    const token = await this.resolveEffectiveToken(cfg);
    if (!token) {
      this.isBusy = false;
      promptAction.showToast({ message: '请为当前地址填写私人令牌' });
      return;
    }
    this.suggestedBranch = '';
    this.progressValue = 0;
    this.progressTotal = 1;
    this.statusMessage = '正在保存配置并校验分支...';

    try {
      const check = await this.engine.testConnection(cfg, token);
      if (!check.branchExists) {
        this.suggestedBranch = check.defaultBranch;
        this.statusMessage = `无法同步：远端不存在分支 "${cfg.branch}"，远端默认分支为 "${check.defaultBranch}"。请点击下方切换分支后再试。`;
        return;
      }

      this.statusMessage = '正在安全保存令牌与配置...';
      await this.engine.saveConfig(cfg, token);
      this.tokenInput = '';
      this.hasSavedToken = true;

      const res = await this.engine.sync(false, (p: SyncProgress) => {
        this.statusMessage = p.message;
        this.progressValue = p.completed;
        this.progressTotal = Math.max(1, p.total);
      });

      if (res.errorMessage) {
        this.statusMessage = `同步失败：${res.errorMessage}`;
      } else if (res.conflicts.length) {
        this.statusMessage = `已保留 ${res.conflicts.length} 个冲突文件。请在可编辑模式下点击文件树的同步按钮处理。`;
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
        .enabled(!this.isBusy)
        .onClick(() => router.back())

        Text(`Git 同步 · ${VaultSession.current().name}`)
          .fontSize(this.prefs.uiSize * 18 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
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
              .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().accent)
            Text('每个本地仓库独立保存笔记和令牌。自建服务或代理会收到令牌，请核对下方 API 地址。令牌优先存入系统安全存储，不可用时回退至本机应用沙箱。')
              .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontColor(this.getPalette().textSecondary)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .borderRadius(12)
          .backgroundColor(this.getPalette().surface)

          Column({ space: 6 }) {
            Text('Git 仓库地址')
              .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
            TextInput({
              text: this.repoUrl,
              placeholder: 'https://gitee.com/你的用户名/仓库名.git'
            })
              .height(44)
              .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontColor(this.getPalette().textPrimary)
              .backgroundColor(this.getPalette().surface)
              .borderRadius(10)
              .onChange((val: string) => {
                this.repoUrl = val;
                this.mirror = '';
                this.tokenInput = '';
                this.statusMessage = '';
                this.suggestedBranch = '';
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          if (parseRepoUrl(this.repoUrl)?.provider === 'github') {
            Column({ space: 6 }) {
              Text('GitHub API 代理（可选，仅填写可信的 HTTPS 地址）')
                .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textPrimary)
              TextInput({ text: this.mirror, placeholder: '默认 https://api.github.com' })
                .height(44).fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.getPalette().textPrimary)
                .backgroundColor(this.getPalette().surface).borderRadius(10)
                .onChange((value: string) => {
                  this.mirror = value;
                  this.tokenInput = '';
                  this.statusMessage = '';
                })
            }.width('100%').alignItems(HorizontalAlign.Start)
          }

          Column({ space: 6 }) {
            Text('目标分支名称')
              .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
            TextInput({ text: this.branch, placeholder: 'main 或 master' })
              .height(44)
              .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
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
            Text(this.description())
              .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().textPrimary)
            TextInput({
              text: this.tokenInput,
              placeholder: this.canReuse() ? '已保存令牌，留空沿用' : '请输入当前服务的私人令牌'
            })
              .type(InputType.Password)
              .height(44)
              .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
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
                .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.getPalette().textPrimary)
              Text('仅增量拉取远端新内容，不自动推送本地改动')
                .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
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
                .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
                .fontColor(this.getPalette().textPrimary)
              if (this.suggestedBranch) {
                Button(`一键改用远端默认分支「${this.suggestedBranch}」`)
                  .type(ButtonType.Capsule)
                  .height(34)
                  .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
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
        .enabled(!this.isBusy)
        .padding(16)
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
