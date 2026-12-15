import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { AppConstants, StorageKeys } from '../common/Constants';
import { ThemePreference } from '../common/ThemeManager';

import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';

const KEY_THEME_PREF = 'app_theme_pref';

export class AppPrefsService {
  private static prefs: preferences.Preferences | null = null;

  public static async init(context: common.UIAbilityContext): Promise<void> {
    try {
      AppPrefsService.prefs = await preferences.getPreferences(context, AppConstants.PREFS_NAME);
      const savedTheme = (await AppPrefsService.prefs.get(KEY_THEME_PREF, 'system')) as string;
      if (savedTheme === 'light' || savedTheme === 'dark' || savedTheme === 'system') {
        AppStorage.setOrCreate<ThemePreference>(StorageKeys.THEME_PREF, savedTheme);
      }
      const saved = await AppPrefsService.prefs.get(DISPLAY_KEY, '{}') as string;
      AppStorage.setOrCreate<DisplayPrefs>(DISPLAY_KEY, new DisplayPrefs(JSON.parse(saved) as DisplayPrefs));
    } catch {
      // Keep default AppStorage values
    }
  }

  public static async setDisplay(value: DisplayPrefs): Promise<void> {
    const copy = new DisplayPrefs(value);
    AppStorage.setOrCreate<DisplayPrefs>(DISPLAY_KEY, copy);
    if (AppPrefsService.prefs) {
      AppPrefsService.prefs.putSync(DISPLAY_KEY, JSON.stringify(copy));
      await AppPrefsService.prefs.flush();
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
}
