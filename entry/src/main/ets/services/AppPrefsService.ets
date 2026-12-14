import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { AppConstants, StorageKeys } from '../common/Constants';
import { ThemePreference } from '../common/ThemeManager';

const KEY_THEME_PREF = 'app_theme_pref';
const KEY_READ_ONLY = 'app_read_only_mode';

export class AppPrefsService {
  private static prefs: preferences.Preferences | null = null;

  public static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      AppPrefsService.prefs = await preferences.getPreferences(context, AppConstants.PREFS_NAME);
      const savedTheme = (await AppPrefsService.prefs.get(KEY_THEME_PREF, 'system')) as string;
      if (savedTheme === 'light' || savedTheme === 'dark' || savedTheme === 'system') {
        AppStorage.setOrCreate<ThemePreference>(StorageKeys.THEME_PREF, savedTheme);
      }
      const savedReadOnly = (await AppPrefsService.prefs.get(KEY_READ_ONLY, false)) as boolean;
      AppStorage.setOrCreate<boolean>(StorageKeys.READ_ONLY_MODE, Boolean(savedReadOnly));
    } catch {
      // Keep default AppStorage values
    }
  }

  public static async setThemePref(pref: ThemePreference): Promise<void> {
    AppStorage.setOrCreate<ThemePreference>(StorageKeys.THEME_PREF, pref);
    if (AppPrefsService.prefs) {
      try {
        await AppPrefsService.prefs.put(KEY_THEME_PREF, pref);
        await AppPrefsService.prefs.flush();
      } catch {
        // Ignore persistence failure
      }
    }
  }

  public static async setReadOnlyMode(enabled: boolean): Promise<void> {
    AppStorage.setOrCreate<boolean>(StorageKeys.READ_ONLY_MODE, enabled);
    if (AppPrefsService.prefs) {
      try {
        await AppPrefsService.prefs.put(KEY_READ_ONLY, enabled);
        await AppPrefsService.prefs.flush();
      } catch {
        // Ignore persistence failure
      }
    }
  }
}
