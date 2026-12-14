import { RemoteTreeEntry, SyncConfig } from '../../models/SyncModels';

export interface RepoConnectionInfo {
  fullName: string;
  defaultBranch: string;
  requestedBranch: string;
  branchExists: boolean;
  summary: string;
}

export interface SyncProvider {
  testConnection(config: SyncConfig, token: string): Promise<RepoConnectionInfo>;
  fetchRemoteTree(config: SyncConfig, token: string): Promise<RemoteTreeEntry[]>;
  downloadBlob(config: SyncConfig, token: string, sha: string): Promise<ArrayBuffer>;
  createFile(
    config: SyncConfig,
    token: string,
    path: string,
    data: ArrayBuffer,
    commitMessage: string
  ): Promise<string>;
  updateFile(
    config: SyncConfig,
    token: string,
    path: string,
    data: ArrayBuffer,
    baseSha: string,
    commitMessage: string
  ): Promise<string>;
  deleteFile(
    config: SyncConfig,
    token: string,
    path: string,
    baseSha: string,
    commitMessage: string
  ): Promise<void>;
}
