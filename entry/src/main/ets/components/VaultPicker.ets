import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { ThemePalette, ThemeManager } from '../common/ThemeManager';
import { VaultInfo, VaultSession } from '../services/VaultSession';

@CustomDialog
export struct VaultPicker {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  controller: CustomDialogController;
  palette: ThemePalette = ThemeManager.getPalette(0, 'system');
  onRename: (name: string) => void = () => {};
  @State renameId: string = '';
  @State renameText: string = '';
  onSwitched: () => void = () => {};
  @State items: VaultInfo[] = VaultSession.list();
  @State name: string = '';
  @State newReadOnly: boolean = false;
  @State busy: boolean = false;
  onBusyChange: (busy: boolean) => void = () => {};
  @State message: string = '';

  private setBusy(value: boolean): void {
    this.busy = value;
    this.onBusyChange(value);
  }

  private async select(id: string): Promise<void> {
    this.setBusy(true);
    this.message = '';
    try {
      const target = id || VaultSession.create(this.name, this.newReadOnly);
      await VaultSession.open(getContext(this) as common.UIAbilityContext, target);
      this.onSwitched();
      this.controller.close();
    } catch (err) {
      this.items = VaultSession.list();
      this.message = err instanceof Error ? err.message : '打开失败，请稍后重试';
    } finally {
      this.setBusy(false);
    }
  }

  private async remove(id: string): Promise<void> {
    this.setBusy(true);
    try {
      await VaultSession.remove(getContext(this) as common.UIAbilityContext, id);
      this.items = VaultSession.list();
      this.message = '';
    } catch {
      this.message = '删除未完成，请重试';
    } finally {
      this.setBusy(false);
    }
  }

  private rename(): void {
    try {
      VaultSession.rename(this.renameId, this.renameText);
      this.items = VaultSession.list();
      this.onRename(VaultSession.current().name);
      this.renameId = '';
      this.message = '';
    } catch (err) {
      this.message = err instanceof Error ? err.message : '重命名失败';
    }
  }

  private confirmRemoval(info: VaultInfo): void {
    AlertDialog.show({
      title: `删除「${info.name}」？`,
      message: '将永久删除本机笔记、未同步的修改、索引与令牌。远端 Git 仓库不受影响。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除本机仓库', fontColor: this.palette.danger,
        action: () => { void this.remove(info.id); } }
    });
  }

  build() {
    Column({ space: 14 }) {
      Row() {
        Text('管理仓库').fontSize(this.prefs.uiSize * 19 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontWeight(FontWeight.Bold).fontColor(this.palette.textPrimary)
        Blank()
        Button('完成').fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.palette.accent).backgroundColor(this.palette.accentSoft)
          .onClick(() => this.controller.close())
      }.width('100%')

      if (this.renameId) {
        TextInput({ text: this.renameText, placeholder: '仓库名称' }).maxLength(40)
          .backgroundColor(this.palette.surface).fontColor(this.palette.textPrimary)
          .onChange((value: string) => { this.renameText = value; })
        Row({ space: 10 }) {
          Button('取消').fontColor(this.palette.textSecondary).backgroundColor(this.palette.surface)
            .onClick(() => { this.renameId = ''; this.message = ''; })
          Button('保存名称').backgroundColor(this.palette.accent)
            .enabled(this.renameText.trim().length > 0).onClick(() => this.rename())
        }
      } else {
        List({ space: 8 }) {
          ForEach(this.items, (item: VaultInfo) => {
            ListItem() {
              Row({ space: 8 }) {
                Column({ space: 4 }) {
                  Text(item.name).fontSize(this.prefs.uiSize * 16 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.palette.textPrimary)
                    .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(item.id === VaultSession.current().id ? '当前仓库' : '点击切换')
                    .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.palette.accent)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    if (item.id !== VaultSession.current().id) {
                      void this.select(item.id);
                    }
                  })
                Button('改名').height(34).fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').padding(5)
                  .backgroundColor(Color.Transparent).fontColor(this.palette.accent)
                  .onClick(() => {
                    this.renameId = item.id;
                    this.renameText = item.name;
                    this.message = '';
                  })
                Button(item.readOnly ? '只读' : '可编辑').fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').height(34)
                  .backgroundColor(item.readOnly ? this.palette.accentSoft : this.palette.surfaceElevated)
                  .fontColor(item.readOnly ? this.palette.accent : this.palette.textSecondary)
                  .onClick(() => {
                    try {
                      VaultSession.update(item.id, !item.readOnly, item.expanded);
                      this.items = VaultSession.list();
                    } catch {
                      promptAction.showToast({ message: '请在同步完成后重试' });
                    }
                  })
                if (item.id !== VaultSession.current().id) {
                  Button('删除').fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').height(34).fontColor(this.palette.danger)
                    .backgroundColor(Color.Transparent).padding(4)
                    .onClick(() => this.confirmRemoval(item))
                }
              }.padding(10).width('100%').borderRadius(12).backgroundColor(this.palette.surface)
            }
          }, (item: VaultInfo) => `${item.id}_${item.readOnly}_${item.name}`)
        }.width('100%').constraintSize({ maxHeight: 250 })
        Divider().color(this.palette.border)
        TextInput({ text: this.name, placeholder: '新仓库名称' }).maxLength(40)
          .backgroundColor(this.palette.surface).fontColor(this.palette.textPrimary)
          .onChange((value: string) => { this.name = value; })
        Row({ space: 6 }) {
          Text('只读').fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.palette.textSecondary)
          Toggle({ type: ToggleType.Switch, isOn: this.newReadOnly }).selectedColor(this.palette.accent)
            .onChange((value: boolean) => { this.newReadOnly = value; })
          Blank()
          Button('新建并切换').fontSize(this.prefs.uiSize).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').backgroundColor(this.palette.accent)
            .enabled(this.name.trim().length > 0).onClick(() => { void this.select(''); })
        }.width('100%')
      }
      if (this.busy) {
        LoadingProgress().width(24).height(24).color(this.palette.accent)
      } else if (this.message) {
        Text(this.message).fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontColor(this.palette.danger)
      }
    }.width('92%').constraintSize({ maxWidth: 440 }).padding(18).borderRadius(20)
      .backgroundColor(this.palette.surfaceElevated).enabled(!this.busy)
  }
}
