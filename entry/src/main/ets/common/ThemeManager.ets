import { ConfigurationConstant } from '@kit.AbilityKit';
import { StorageKeys } from './Constants';

export type ThemePreference = 'system' | 'light' | 'dark';

export interface ThemePalette {
  bg: string;
  surface: string;
  surfaceElevated: string;
  border: string;
  textPrimary: string;
  textSecondary: string;
  accent: string;
  accentSoft: string;
  danger: string;
  warning: string;
  isDark: boolean;
}

const LIGHT_PALETTE: ThemePalette = {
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

const DARK_PALETTE: ThemePalette = {
  bg: '#16181A',
  surface: '#1D2023',
  surfaceElevated: '#23272B',
  border: '#2F343A',
  textPrimary: '#E6E3DC',
  textSecondary: '#9BA3AB',
  accent: '#5BB5B0',
  accentSoft: '#295BB5B0',
  danger: '#F56565',
  warning: '#E6B450',
  isDark: true
};

export class ThemeManager {
  public static resolveIsDark(systemMode: number, pref: ThemePreference): boolean {
    if (pref === 'dark') {
      return true;
    }
    if (pref === 'light') {
      return false;
    }
    return systemMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  public static getPalette(systemMode: number, pref: ThemePreference): ThemePalette {
    return ThemeManager.resolveIsDark(systemMode, pref) ? DARK_PALETTE : LIGHT_PALETTE;
  }

  public static getCurrentPalette(): ThemePalette {
    const sysMode = AppStorage.get<number>(StorageKeys.COLOR_MODE) ??
      ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    const pref = AppStorage.get<ThemePreference>(StorageKeys.THEME_PREF) ?? 'system';
    return ThemeManager.getPalette(sysMode, pref);
  }
}
