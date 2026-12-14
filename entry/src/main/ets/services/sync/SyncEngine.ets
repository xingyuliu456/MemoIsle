import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppConstants, StorageKeys } from '../../common/Constants';
import { PathUtils } from '../../common/PathUtils';
import {
  ConflictItem,
  ConflictResolution,
  ManifestEntry,
  RemoteTreeEntry,
  SyncConfig,
  SyncManifest,
  SyncPhase,
  SyncProgress,
  SyncRunResult
} from '../../models/SyncModels';
import { VaultManager } from '../VaultManager';
import { IndexService } from '../IndexService';
import { SecretStore } from '../SecretStore';
import { RepoConnectionInfo, SyncProvider } from './SyncProvider';
import { GiteeSyncProvider } from './GiteeSyncProvider';
import { SyncDiffEngine } from './SyncDiffEngine';

export type ProgressListener = (progress: SyncProgress) => void;

export class SyncEngine {
  private static instance: SyncEngine | null = null;
  private prefs: preferences.Preferences | null = null;
  private manifestPath: string = '';
  private entryMap: Map<string, ManifestEntry> = new Map<string, ManifestEntry>();
  private manifestBranch: string = AppConstants.DEFAULT_BRANCH;
  private lastSyncTime: number = 0;
  private config: SyncConfig = {
    provider: 'gitee',
    repoUrl: '',
    owner: '',
    repo: '',
    branch: AppConstants.DEFAULT_BRANCH,
    autoPullOnForeground: true
  };
  private provider: SyncProvider = new GiteeSyncProvider();
  private isSyncing: boolean = false;
  private encoder: util.TextEncoder = new util.TextEncoder();
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  public static getInstance(): SyncEngine {
    if (!SyncEngine.instance) {
      SyncEngine.instance = new SyncEngine();
    }
    return SyncEngine.instance;
  }

  public async init(context: common.UIAbilityContext): Promise<void> {
    await SecretStore.init(context);
    this.prefs = await preferences.getPreferences(context, AppConstants.PREFS_NAME);
    this.manifestPath = `${context.filesDir}/${AppConstants.MANIFEST_FILE_NAME}`;
    await this.loadConfig();
    this.loadManifest();
    this.refreshDirtyCount();
  }

  public getConfig(): SyncConfig {
    return {
      provider: this.config.provider,
      repoUrl: this.config.repoUrl,
      owner: this.config.owner,
      repo: this.config.repo,
      branch: this.config.branch,
      autoPullOnForeground: this.config.autoPullOnForeground
    };
  }

  public isConfigured(): boolean {
    return this.config.owner.length > 0 && this.config.repo.length > 0;
  }

  public async saveConfig(newConfig: SyncConfig, token?: string): Promise<void> {
    this.config = newConfig;
    if (this.prefs) {
      await this.prefs.put('sync_config_json', JSON.stringify(newConfig));
      await this.prefs.flush();
    }
    if (token !== undefined && token.trim().length > 0) {
      await SecretStore.saveToken(token.trim());
    }
  }

  public async testConnection(cfg: SyncConfig, token: string): Promise<RepoConnectionInfo> {
    return this.provider.testConnection(cfg, token);
  }

  public getDirtyPaths(): Set<string> {
    const out = new Set<string>();
    this.entryMap.forEach((e: ManifestEntry) => {
      if (e.dirty || e.deletedLocally) {
        out.add(e.path);
      }
    });
    return out;
  }

  public markLocalModified(relPath: string): void {
    const norm = PathUtils.normalize(relPath);
    const vault = VaultManager.getInstance();
    const localHash = vault.exists(norm) ? vault.computeContentHash(vault.readBinary(norm)) : '';
    const existing = this.entryMap.get(norm);
    if (existing) {
      existing.localHash = localHash;
      existing.dirty = true;
      existing.deletedLocally = false;
      existing.updatedAt = Date.now();
    } else {
      const next: ManifestEntry = {
        path: norm,
        remoteSha: '',
        localHash,
        dirty: true,
        deletedLocally: false,
        updatedAt: Date.now()
      };
      this.entryMap.set(norm, next);
    }
    this.saveManifest();
    this.refreshDirtyCount();
  }

  public markLocalDeleted(relPath: string): void {
    const norm = PathUtils.normalize(relPath);
    const existing = this.entryMap.get(norm);
    if (existing && existing.remoteSha) {
      existing.deletedLocally = true;
      existing.dirty = true;
      existing.updatedAt = Date.now();
    } else {
      this.entryMap.delete(norm);
    }
    this.saveManifest();
    this.refreshDirtyCount();
  }

