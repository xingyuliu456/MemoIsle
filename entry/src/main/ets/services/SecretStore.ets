import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { AppConstants } from '../common/Constants';

const FALLBACK_TOKEN_KEY = 'memoisle_token_fallback';

export class SecretStore {
  private static encoder: util.TextEncoder = new util.TextEncoder();
  private static decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private static fallbackPrefs: preferences.Preferences | null = null;

  public static async init(context: common.UIAbilityContext): Promise<void> {
    if (!SecretStore.fallbackPrefs) {
      try {
        SecretStore.fallbackPrefs = await preferences.getPreferences(context, AppConstants.PREFS_NAME);
      } catch {
        // Ignore init error
      }
    }
  }

  public static async saveToken(token: string, id: string): Promise<void> {
    const clean = token.trim();
    const aliasBytes = SecretStore.encoder.encodeInto(id ? `memoisle_pat_${id}` : AppConstants.ASSET_TOKEN_ALIAS);
    const secretBytes = SecretStore.encoder.encodeInto(clean);

    // Primary: HarmonyOS AssetStoreKit (no IS_PERSISTENT so no restricted permission required)
    try {
      const attr: asset.AssetMap = new Map();
      attr.set(asset.Tag.ALIAS, aliasBytes);
      attr.set(asset.Tag.SECRET, secretBytes);
      attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
      attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attr);
      // Clear any legacy fallback copy once securely stored
      if (SecretStore.fallbackPrefs) {
        await SecretStore.fallbackPrefs.delete(id ? `${FALLBACK_TOKEN_KEY}_${id}` : FALLBACK_TOKEN_KEY);
        await SecretStore.fallbackPrefs.flush();
      }
      return;
    } catch {
      // Fallback to app-private sandbox preferences if AssetStore rejects on specific ROM/emulator
      if (SecretStore.fallbackPrefs) {
        await SecretStore.fallbackPrefs.put(id ? `${FALLBACK_TOKEN_KEY}_${id}` : FALLBACK_TOKEN_KEY, clean);
        await SecretStore.fallbackPrefs.flush();
        return;
      }
      throw new Error('保存私人令牌失败，请重试');
    }
  }

  public static async getToken(id: string): Promise<string> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, SecretStore.encoder.encodeInto(id ? `memoisle_pat_${id}` : AppConstants.ASSET_TOKEN_ALIAS));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);

    try {
      const results: Array<asset.AssetMap> = await asset.query(query);
      if (results.length > 0) {
        const secretVal = results[0].get(asset.Tag.SECRET) as Uint8Array;
        const decoded = SecretStore.decoder.decodeToString(secretVal);
        if (decoded) {
          return decoded;
        }
      }
    } catch {
      // Try fallback below
    }

    if (SecretStore.fallbackPrefs) {
      try {
        const val = (await SecretStore.fallbackPrefs.get(id ? `${FALLBACK_TOKEN_KEY}_${id}` : FALLBACK_TOKEN_KEY, '')) as string;
        return val || '';
      } catch {
        return '';
      }
    }
    return '';
  }

  public static async clearToken(id: string): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, SecretStore.encoder.encodeInto(id ? `memoisle_pat_${id}` : AppConstants.ASSET_TOKEN_ALIAS));
    try {
      await asset.remove(query);
    } catch {
      // Ignore if not found
    }
    if (SecretStore.fallbackPrefs) {
      try {
        await SecretStore.fallbackPrefs.delete(id ? `${FALLBACK_TOKEN_KEY}_${id}` : FALLBACK_TOKEN_KEY);
        await SecretStore.fallbackPrefs.flush();
      } catch {
        // Ignore
      }
    }
  }
}
