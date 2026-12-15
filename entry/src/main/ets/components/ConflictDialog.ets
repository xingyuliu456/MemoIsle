import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { ConflictItem, ConflictResolution } from '../models/SyncModels';
import { ThemePalette } from '../common/ThemeManager';

@CustomDialog
export struct ConflictDialog {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  controller: CustomDialogController;
  @Prop conflict: ConflictItem = {
    path: '',
    baseSha: '',
    remoteSha: '',
    localDirty: true,
    deletedLocally: false,
    deletedRemotely: false
  };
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

  onResolve: (choice: ConflictResolution) => void = () => {};

  build() {
    Column({ space: 12 }) {
      Text('检测到双端同步冲突')
        .fontSize(this.prefs.uiSize * 18 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.warning)
        .width('100%')

      Text(`文件：${this.conflict.path}`)
        .fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.textPrimary)
        .width('100%')

      Text('该笔记在你上次同步后，远端与本机同时发生了修改。为防止数据丢失，请选择处理方式：')
        .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontColor(this.palette.textSecondary)
        .width('100%')

      Button('保留远端，并将本机改动另存为冲突副本（推荐）')
        .type(ButtonType.Capsule)
        .width('100%')
        .height(42)
        .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontColor('#FFFFFF')
        .backgroundColor(this.palette.accent)
        .onClick(() => {
          this.controller.close();
          this.onResolve('keep_remote_save_copy');
        })

      Button('以本机版本覆盖远端仓库')
        .type(ButtonType.Capsule)
        .width('100%')
        .height(40)
        .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontColor(this.palette.textPrimary)
        .backgroundColor(this.palette.surface)
        .onClick(() => {
          this.controller.close();
          this.onResolve('overwrite_remote');
        })

      Button('放弃本机改动，完全采用远端版本')
        .type(ButtonType.Capsule)
        .width('100%')
        .height(40)
        .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontColor(this.palette.danger)
        .backgroundColor(this.palette.surface)
        .onClick(() => {
          this.controller.close();
          this.onResolve('discard_local');
        })
    }
    .padding(20)
    .width('90%')
    .borderRadius(16)
    .backgroundColor(this.palette.surfaceElevated)
  }
}
