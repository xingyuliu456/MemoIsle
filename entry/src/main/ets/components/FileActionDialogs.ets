import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { ThemePalette } from '../common/ThemeManager';

@CustomDialog
export struct NameInputDialog {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  controller: CustomDialogController;
  @Prop title: string = '请输入名称';
  @Prop placeholder: string = '';
  @Prop initialValue: string = '';
  @Prop confirmLabel: string = '确定';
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

  @State inputVal: string = '';
  onConfirm: (value: string) => void = () => {};

  aboutToAppear(): void {
    this.inputVal = this.initialValue;
  }

  build() {
    Column({ space: 14 }) {
      Text(this.title)
        .fontSize(this.prefs.uiSize * 17 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.textPrimary)
        .width('100%')

      TextInput({ text: this.inputVal, placeholder: this.placeholder })
        .height(42)
        .fontSize(this.prefs.uiSize * 15 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
        .fontColor(this.palette.textPrimary)
        .backgroundColor(this.palette.surface)
        .borderRadius(10)
        .onChange((val: string) => {
          this.inputVal = val;
        })

      Row({ space: 10 }) {
        Button('取消')
          .type(ButtonType.Capsule)
          .height(38)
          .layoutWeight(1)
          .fontColor(this.palette.textSecondary)
          .backgroundColor(this.palette.surface)
          .onClick(() => this.controller.close())

        Button(this.confirmLabel)
          .type(ButtonType.Capsule)
          .height(38)
          .layoutWeight(1)
          .fontColor('#FFFFFF')
          .backgroundColor(this.palette.accent)
          .onClick(() => {
            const trimmed = this.inputVal.trim();
            if (trimmed) {
              this.controller.close();
              this.onConfirm(trimmed);
            }
          })
      }
      .width('100%')
    }
    .padding(20)
    .width('88%')
    .borderRadius(16)
    .backgroundColor(this.palette.surfaceElevated)
  }
}