  public async autoPullIfEnabled(): Promise<void> {
    if (!this.config.autoPullOnForeground || !this.isConfigured() || this.isSyncing) {
      return;
    }
    const token = await SecretStore.getToken();
    if (!token) {
      return;
    }
    await this.sync(true);
  }

  public async sync(pullOnly: boolean = false, onProgress?: ProgressListener): Promise<SyncRunResult> {
    const result: SyncRunResult = {
      pulledCount: 0,
      pushedCount: 0,
      deletedLocalCount: 0,
      conflicts: [],
      errorMessage: ''
    };

    if (this.isSyncing) {
      result.errorMessage = '同步正在进行中，请稍候';
      return result;
    }
    if (!this.isConfigured()) {
      result.errorMessage = '尚未配置 Gitee 仓库';
      return result;
    }

    const token = await SecretStore.getToken();
    if (!token) {
      result.errorMessage = '未找到 Gitee 私人令牌，请前往同步配置页填写';
      return result;
    }

    this.isSyncing = true;
    const vault = VaultManager.getInstance();

    try {
      this.emitProgress(onProgress, 'fetching_tree', 0, 1, '正在获取远端目录树...');
      const remoteTree = await this.provider.fetchRemoteTree(this.config, token);
      const isInitialClone = this.entryMap.size === 0;
      const remoteHasWelcome = remoteTree.some(
        (item: RemoteTreeEntry) => item.type === 'blob' && item.path === AppConstants.WELCOME_NOTE_PATH
      );

      // Remove bundled welcome note before first clone (or if unmodified & absent from remote)
      // so it is cleanly replaced by the user's real vault and never accidentally pushed to Gitee.
      if (vault.exists(AppConstants.WELCOME_NOTE_PATH)) {
        if ((isInitialClone && remoteTree.length > 0) || (!remoteHasWelcome && vault.isUnmodifiedWelcomeNote())) {
          vault.deletePath(AppConstants.WELCOME_NOTE_PATH);
          this.entryMap.delete(AppConstants.WELCOME_NOTE_PATH);
        }
      }

      const localFiles = vault.listAllFiles(true);
      const plan = SyncDiffEngine.computePlan(remoteTree, this.buildManifestSnapshot(), localFiles);

      result.conflicts = plan.conflicts;

      if (plan.toPull.length > 0) {
        await this.pullEntriesConcurrent(plan.toPull, token, onProgress);
        result.pulledCount = plan.toPull.length;
      }

      for (let i = 0; i < plan.toDeleteLocally.length; i++) {
        const p = plan.toDeleteLocally[i];
        if (vault.exists(p)) {
          vault.deletePath(p);
        }
        this.entryMap.delete(p);
        result.deletedLocalCount++;
      }

      const isReadOnly = AppStorage.get<boolean>(StorageKeys.READ_ONLY_MODE) ?? false;
      const effectivePullOnly = pullOnly || isReadOnly;

      if (!effectivePullOnly) {
        const totalPush = plan.toPushCreate.length + plan.toPushUpdate.length + plan.toPushDelete.length;
        let donePush = 0;

        for (let i = 0; i < plan.toPushCreate.length; i++) {
          const p = plan.toPushCreate[i];
          this.emitProgress(onProgress, 'pushing', donePush, totalPush, `正在上传新文件: ${PathUtils.basename(p)}`);
          const data = vault.readBinary(p);
          const newSha = await this.provider.createFile(
            this.config,
            token,
            p,
            data,
            `memoisle(harmony): add ${p}`
          );
          const createdEntry: ManifestEntry = {
            path: p,
            remoteSha: newSha,
            localHash: vault.computeContentHash(data),
            dirty: false,
            deletedLocally: false,
            updatedAt: Date.now()
          };
          this.entryMap.set(p, createdEntry);
          donePush++;
          result.pushedCount++;
        }

        for (let i = 0; i < plan.toPushUpdate.length; i++) {
          const entry = plan.toPushUpdate[i];
          this.emitProgress(onProgress, 'pushing', donePush, totalPush, `正在提交修改: ${PathUtils.basename(entry.path)}`);
          const data = vault.readBinary(entry.path);
          const newSha = await this.provider.updateFile(
            this.config,
            token,
            entry.path,
            data,
            entry.remoteSha,
            `memoisle(harmony): update ${entry.path}`
          );
          entry.remoteSha = newSha;
          entry.localHash = vault.computeContentHash(data);
          entry.dirty = false;
          entry.updatedAt = Date.now();
          this.entryMap.set(entry.path, entry);
          donePush++;
          result.pushedCount++;
        }

        for (let i = 0; i < plan.toPushDelete.length; i++) {
          const entry = plan.toPushDelete[i];
          this.emitProgress(onProgress, 'pushing', donePush, totalPush, `正在同步删除: ${PathUtils.basename(entry.path)}`);
          await this.provider.deleteFile(
            this.config,
            token,
            entry.path,
            entry.remoteSha,
            `memoisle(harmony): delete ${entry.path}`
          );
          this.entryMap.delete(entry.path);
          donePush++;
          result.pushedCount++;
        }
      }

      if (result.deletedLocalCount > 0 || result.pushedCount > 0 || !effectivePullOnly) {
        vault.pruneEmptyDirs();
      }

      this.lastSyncTime = Date.now();
      this.manifestBranch = this.config.branch;
      this.saveManifest();
      this.refreshDirtyCount();
      AppStorage.setOrCreate<number>(StorageKeys.LAST_SYNC_TIME, this.lastSyncTime);

      if (result.pulledCount > 0 || result.deletedLocalCount > 0) {
        this.emitProgress(onProgress, 'indexing', 0, 1, '正在更新全文与双链索引...');
        await IndexService.getInstance().rebuildAll();
      }

      // If current active note was the removed welcome note or no longer exists, switch to first real note
      const currentActive = AppStorage.get<string>(StorageKeys.ACTIVE_NOTE_PATH) ?? '';
      if (!currentActive || !vault.exists(currentActive)) {
        const mdNotes = vault.listMarkdownFiles();
        AppStorage.setOrCreate<string>(StorageKeys.ACTIVE_NOTE_PATH, mdNotes.length > 0 ? mdNotes[0] : '');
      }

      this.emitProgress(onProgress, 'done', 1, 1, '同步完成');
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      result.errorMessage = msg;
      this.emitProgress(onProgress, 'error', 0, 1, `同步失败: ${msg}`);
    } finally {
      this.isSyncing = false;
    }

    return result;
  }

