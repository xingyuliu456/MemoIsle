import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
@Entry
@Component
struct VaultErrorPage {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  build() {
    Column({ space: 12 }) {
      Text('暂时无法打开仓库').fontSize(this.prefs.uiSize * 20 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').fontWeight(FontWeight.Bold)
      Text('请确认设备已解锁且存储空间充足，然后重新启动知屿。为保护本地笔记，已暂停同步。请勿卸载或清除应用数据。')
        .fontSize(this.prefs.uiSize * 15 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans').lineHeight(24)
    }.padding(28).width('100%').height('100%').justifyContent(FlexAlign.Center)
  }
}
