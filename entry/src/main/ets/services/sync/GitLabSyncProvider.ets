import { http } from '@kit.NetworkKit';
import { RemoteTreeEntry, SyncConfig } from '../../models/SyncModels';
import { FileInfo, RestSyncProvider, TreeItem } from './RestSyncProvider';

interface GitLabMutation {
  branch: string;
  commit_message: string;
  content?: string;
  encoding?: string;
  last_commit_id?: string;
}

export class GitLabSyncProvider extends RestSyncProvider {
  public async fetchRemoteTree(cfg: SyncConfig, token: string): Promise<RemoteTreeEntry[]> {
    const entries: RemoteTreeEntry[] = [];
    const seen = new Set<string>();
    const ref = (await this.branch(cfg, token)).commit?.id;
    if (!ref) {
      throw new Error('未取得 GitLab 分支版本');
    }
    const path = `/repository/tree?recursive=true&ref=${encodeURIComponent(ref)}&per_page=100`;
    for (let page = 1; ; page++) {
      const items = await this.request<TreeItem[]>(cfg, token, `${path}&page=${page}`);
      this.appendPage(entries, items, seen);
      if (items.length < 100) {
        return entries;
      }
    }
  }

  protected async mutate(cfg: SyncConfig, token: string, path: string, message: string,
    sha: string, content?: string): Promise<string> {
    const url = '/repository/files/' + encodeURIComponent(path);
    const body: GitLabMutation = { branch: cfg.branch, commit_message: message };
    if (sha) {
      const old = await this.request<FileInfo>(cfg, token, `${url}?ref=${encodeURIComponent(cfg.branch)}`);
      if (old.blob_id !== sha || !old.last_commit_id) {
        throw new Error('远端文件已改变，请重新同步');
      }
      body.last_commit_id = old.last_commit_id;
    }
    if (content === undefined) {
      await this.request<FileInfo>(cfg, token, url, http.RequestMethod.DELETE, body);
      return '';
    }
    body.encoding = 'base64';
    body.content = content;
    await this.request<FileInfo>(cfg, token, url, sha ? http.RequestMethod.PUT : http.RequestMethod.POST, body);
    return this.verifyWrite(cfg, token, url, content);
  }
}
