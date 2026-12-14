import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { StorageKeys } from '../common/Constants';
import { VaultManager } from '../services/VaultManager';
import { IndexService } from '../services/IndexService';
import { SyncEngine } from '../services/sync/SyncEngine';
import { ThemePreference } from '../common/ThemeManager';

const DOMAIN = 0x0001;
const TAG = 'MemoIsleAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    const colorMode = this.context.config.colorMode ?? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    AppStorage.setOrCreate<number>(StorageKeys.COLOR_MODE, colorMode);
    AppStorage.setOrCreate<ThemePreference>(StorageKeys.THEME_PREF, 'system');
    AppStorage.setOrCreate<string>(StorageKeys.ACTIVE_NOTE_PATH, '');
    AppStorage.setOrCreate<string>(StorageKeys.PENDING_SCROLL_HEADING, '');
    AppStorage.setOrCreate<number>(StorageKeys.DIRTY_COUNT, 0);
    AppStorage.setOrCreate<number>(StorageKeys.LAST_SYNC_TIME, 0);
    AppStorage.setOrCreate<number>(StorageKeys.VAULT_VERSION, 0);

    VaultManager.getInstance().init(this.context);
    void IndexService.getInstance().init(this.context);
    void SyncEngine.getInstance().init(this.context);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      AppStorage.setOrCreate<number>(StorageKeys.COLOR_MODE, newConfig.colorMode);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageCreate');
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load Index page: %{public}s', JSON.stringify(err));
      }
    });
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground');
    void SyncEngine.getInstance().autoPullIfEnabled();
  }
}
