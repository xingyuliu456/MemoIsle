export class AppConstants {
  public static readonly APP_ORIGIN: string = 'https://app.memoisle.local/';
  public static readonly VAULT_ORIGIN: string = 'https://vault.memoisle.local/';
  public static readonly VAULT_DIR_NAME: string = 'vault';
  public static readonly MANIFEST_FILE_NAME: string = 'sync_manifest.json';
  public static readonly PREFS_NAME: string = 'memoisle_prefs';
  public static readonly ASSET_TOKEN_ALIAS: string = 'memoisle_gitee_pat';
  public static readonly DB_NAME: string = 'memoisle_index.db';
  public static readonly DEFAULT_BRANCH: string = 'main';
  public static readonly DEFAULT_ATTACHMENTS_DIR: string = 'assets';
  public static readonly SYNC_CONCURRENCY: number = 6;
  public static readonly WELCOME_NOTE_PATH: string = '欢迎使用知屿.md';
}

export class StorageKeys {
  public static readonly COLOR_MODE: string = 'memoisle_color_mode';
  public static readonly THEME_PREF: string = 'memoisle_theme_pref';
  public static readonly ACTIVE_NOTE_PATH: string = 'memoisle_active_note_path';
  public static readonly PENDING_SCROLL_HEADING: string = 'memoisle_pending_heading';
  public static readonly DIRTY_COUNT: string = 'memoisle_dirty_count';
  public static readonly LAST_SYNC_TIME: string = 'memoisle_last_sync_time';
  public static readonly READER_VERSION: string = 'memoisle_reader_version';
  public static readonly VAULT_VERSION: string = 'memoisle_vault_version';
  public static readonly READ_ONLY_MODE: string = 'memoisle_read_only_mode';
}