  public async resolveConflict(item: ConflictItem, choice: ConflictResolution): Promise<void> {
    const token = await SecretStore.getToken();
    const vault = VaultManager.getInstance();

    if (choice === 'keep_remote_save_copy') {
      if (vault.exists(item.path)) {
        const localData = vault.readBinary(item.path);
        const copyPath = PathUtils.buildConflictCopyPath(item.path, new Date());
        vault.writeBinary(copyPath, localData);
        this.markLocalModified(copyPath);
      }
      if (item.deletedRemotely) {
        if (vault.exists(item.path)) {
          vault.deletePath(item.path);
        }
        this.entryMap.delete(item.path);
      } else if (item.remoteSha && token) {
        const remoteBuf = await this.provider.downloadBlob(this.config, token, item.remoteSha);
        vault.writeBinary(item.path, remoteBuf);
        this.entryMap.set(item.path, {
          path: item.path,
          remoteSha: item.remoteSha,
          localHash: vault.computeContentHash(remoteBuf),
          dirty: false,
          deletedLocally: false,
          updatedAt: Date.now()
        });
      }
    } else if (choice === 'discard_local') {
      if (item.deletedRemotely) {
        if (vault.exists(item.path)) {
          vault.deletePath(item.path);
        }
        this.entryMap.delete(item.path);
      } else if (item.remoteSha && token) {
        const remoteBuf = await this.provider.downloadBlob(this.config, token, item.remoteSha);
        vault.writeBinary(item.path, remoteBuf);
        this.entryMap.set(item.path, {
          path: item.path,
          remoteSha: item.remoteSha,
          localHash: vault.computeContentHash(remoteBuf),
          dirty: false,
          deletedLocally: false,
          updatedAt: Date.now()
        });
      }
    } else if (choice === 'overwrite_remote' && token) {
      if (item.deletedLocally) {
        if (item.remoteSha) {
          await this.provider.deleteFile(
            this.config,
            token,
            item.path,
            item.remoteSha,
            `memoisle(harmony): resolve conflict delete ${item.path}`
          );
        }
        this.entryMap.delete(item.path);
      } else if (vault.exists(item.path)) {
        const localData = vault.readBinary(item.path);
        const newSha = item.remoteSha
          ? await this.provider.updateFile(
              this.config,
              token,
              item.path,
              localData,
              item.remoteSha,
              `memoisle(harmony): resolve conflict overwrite ${item.path}`
            )
          : await this.provider.createFile(
              this.config,
              token,
              item.path,
              localData,
              `memoisle(harmony): resolve conflict recreate ${item.path}`
            );
        this.entryMap.set(item.path, {
          path: item.path,
          remoteSha: newSha,
          localHash: vault.computeContentHash(localData),
          dirty: false,
          deletedLocally: false,
          updatedAt: Date.now()
        });
      }
    }

    this.saveManifest();
    this.refreshDirtyCount();
    await IndexService.getInstance().rebuildAll();
  }

