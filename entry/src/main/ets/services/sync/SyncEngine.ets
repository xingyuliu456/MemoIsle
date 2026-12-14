import { fileIo } from '@kit.CoreFileKit';
import { writeJson } from '../SandboxJson';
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
import { GitLabSyncProvider } from './GitLabSyncProvider';
import { endpoint, sameRepo } from './RepoAddress';
import { GiteeSyncProvider, GitHubSyncProvider, GitCodeSyncProvider } from './GiteeSyncProvider';
import { SyncDiffEngine } from './SyncDiffEngine';

export type ProgressListener = (progress: SyncProgress) => void;

export class SyncEngine {
  private static instance: SyncEngine | null = null;
  public suspended: boolean = false;
  private id: string = '';
  private configPath: string = '';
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

  public static getInstance(): SyncEngine {
    if (!SyncEngine.instance) {
      SyncEngine.instance = new SyncEngine();
    }
    return SyncEngine.instance;
  }

  public static activate(engine: SyncEngine): void {
    SyncEngine.instance = engine;
    engine.notifyReader();
    engine.refreshDirtyCount();
    AppStorage.setOrCreate<number>(StorageKeys.LAST_SYNC_TIME, engine.lastSyncTime);
  }

  private notifyReader(): void {
    const old = AppStorage.get<number>(StorageKeys.READER_VERSION) ?? 0;
    AppStorage.setOrCreate<number>(StorageKeys.READER_VERSION, old + 1);
  }

  public busy(): boolean {
    return this.suspended || this.isSyncing;
  }

  private providerFor(cfg: SyncConfig): SyncProvider {
    switch (cfg.provider) {
      case 'github': return new GitHubSyncProvider();
      case 'gitlab': return new GitLabSyncProvider();
      case 'gitcode': return new GitCodeSyncProvider();
      case 'gitee': return new GiteeSyncProvider();
      default: throw new Error('不支持该同步平台');
    }
  }

  public init(dir: string, id: string): void {
    this.id = id;
    this.manifestPath = `${dir}/${AppConstants.MANIFEST_FILE_NAME}`;
    this.configPath = `${dir}/sync_config.json`;
    if (fileIo.accessSync(this.configPath)) {
      this.config = JSON.parse(fileIo.readTextSync(this.configPath)) as SyncConfig;
      this.provider = this.providerFor(this.config);
    }
    if (fileIo.accessSync(this.manifestPath)) {
      const saved = JSON.parse(fileIo.readTextSync(this.manifestPath)) as SyncManifest;
      if (!Array.isArray(saved.entries)) {
        throw new Error('同步记录异常，已停止读取');
      }
      for (const entry of saved.entries) {
        this.entryMap.set(entry.path, entry);
      }
      this.manifestBranch = saved.branch;
      this.lastSyncTime = saved.lastSyncTime || 0;
    }
  }

  public savedToken(cfg: SyncConfig): Promise<string> {
    if (!this.isConfigured() || endpoint(this.config) !== endpoint(cfg)) {
      return Promise.resolve('');
    }
    return SecretStore.getToken(this.id);
  }

  public getConfig(): SyncConfig {
    return {
      provider: this.config.provider,
      repoUrl: this.config.repoUrl,
      apiBase: this.config.apiBase,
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
    if (this.busy()) {
      throw new Error('请等待当前同步或切换完成');
    }
    if (this.isConfigured() && !sameRepo(this.config, newConfig) &&
      (this.lastSyncTime > 0 || this.entryMap.size > 0)) {
      throw new Error('此仓库已有同步记录，请从文件树下方新建仓库来连接其他远端或分支');
    }
    this.isSyncing = true;
    try {
      const changed = !this.isConfigured() || endpoint(this.config) !== endpoint(newConfig);
      if (changed) {
        if (!token?.trim()) {
          throw new Error('更换 API 地址后，请重新填写令牌');
        }
        await SecretStore.clearToken(this.id);
        if (await SecretStore.getToken(this.id)) {
          throw new Error('无法移除旧令牌，请重试');
        }
      }
      writeJson(this.configPath, newConfig);
      this.config = newConfig;
      this.provider = this.providerFor(newConfig);
      if (token?.trim()) {
        await SecretStore.saveToken(token.trim(), this.id);
      }
    } finally {
      this.isSyncing = false;
    }
  }

  public async testConnection(cfg: SyncConfig, token: string): Promise<RepoConnectionInfo> {
    return this.providerFor(cfg).testConnection(cfg, token);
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
    if (!this.config.autoPullOnForeground || !this.isConfigured() || this.busy()) {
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

    if (this.busy()) {
      result.errorMessage = '同步正在进行中，请稍候';
      return result;
    }
    if (!this.isConfigured()) {
      result.errorMessage = '尚未配置 Git 仓库';
      return result;
    }

    this.isSyncing = true;
    const vault = VaultManager.getInstance();
    try {
      const token = await SecretStore.getToken(this.id);
      if (!token) {
        throw new Error('请前往同步配置页填写私人令牌');
      }
      this.emitProgress(onProgress, 'fetching_tree', 0, 1, '正在获取远端目录树...');
      const remoteTree = await this.provider.fetchRemoteTree(this.config, token);
      if (vault.isUnmodifiedWelcomeNote() && !this.entryMap.get(AppConstants.WELCOME_NOTE_PATH)?.remoteSha) {
        vault.deletePath(AppConstants.WELCOME_NOTE_PATH);
        this.entryMap.delete(AppConstants.WELCOME_NOTE_PATH);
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

      if (result.pulledCount || result.deletedLocalCount) {
        this.notifyReader();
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
    if (this.busy() || AppStorage.get<boolean>(StorageKeys.READ_ONLY_MODE)) {
      throw new Error('当前状态下无法处理冲突');
    }
    this.isSyncing = true;
    try {
      await this.applyResolution(item, choice);
    } finally {
      this.isSyncing = false;
    }
  }

  private async applyResolution(item: ConflictItem, choice: ConflictResolution): Promise<void> {
    const token = await SecretStore.getToken(this.id);
    if (!token) {
      throw new Error('请先填写仓库令牌');
    }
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
    this.notifyReader();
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
    // Drain every worker before unlocking the vault, including after a failed download.
    const settled = await Promise.allSettled(workers);
    for (const outcome of settled) {
      if (outcome.status === 'rejected') {
        this.saveManifest();
        throw new Error(String(outcome.reason));
      }
    }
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

  private saveManifest(): void {
    writeJson(this.manifestPath, this.buildManifestSnapshot());
  }
}
