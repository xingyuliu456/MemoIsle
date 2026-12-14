import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { RemoteTreeEntry, SyncConfig } from '../../models/SyncModels';
import { RepoConnectionInfo, SyncProvider } from './SyncProvider';

interface GiteeRepoInfo {
  full_name?: string;
  default_branch?: string;
  message?: string;
}

interface GiteeBranchInfo {
  name?: string;
  message?: string;
}

interface GiteeTreeItem {
  path?: string;
  sha?: string;
  type?: string;
  size?: number;
}

interface GiteeTreeResponse {
  tree?: GiteeTreeItem[];
  truncated?: boolean;
  message?: string;
}

interface GiteeBlobResponse {
  content?: string;
  encoding?: string;
  sha?: string;
  message?: string;
}

interface GiteeContentInner {
  sha?: string;
}

interface GiteeContentMutationResponse {
  content?: GiteeContentInner;
  message?: string;
}

interface GiteeMutationBody {
  access_token: string;
  content?: string;
  message: string;
  branch: string;
  sha?: string;
}

export interface ParsedGiteeRepo {
  owner: string;
  repo: string;
}

export class GiteeSyncProvider implements SyncProvider {
  private static readonly BASE_URL: string = 'https://gitee.com/api/v5';
  private base64: util.Base64Helper = new util.Base64Helper();

  public static parseRepoUrl(url: string): ParsedGiteeRepo | null {
    const cleaned = url.trim().replace(/\.git$/i, '').replace(/\/+$/, '');
    const m = /^https?:\/\/gitee\.com\/([^\/]+)\/([^\/]+)$/i.exec(cleaned);
    if (!m) {
      return null;
    }
    return { owner: m[1], repo: m[2] };
  }

  public async testConnection(config: SyncConfig, token: string): Promise<RepoConnectionInfo> {
    const repoUrl = `${GiteeSyncProvider.BASE_URL}/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(
      config.repo
    )}?access_token=${encodeURIComponent(token)}`;
    const body = await this.requestJson<GiteeRepoInfo>(repoUrl, http.RequestMethod.GET);
    if (!body.full_name) {
      throw new Error(body.message || '无法读取 Gitee 仓库信息，请检查地址与私人令牌');
    }

    const defaultBranch = body.default_branch || 'master';
    const requestedBranch = config.branch.trim() || defaultBranch;

    // Verify whether the user-entered branch actually exists on Gitee
    let branchExists = false;
    try {
      const branchUrl = `${GiteeSyncProvider.BASE_URL}/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(
        config.repo
      )}/branches/${encodeURIComponent(requestedBranch)}?access_token=${encodeURIComponent(token)}`;
      const branchInfo = await this.requestJson<GiteeBranchInfo>(branchUrl, http.RequestMethod.GET);
      branchExists = Boolean(branchInfo.name);
    } catch {
      branchExists = false;
    }

    const summary = branchExists
      ? `${body.full_name}（已验证分支: ${requestedBranch}）`
      : `${body.full_name}（注意：未找到分支 "${requestedBranch}"，远端默认分支为 "${defaultBranch}"）`;

    return {
      fullName: body.full_name,
      defaultBranch,
      requestedBranch,
      branchExists,
      summary
    };
  }

  public async fetchRemoteTree(config: SyncConfig, token: string): Promise<RemoteTreeEntry[]> {
    const url =
      `${GiteeSyncProvider.BASE_URL}/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(
        config.repo
      )}/git/trees/${encodeURIComponent(config.branch)}?recursive=1&access_token=${encodeURIComponent(token)}`;
    const res = await this.requestJson<GiteeTreeResponse>(url, http.RequestMethod.GET);
    if (!res.tree) {
      throw new Error(res.message || `获取分支 "${config.branch}" 文件树失败`);
    }
    const entries: RemoteTreeEntry[] = [];
    for (let i = 0; i < res.tree.length; i++) {
      const item = res.tree[i];
      if (item.path && item.sha && (item.type === 'blob' || item.type === 'tree')) {
        entries.push({
          path: item.path,
          sha: item.sha,
          type: item.type,
          size: item.size ?? 0
        });
      }
    }
    return entries;
  }

