import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { AppConstants, StorageKeys } from '../common/Constants';
import { PathUtils } from '../common/PathUtils';
import { VaultManager } from './VaultManager';
import { IndexService } from './IndexService';
import { SecretStore } from './SecretStore';
import { SyncEngine } from './sync/SyncEngine';
import { writeJson } from './SandboxJson';

export interface VaultInfo {
  id: string;
  name: string;
  readOnly: boolean;
  expanded: string[];
  lastNote?: string;
  treeOffset?: number;
}

interface Registry {
  activeId: string;
  vaults: VaultInfo[];
}

export class VaultSession {
  private static registry: Registry = { activeId: '', vaults: [] };
  private static root: string = '';
  private static switching: boolean = false;

  public static current(): VaultInfo {
    return VaultSession.find(VaultSession.registry.activeId);
  }

  public static list(): VaultInfo[] {
    return VaultSession.registry.vaults.slice();
  }

  private static find(id: string): VaultInfo {
    const info = VaultSession.registry.vaults.find((v: VaultInfo) => v.id === id);
    if (!info || !/^[a-zA-Z0-9_-]+$/.test(id)) {
      throw new Error('仓库记录无效');
    }
    return info;
  }

  private static dir(id: string): string {
    return `${VaultSession.root}/vaults/${id}`;
  }

  private static dbName(id: string): string {
    return `memoisle_index_${id}.db`;
  }

  private static save(next: Registry): void {
    writeJson(`${VaultSession.root}/vaults.json`, next);
    VaultSession.registry = next;
  }

  public static async init(ctx: common.UIAbilityContext): Promise<void> {
    VaultSession.root = ctx.filesDir;
    await SecretStore.init(ctx);
    const path = `${ctx.filesDir}/vaults.json`;
    const first = !fileIo.accessSync(path);
    if (first) {
      await VaultSession.migrate(ctx);
    } else {
      VaultSession.registry = JSON.parse(fileIo.readTextSync(path)) as Registry;
    }
    await VaultSession.open(ctx, VaultSession.current().id, first);
  }

  private static async migrate(ctx: common.UIAbilityContext): Promise<void> {
    const id = 'default';
    const dir = VaultSession.dir(id);
    const prefs = await preferences.getPreferences(ctx, AppConstants.PREFS_NAME);
    const readOnly = (await prefs.get('app_read_only_mode', false)) as boolean;
    const config = (await prefs.get('sync_config_json', '')) as string;
    if (!fileIo.accessSync(dir)) {
      fileIo.mkdirSync(dir, true);
    }
    // Rename within filesDir, then publish the registry last. An interrupted move can resume.
    const legacy = `${ctx.filesDir}/${AppConstants.VAULT_DIR_NAME}`;
    const manifest = `${ctx.filesDir}/${AppConstants.MANIFEST_FILE_NAME}`;
    if (fileIo.accessSync(legacy)) {
      if (fileIo.accessSync(`${dir}/files`)) {
        throw new Error('检测到两份旧仓库，已停止迁移以保留原文件');
      }
      fileIo.renameSync(legacy, `${dir}/files`);
    }
    if (fileIo.accessSync(manifest)) {
      fileIo.renameSync(manifest, `${dir}/${AppConstants.MANIFEST_FILE_NAME}`);
    }
    if (config) {
      writeJson(`${dir}/sync_config.json`, JSON.parse(config) as Object);
    }
    const oldToken = await SecretStore.getToken('');
    if (oldToken) {
      await SecretStore.saveToken(oldToken, id);
      if (await SecretStore.getToken(id) !== oldToken) {
        throw new Error('旧仓库令牌迁移失败，请重试');
      }
      await SecretStore.clearToken('');
    }
    const info: VaultInfo = { id, name: '知屿 · 仓库', readOnly, expanded: [] };
    VaultSession.save({ activeId: id, vaults: [info] });
    // The old full-text database is derived data and may contain private note bodies.
    try {
      await relationalStore.deleteRdbStore(ctx, AppConstants.DB_NAME);
      await prefs.delete('sync_config_json');
      await prefs.flush();
    } catch {
      // An unused legacy database may not exist on a fresh install.
    }
  }

  public static rename(id: string, name: string): void {
    const info = VaultSession.find(id);
    const clean = name.trim();
    if (!clean || clean.length > 40 || VaultSession.list().some((v: VaultInfo) => v.id !== id && v.name === clean)) {
      throw new Error('请输入 1 至 40 个字符且不重复的仓库名');
    }
    if (VaultSession.switching) throw new Error('请等待仓库切换完成');
    const updated: VaultInfo = { id, name: clean, readOnly: info.readOnly, expanded: info.expanded,
      lastNote: info.lastNote, treeOffset: info.treeOffset };
    VaultSession.save({ activeId: VaultSession.current().id,
      vaults: VaultSession.list().map((v: VaultInfo) => v.id === id ? updated : v) });
  }