  private async pullEntriesConcurrent(
    entries: RemoteTreeEntry[],
    token: string,
    onProgress?: ProgressListener
  ): Promise<void> {
    const vault = VaultManager.getInstance();
    let cursor = 0;
    let completed = 0;
    const total = entries.length;
    const workerCount = Math.min(AppConstants.SYNC_CONCURRENCY, total);

    const worker = async (): Promise<void> => {
      while (cursor < total) {
        const idx = cursor++;
        const item = entries[idx];
        const data = await this.provider.downloadBlob(this.config, token, item.sha);
        vault.writeBinary(item.path, data);
        this.entryMap.set(item.path, {
          path: item.path,
          remoteSha: item.sha,
          localHash: vault.computeContentHash(data),
          dirty: false,
          deletedLocally: false,
          updatedAt: Date.now()
        });
        completed++;
        if (completed % 10 === 0) {
          this.saveManifest();
        }
        this.emitProgress(
          onProgress,
          'pulling',
          completed,
          total,
          `正在拉取 (${completed}/${total}): ${PathUtils.basename(item.path)}`
        );
      }
    };

    const workers: Promise<void>[] = [];
    for (let i = 0; i < workerCount; i++) {
      workers.push(worker());
    }
    await Promise.all(workers);
  }

  private emitProgress(
    listener: ProgressListener | undefined,
    phase: SyncPhase,
    completed: number,
    total: number,
    message: string
  ): void {
    if (listener) {
      listener({ phase, completed, total, message });
    }
  }

  private refreshDirtyCount(): void {
    const dirty = this.getDirtyPaths();
    AppStorage.setOrCreate<number>(StorageKeys.DIRTY_COUNT, dirty.size);
  }

  private buildManifestSnapshot(): SyncManifest {
    const list: ManifestEntry[] = [];
    this.entryMap.forEach((v: ManifestEntry) => {
      list.push(v);
    });
    return {
      version: 1,
      branch: this.manifestBranch,
      lastSyncTime: this.lastSyncTime,
      entries: list
    };
  }

  private async loadConfig(): Promise<void> {
    if (!this.prefs) {
      return;
    }
    const raw = (await this.prefs.get('sync_config_json', '')) as string;
    if (raw) {
      try {
        const parsed = JSON.parse(raw) as SyncConfig;
        this.config = parsed;
      } catch {
        // Keep defaults
      }
    }
  }

  private loadManifest(): void {
    try {
      if (!fileIo.accessSync(this.manifestPath)) {
        return;
      }
      const stat = fileIo.statSync(this.manifestPath);
      const buf = new ArrayBuffer(stat.size);
      const file = fileIo.openSync(this.manifestPath, fileIo.OpenMode.READ_ONLY);
      try {
        fileIo.readSync(file.fd, buf);
      } finally {
        fileIo.closeSync(file);
      }
      const text = this.decoder.decodeToString(new Uint8Array(buf));
      const parsed = JSON.parse(text) as SyncManifest;
      if (parsed && Array.isArray(parsed.entries)) {
        this.entryMap.clear();
        for (let i = 0; i < parsed.entries.length; i++) {
          const item = parsed.entries[i];
          this.entryMap.set(item.path, item);
        }
        this.manifestBranch = parsed.branch || AppConstants.DEFAULT_BRANCH;
        this.lastSyncTime = parsed.lastSyncTime ?? 0;
        AppStorage.setOrCreate<number>(StorageKeys.LAST_SYNC_TIME, this.lastSyncTime);
      }
    } catch {
      // Fresh manifest
    }
  }

  private saveManifest(): void {
    if (!this.manifestPath) {
      return;
    }
    const json = JSON.stringify(this.buildManifestSnapshot());
    const bytes = this.encoder.encodeInto(json);
    const buf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    const file = fileIo.openSync(
      this.manifestPath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    try {
      fileIo.writeSync(file.fd, buf);
    } finally {
      fileIo.closeSync(file);
    }
  }
}
