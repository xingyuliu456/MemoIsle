export interface Typography {
  bodyFont?: string;
  bodySize?: number;
  accent?: string;
}

export function cssFontFamily(name: string): string {
  if (!name || ['serif', 'sans-serif', 'monospace'].includes(name)) return name;
  return '"' + CSS.escape(name) + '", sans-serif';
}

export function applyTypography(options: Typography): void {
  const style = document.documentElement.style;
  const size = options.bodySize || 16;
  const family = cssFontFamily(options.bodyFont || '');
  for (const el of [document.documentElement, document.body]) {
    el.style.fontSize = size + 'px';
    el.style.fontFamily = family;
  }
  const accent = options.accent || '';
  for (const key of ['--mi-accent', '--mi-link', '--mi-callout-note']) style.setProperty(key, accent);
  style.setProperty('--mi-accent-soft', accent ? accent + '25' : '');
}
