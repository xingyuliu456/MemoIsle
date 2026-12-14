import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { StorageKeys } from '../common/Constants';
import { ThemeManager, ThemePreference } from '../common/ThemeManager';
import { VaultSession } from '../services/VaultSession';
import { SyncEngine } from '../services/sync/SyncEngine';
import { AppPrefsService } from '../services/AppPrefsService';

const DOMAIN = 0x0001;
const TAG = 'MemoIsleAbility';

export default class EntryAbility extends UIAbility {
  private ready: Promise<void> = Promise.resolve();
  private mainWindow: window.Window | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    const colorMode = this.context.config.colorMode ?? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    AppStorage.setOrCreate<number>(StorageKeys.COLOR_MODE, colorMode);
    AppStorage.setOrCreate<ThemePreference>(StorageKeys.THEME_PREF, 'system');
    AppStorage.setOrCreate<boolean>(StorageKeys.READ_ONLY_MODE, false);
    AppStorage.setOrCreate<string>(StorageKeys.ACTIVE_NOTE_PATH, '');
    AppStorage.setOrCreate<string>(StorageKeys.PENDING_SCROLL_HEADING, '');
    AppStorage.setOrCreate<number>(StorageKeys.DIRTY_COUNT, 0);
    AppStorage.setOrCreate<number>(StorageKeys.LAST_SYNC_TIME, 0);
    AppStorage.setOrCreate<number>(StorageKeys.VAULT_VERSION, 0);
    AppStorage.setOrCreate<number>(StorageKeys.READER_VERSION, 0);

    this.ready = this.prepare();
  }

  private async prepare(): Promise<void> {
    await AppPrefsService.init(this.context);
    this.applySystemBarTheme();
    await VaultSession.init(this.context);
  }

  private applySystemBarTheme(): void {
    if (!this.mainWindow) {
      return;
    }
    const colorMode = AppStorage.get<number>(StorageKeys.COLOR_MODE) ?? 0;
    const pref = AppStorage.get<ThemePreference>(StorageKeys.THEME_PREF) ?? 'system';
    const palette = ThemeManager.getPalette(colorMode, pref);
    try {
      void this.mainWindow.setWindowSystemBarProperties({
        statusBarColor: palette.bg,
        statusBarContentColor: palette.isDark ? '#E6E3DC' : '#1F2328',
        navigationBarColor: palette.bg,
        navigationBarContentColor: palette.isDark ? '#E6E3DC' : '#1F2328'
      });
    } catch {
      // Ignore if device restricts bar color
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      AppStorage.setOrCreate<number>(StorageKeys.COLOR_MODE, newConfig.colorMode);
      this.applySystemBarTheme();
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageCreate');
    try {
      this.mainWindow = windowStage.getMainWindowSync();
      this.applySystemBarTheme();
    } catch {
      // Ignore
    }
    void this.ready.then(() => this.loadIndex(windowStage)).catch(() => {
      hilog.error(DOMAIN, TAG, 'Failed to initialize vault');
      windowStage.loadContent('pages/VaultErrorPage');
    });
  }

  private loadIndex(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load Index page: %{public}s', JSON.stringify(err));
      }
    });
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground');
    this.applySystemBarTheme();
    void this.ready.then(() => SyncEngine.getInstance().autoPullIfEnabled()).catch(() => {});
  }
}
