import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { ThemePalette } from './ThemeManager';

// Set only systemMaterial on supported devices. Explicit blur, border, shadow
// or background overrides can mask the system's immersive light settings.
type GlassKind = 'button' | 'accent' | 'bar' | 'footer';

export class GlassSurface<T extends CommonMethod<T>> implements AttributeModifier<T> {
  private palette: ThemePalette;
  private kind: GlassKind;

  constructor(palette: ThemePalette, kind: GlassKind = 'button') {
    this.palette = palette;
    this.kind = kind;
  }

  applyNormalAttribute(instance: T): void {
    const bar = this.kind === 'bar';
    const accent = this.kind === 'accent';
    // Only title descendants are eligible here. Footer controls outside a
    // Tabs bar must always supply their own non-emphasized fallback.
    if (!bar && this.kind !== 'footer' && deviceInfo.sdkApiVersion >= 26 &&
      uiMaterial.isImmersiveMaterialSupported() && uiMaterial.getMaterialInfo().state !== uiMaterial.MaterialState.DISABLE) {
      const options: uiMaterial.ImmersiveOptions = {
        style: uiMaterial.ImmersiveStyle.REGULAR,
        interactive: true,
        lightEffect: {},
        applyShadow: true,
        materialColor: accent ? this.palette.accentSoft : undefined
      };
      instance.systemMaterial(new uiMaterial.ImmersiveMaterial(options));
      return;
    }

    const dark = this.palette.isDark;
    instance.backgroundColor(accent ? this.palette.accentSoft : (dark ? '#B02A3035' : '#CFFFFFFF'))
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .border({ width: 0.7, color: dark ? '#28FFFFFF' : '#1A000000' })
      .shadow({ radius: bar ? 14 : 6, color: dark ? '#33000000' : '#10000000', offsetY: 2 });
  }
}