  public static create(name: string, readOnly: boolean): string {
    if (VaultSession.switching || SyncEngine.getInstance().busy()) {
      throw new Error('请等待同步完成再新建仓库');
    }
    const clean = name.trim();
    if (!clean || VaultSession.list().some((v: VaultInfo) => v.name === clean)) {
      throw new Error('请填写不重复的仓库名称');
    }
    const info: VaultInfo = { id: util.generateRandomUUID(), name: clean, readOnly, expanded: [] };
    fileIo.mkdirSync(`${VaultSession.dir(info.id)}/files`, true);
    VaultSession.save({ activeId: VaultSession.current().id, vaults: VaultSession.list().concat([info]) });
    return info.id;
  }

  public static async open(ctx: common.UIAbilityContext, id: string, welcome: boolean = false): Promise<void> {
    const info = VaultSession.find(id);
    const previous = SyncEngine.getInstance();
    if (VaultSession.switching || previous.busy()) {
      throw new Error('同步或切换正在进行，请稍后重试');
    }
    VaultSession.switching = true;
    previous.suspended = true;
    const vault = new VaultManager();
    const index = new IndexService(vault);
    try {
      const dir = VaultSession.dir(id);
      vault.init(ctx, `${dir}/files`, welcome);
      const sync = new SyncEngine();
      sync.init(dir, id);
      await index.init(ctx, VaultSession.dbName(id));
      VaultSession.save({ activeId: id, vaults: VaultSession.list() });
      AppStorage.setOrCreate<string>(StorageKeys.PENDING_SCROLL_HEADING, '');
      VaultManager.activate(vault);
      IndexService.activate(index);
      SyncEngine.activate(sync);
      const path = info.lastNote ?? '';
      const restore = PathUtils.isSafeRelativePath(path) && PathUtils.isMarkdownFile(path) && vault.exists(path);
      AppStorage.setOrCreate<string>(StorageKeys.ACTIVE_NOTE_PATH, restore ? path : '');
      AppStorage.setOrCreate<boolean>(StorageKeys.READ_ONLY_MODE, info.readOnly);
    } catch (err) {
      previous.suspended = false;
      await index.close();
      throw new Error(err instanceof Error ? err.message : String(err));
    } finally {
      VaultSession.switching = false;
    }
  }

  // View state is local to the vault and must never appear in Git.
  public static rememberView(id: string, note?: string, offset?: number): void {
    const info = VaultSession.current();
    if (id !== info.id) {
      return;
    }
    const lastNote = note ?? info.lastNote;
    const treeOffset = offset === undefined || !Number.isFinite(offset) ? info.treeOffset : Math.max(0, offset);
    if (info.lastNote === lastNote && info.treeOffset === treeOffset) {
      return;
    }
    const next: VaultInfo = { id, name: info.name, readOnly: info.readOnly, expanded: info.expanded,
      lastNote, treeOffset };
    try {
      VaultSession.save({ activeId: id, vaults: VaultSession.list().map((v: VaultInfo) => v.id === id ? next : v) });
    } catch {
      // A failed view-state write must not prevent reading a note.
    }
  }

  public static update(id: string, readOnly: boolean, expanded: string[]): void {
    const info = VaultSession.find(id);
    if (id === VaultSession.current().id && readOnly !== info.readOnly && SyncEngine.getInstance().busy()) {
      throw new Error('请等同步完成后再更改只读设置');
    }
    const next: VaultInfo = { id, name: info.name, readOnly, expanded: expanded.slice(),
      lastNote: info.lastNote, treeOffset: info.treeOffset };
    const list = VaultSession.list().map((v: VaultInfo) => v.id === id ? next : v);
    VaultSession.save({ activeId: VaultSession.current().id, vaults: list });
    if (id === VaultSession.current().id) {
      AppStorage.setOrCreate<boolean>(StorageKeys.READ_ONLY_MODE, readOnly);
    }
  }

  public static async remove(ctx: common.UIAbilityContext, id: string): Promise<void> {
    VaultSession.find(id);
    if (VaultSession.switching || id === VaultSession.current().id) {
      throw new Error('请先切换到其他仓库');
    }
    VaultSession.switching = true;
    try {
      await SecretStore.clearToken(id);
      await relationalStore.deleteRdbStore(ctx, VaultSession.dbName(id));
      const dir = VaultSession.dir(id);
      if (fileIo.accessSync(dir)) {
        fileIo.rmdirSync(dir);
      }
      VaultSession.save({ activeId: VaultSession.current().id,
        vaults: VaultSession.list().filter((v: VaultInfo) => v.id !== id) });
    } finally {
      VaultSession.switching = false;
    }
  }
}