  public async downloadBlob(config: SyncConfig, token: string, sha: string): Promise<ArrayBuffer> {
    const url =
      `${GiteeSyncProvider.BASE_URL}/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(
        config.repo
      )}/git/blobs/${encodeURIComponent(sha)}?access_token=${encodeURIComponent(token)}`;

    let lastErr: Error | null = null;
    for (let attempt = 0; attempt < 3; attempt++) {
      try {
        const res = await this.requestJson<GiteeBlobResponse>(url, http.RequestMethod.GET);
        if (res.content === undefined) {
          throw new Error(res.message || `下载文件 Blob 失败: ${sha}`);
        }
        const cleanB64 = res.content.replace(/\s+/g, '');
        if (!cleanB64) {
          return new ArrayBuffer(0);
        }
        const bytes = this.base64.decodeSync(cleanB64);
        return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      } catch (err) {
        lastErr = err instanceof Error ? err : new Error(String(err));
      }
    }
    throw lastErr ?? new Error(`下载文件失败: ${sha}`);
  }

  public async createFile(
    config: SyncConfig,
    token: string,
    path: string,
    data: ArrayBuffer,
    commitMessage: string
  ): Promise<string> {
    const encodedPath = this.encodePathSegments(path);
    const url = `${GiteeSyncProvider.BASE_URL}/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(
      config.repo
    )}/contents/${encodedPath}`;
    const payload: GiteeMutationBody = {
      access_token: token,
      content: this.base64.encodeToStringSync(new Uint8Array(data)),
      message: commitMessage,
      branch: config.branch
    };
    const res = await this.requestJson<GiteeContentMutationResponse>(
      url,
      http.RequestMethod.POST,
      JSON.stringify(payload)
    );
    return res.content?.sha ?? '';
  }

  public async updateFile(
    config: SyncConfig,
    token: string,
    path: string,
    data: ArrayBuffer,
    baseSha: string,
    commitMessage: string
  ): Promise<string> {
    const encodedPath = this.encodePathSegments(path);
    const url = `${GiteeSyncProvider.BASE_URL}/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(
      config.repo
    )}/contents/${encodedPath}`;
    const payload: GiteeMutationBody = {
      access_token: token,
      content: this.base64.encodeToStringSync(new Uint8Array(data)),
      message: commitMessage,
      branch: config.branch,
      sha: baseSha
    };
    const res = await this.requestJson<GiteeContentMutationResponse>(
      url,
      http.RequestMethod.PUT,
      JSON.stringify(payload)
    );
    return res.content?.sha ?? '';
  }

  public async deleteFile(
    config: SyncConfig,
    token: string,
    path: string,
    baseSha: string,
    commitMessage: string
  ): Promise<void> {
    const encodedPath = this.encodePathSegments(path);
    const url =
      `${GiteeSyncProvider.BASE_URL}/repos/${encodeURIComponent(config.owner)}/${encodeURIComponent(
        config.repo
      )}/contents/${encodedPath}?access_token=${encodeURIComponent(token)}&sha=${encodeURIComponent(
        baseSha
      )}&branch=${encodeURIComponent(config.branch)}&message=${encodeURIComponent(commitMessage)}`;
    await this.requestJson<GiteeContentMutationResponse>(url, http.RequestMethod.DELETE);
  }

  private encodePathSegments(relPath: string): string {
    return relPath
      .replace(/\\/g, '/')
      .split('/')
      .filter((s: string) => s.length > 0)
      .map((s: string) => encodeURIComponent(s))
      .join('/');
  }

  private async requestJson<T>(
    url: string,
    method: http.RequestMethod,
    body?: string
  ): Promise<T> {
    const client = http.createHttp();
    try {
      const headers: Record<string, string> = {
        'Content-Type': 'application/json;charset=UTF-8',
        'Accept': 'application/json'
      };
      const opts: http.HttpRequestOptions = {
        method,
        header: headers,
        extraData: body,
        connectTimeout: 20000,
        readTimeout: 35000,
        expectDataType: http.HttpDataType.STRING
      };
      const resp = await client.request(url, opts);
      const rawText = typeof resp.result === 'string' ? resp.result : '';
      if (resp.responseCode >= 200 && resp.responseCode < 300) {
        if (!rawText) {
          return JSON.parse('{}') as T;
        }
        return JSON.parse(rawText) as T;
      }
      throw new Error(`HTTP ${resp.responseCode}: ${rawText.slice(0, 200)}`);
    } finally {
      client.destroy();
    }
  }
}
