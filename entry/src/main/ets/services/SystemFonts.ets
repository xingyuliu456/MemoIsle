import { text } from '@kit.ArkGraphics2D';

export class FontChoice {
  family: string;
  label: string;
  constructor(family: string, label: string) {
    this.family = family;
    this.label = label;
  }
}

export function basicFonts(): FontChoice[] {
  return [
    new FontChoice('', '系统默认'),
    new FontChoice('sans-serif', '无衬线'),
    new FontChoice('serif', '衬线'),
    new FontChoice('monospace', '等宽')
  ];
}

async function describeFont(name: string): Promise<FontChoice | null> {
  try {
    const info = await text.getFontDescriptorByFullName(name, text.SystemFontType.ALL);
    const family = info.fontFamily?.trim() || info.localFamilyName?.trim() || '';
    if (!family || info.symbolic || /emoji|notdef|symbols/i.test(family)) return null;
    return new FontChoice(family, info.localFamilyName?.trim() || family);
  } catch {
    // One unavailable face should not truncate the system font list.
    return null;
  }
}

function rank(font: FontChoice): number {
  if (/[\u3400-\u9fff]|CJK SC|Sans SC/i.test(font.label)) return 0;
  if (/HarmonyOS|Roboto|Noto Sans Mono|^Noto Serif$/i.test(font.family)) return 1;
  return 2;
}

export async function loadSystemFonts(): Promise<FontChoice[]> {
  const names = await text.getSystemFontFullNamesByType(text.SystemFontType.ALL);
  const families = new Map<string, FontChoice>();
  // Query a bounded number of faces at a time, including installed fonts.
  for (let i = 0; i < names.length; i += 12) {
    const batch = await Promise.all(names.slice(i, i + 12).map(describeFont));
    for (const font of batch) {
      if (font && !families.has(font.family)) families.set(font.family, font);
    }
  }
  const sorted = Array.from(families.values()).sort((a: FontChoice, b: FontChoice) =>
    rank(a) - rank(b) || a.label.localeCompare(b.label));
  return basicFonts().concat(sorted);
}
