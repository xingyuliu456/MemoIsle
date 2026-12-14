import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { RemoteTreeEntry, SyncConfig } from '../../models/SyncModels';
import { PathUtils } from '../../common/PathUtils';
import { RepoConnectionInfo, SyncProvider } from './SyncProvider';
import { endpoint } from './RepoAddress';

interface Repository {
  full_name?: string;
  path_with_namespace?: string;
  default_branch?: string;
}
interface Branch {
  name?: string;
  commit?: Commit;
}
interface Commit {
  id?: string;
  sha?: string;
}
export interface TreeItem {
  path: string;
  type: string;
  id?: string;
  sha?: string;
  size?: number;
}
interface Blob {
  content: string;
  encoding?: string;
}
export interface FileInfo {
  sha?: string;
  blob_id?: string;
  last_commit_id?: string;
  content?: string;
}

export abstract class RestSyncProvider implements SyncProvider {
  protected base64: util.Base64Helper = new util.Base64Helper();

  protected async request<T>(cfg: SyncConfig, token: string, path: string,
    method: http.RequestMethod = http.RequestMethod.GET, body?: Object): Promise<T> {
    const owner = encodeURIComponent(cfg.owner);
    const repo = encodeURIComponent(cfg.repo);
    const project = cfg.provider === 'gitlab' ?
      `/projects/${owner}%2F${repo}` : `/repos/${owner}/${repo}`;
    let url = endpoint(cfg) + project + path;
    const header: Record<string, string> = {
      'Content-Type': 'application/json;charset=UTF-8',
      'Accept': 'application/json',
      'User-Agent': 'MemoIsle-Harmony'
    };
    if (cfg.provider === 'gitee') {
      if (!body) {
        url += (url.includes('?') ? '&' : '?') + 'access_token=' + encodeURIComponent(token);
      }
    } else {
      header['Authorization'] = `Bearer ${token}`;
    }
    const client = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method, header, extraData: body ? JSON.stringify(body) : undefined,
        connectTimeout: 20000, readTimeout: 35000, usingCache: false,
        expectDataType: http.HttpDataType.STRING
      };
      const res = await client.request(url, options);
      if (res.responseCode < 200 || res.responseCode >= 300) {
        throw new Error(`HTTP ${res.responseCode}，请检查地址、分支与令牌权限`);
      }
      return JSON.parse(typeof res.result === 'string' && res.result ? res.result : '{}') as T;
    } finally {
      client.destroy();
    }
  }

  protected branch(cfg: SyncConfig, token: string): Promise<Branch> {
    const prefix = cfg.provider === 'gitlab' ? '/repository' : '';
    return this.request<Branch>(cfg, token, `${prefix}/branches/${encodeURIComponent(cfg.branch)}`);
  }

  public async testConnection(cfg: SyncConfig, token: string): Promise<RepoConnectionInfo> {
    const repo = await this.request<Repository>(cfg, token, '');
    const fullName = repo.path_with_namespace || repo.full_name;
    if (!fullName) {
      throw new Error('未取得仓库信息');
    }
    const defaultBranch = repo.default_branch || 'main';
    const requestedBranch = cfg.branch;
    let branchExists = false;
    try {
      branchExists = (await this.branch(cfg, token)).name === requestedBranch;
    } catch (err) {
      if (!(err instanceof Error && err.message.startsWith('HTTP 404'))) {
        throw new Error(err instanceof Error ? err.message : String(err));
      }
    }
    const summary = branchExists ? `${fullName} · ${requestedBranch}` :
      `未找到 ${requestedBranch}，默认分支为 ${defaultBranch}`;
    return { fullName, defaultBranch, requestedBranch, branchExists, summary };
  }

  protected appendPage(out: RemoteTreeEntry[], items: TreeItem[], seen: Set<string>): void {
    if (!Array.isArray(items)) {
      throw new Error('未获得完整目录，已停止同步');
    }
    for (const item of items) {
      const sha = item.sha || item.id;
      if (!sha || !PathUtils.isSafeRelativePath(item.path) || PathUtils.normalize(item.path) !== item.path ||
        seen.has(item.path)) {
        throw new Error('远端目录路径无效或分页重复，已停止同步');
      }
      seen.add(item.path);
      if (item.type === 'blob' || item.type === 'tree') {
        out.push({ path: item.path, sha, type: item.type, size: item.size ?? 0 });
      } else if (item.type !== 'commit') {
        throw new Error('未知的文件类型，已停止同步');
      }
    }
  }

  public abstract fetchRemoteTree(cfg: SyncConfig, token: string): Promise<RemoteTreeEntry[]>;

  public async downloadBlob(cfg: SyncConfig, token: string, sha: string): Promise<ArrayBuffer> {
    const prefix = cfg.provider === 'gitlab' ? '/repository' : '/git';
    for (let attempt = 1; ; attempt++) {
      try {
        const blob = await this.request<Blob>(cfg, token, `${prefix}/blobs/${encodeURIComponent(sha)}`);
        if (typeof blob.content !== 'string' || (blob.encoding && blob.encoding !== 'base64')) {
          throw new Error('无法解析远端文件内容');
        }
        const clean = blob.content.replace(/\s/g, '');
        if (!clean) {
          return new ArrayBuffer(0);
        }
        const bytes = this.base64.decodeSync(clean);
        return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      } catch (err) {
        if (attempt >= 3) {
          throw new Error(err instanceof Error ? err.message : String(err));
        }
      }
    }
  }

  protected abstract mutate(cfg: SyncConfig, token: string, path: string, message: string,
    sha: string, content?: string): Promise<string>;

  public createFile(cfg: SyncConfig, token: string, path: string, data: ArrayBuffer, message: string): Promise<string> {
    return this.mutate(cfg, token, path, message, '', this.encode(data));
  }

  public updateFile(cfg: SyncConfig, token: string, path: string, data: ArrayBuffer,
    sha: string, message: string): Promise<string> {
    return this.mutate(cfg, token, path, message, sha, this.encode(data));
  }

  public async deleteFile(cfg: SyncConfig, token: string, path: string, sha: string, message: string): Promise<void> {
    await this.mutate(cfg, token, path, message, sha);
  }

  private encode(data: ArrayBuffer): string {
    return data.byteLength ? this.base64.encodeToStringSync(new Uint8Array(data)) : '';
  }

  protected async verifyWrite(cfg: SyncConfig, token: string, path: string, content: string): Promise<string> {
    const info = await this.request<FileInfo>(cfg, token, `${path}?ref=${encodeURIComponent(cfg.branch)}`);
    const sha = info.blob_id || info.sha;
    if (!sha || info.content?.replace(/\s/g, '') !== content) {
      throw new Error('远端写入后内容不一致，请重新同步');
    }
    return sha;
  }
}
