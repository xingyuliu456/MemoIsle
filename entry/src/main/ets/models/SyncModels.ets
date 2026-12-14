export type SyncProviderType = 'gitee' | 'github' | 'gitlab' | 'gitcode';

export interface SyncConfig {
  provider: SyncProviderType;
  repoUrl: string;
  apiBase?: string;
  owner: string;
  repo: string;
  branch: string;
  autoPullOnForeground: boolean;
}

export interface RemoteTreeEntry {
  path: string;
  sha: string;
  type: 'blob' | 'tree';
  size: number;
}

export interface ManifestEntry {
  path: string;
  remoteSha: string;
  localHash: string;
  dirty: boolean;
  deletedLocally: boolean;
  updatedAt: number;
}

export interface SyncManifest {
  version: number;
  branch: string;
  lastSyncTime: number;
  entries: ManifestEntry[];
}

export type ConflictResolution = 'keep_remote_save_copy' | 'overwrite_remote' | 'discard_local';

export interface ConflictItem {
  path: string;
  baseSha: string;
  remoteSha: string;
  localDirty: boolean;
  deletedLocally: boolean;
  deletedRemotely: boolean;
}

export interface SyncDiffPlan {
  toPull: RemoteTreeEntry[];
  toDeleteLocally: string[];
  toPushCreate: string[];
  toPushUpdate: ManifestEntry[];
  toPushDelete: ManifestEntry[];
  conflicts: ConflictItem[];
}

export type SyncPhase = 'idle' | 'fetching_tree' | 'pulling' | 'pushing' | 'indexing' | 'done' | 'error';

export interface SyncProgress {
  phase: SyncPhase;
  completed: number;
  total: number;
  message: string;
}

export interface SyncRunResult {
  pulledCount: number;
  pushedCount: number;
  deletedLocalCount: number;
  conflicts: ConflictItem[];
  errorMessage: string;
}
