export const DISPLAY_KEY = 'display_settings';
export const ACCENT_NAMES: string[] = ['松石', '海蓝', '藤紫', '玫瑰', '琥珀', '青松'];
export const LIGHT_ACCENTS: string[] = ['#2E6F6D', '#285EAB', '#7052A3', '#A33F62', '#935615', '#34734B'];
export const DARK_ACCENTS: string[] = ['#5BB5B0', '#82B8F9', '#BCA1F7', '#F29BB4', '#EAB474', '#86C89B'];

export class DisplayPrefs {
  accent: number = 0;
  uiFont: string = '';
  bodyFont: string = '';
  uiSize: number = 14;
  bodySize: number = 16;
  editFirst: boolean = false;
  live: boolean = true;

  static resetAppearance(current: DisplayPrefs): DisplayPrefs {
    const defaults = new DisplayPrefs();
    defaults.editFirst = current.editFirst;
    defaults.live = current.live;
    return defaults;
  }

  constructor(saved?: DisplayPrefs) {
    if (!saved) return;
    if (Number.isInteger(saved.accent) && saved.accent >= 0 && saved.accent < ACCENT_NAMES.length) {
      this.accent = saved.accent;
    }
    if (typeof saved.uiFont === 'string') this.uiFont = saved.uiFont;
    if (typeof saved.bodyFont === 'string') this.bodyFont = saved.bodyFont;
    if (saved.uiSize >= 12 && saved.uiSize <= 17) this.uiSize = saved.uiSize;
    if (saved.bodySize >= 12 && saved.bodySize <= 24) this.bodySize = saved.bodySize;
    this.editFirst = saved.editFirst === true;
    this.live = saved.live !== false;
  }
}
