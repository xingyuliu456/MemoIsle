import { http } from '@kit.NetworkKit';
import { RemoteTreeEntry, SyncConfig } from '../../models/SyncModels';
import { RestSyncProvider, TreeItem } from './RestSyncProvider';

interface TreePage {
  tree: TreeItem[];
  truncated?: boolean;
}
interface Mutation {
  message: string;
  branch: string;
  sha?: string;
  content?: string;
  access_token?: string;
}
interface ContentInfo {
  sha?: string;
}
interface MutationResult {
  content?: ContentInfo;
}

// Gitee v5, GitCode and GitHub use the Git Trees and Contents API family.
export class GiteeSyncProvider extends RestSyncProvider {
  protected paged: boolean = false;
  protected createMethod: http.RequestMethod = http.RequestMethod.POST;

  public async fetchRemoteTree(cfg: SyncConfig, token: string): Promise<RemoteTreeEntry[]> {
    const entries: RemoteTreeEntry[] = [];
    const seen = new Set<string>();
    let ref = cfg.branch;
    if (this.paged) {
      const head = (await this.branch(cfg, token)).commit;
      ref = head?.sha || head?.id || cfg.branch;
    }
    const path = `/git/trees/${encodeURIComponent(ref)}?recursive=1`;
    for (let page = 1; ; page++) {
      const result = await this.request<TreePage>(cfg, token, path + (this.paged ? `&per_page=100&page=${page}` : ''));
      if (result.truncated) {
        throw new Error('远端目录被截断，已停止同步以防误删');
      }
      this.appendPage(entries, result.tree, seen);
      if (!this.paged || result.tree.length < 100) {
        return entries;
      }
    }
  }

  protected async mutate(cfg: SyncConfig, token: string, path: string, message: string,
    sha: string, content?: string): Promise<string> {
    const url = '/contents/' + path.split('/').map((s: string) => encodeURIComponent(s)).join('/');
    const body: Mutation = { message, branch: cfg.branch, sha: sha || undefined, content };
    if (cfg.provider === 'gitee') {
      if (content === undefined) {
        await this.request<MutationResult>(cfg, token, url + `?sha=${encodeURIComponent(sha)}` +
          `&branch=${encodeURIComponent(cfg.branch)}&message=${encodeURIComponent(message)}`, http.RequestMethod.DELETE);
        return '';
      }
      body.access_token = token;
    }
    const method = content === undefined ? http.RequestMethod.DELETE :
      sha ? http.RequestMethod.PUT : this.createMethod;
    const result = await this.request<MutationResult>(cfg, token, url, method, body);
    if (content === undefined) {
      return '';
    }
    return result.content?.sha || await this.verifyWrite(cfg, token, url, content);
  }
}

export class GitHubSyncProvider extends GiteeSyncProvider {
  protected createMethod: http.RequestMethod = http.RequestMethod.PUT;
}

export class GitCodeSyncProvider extends GiteeSyncProvider {
  protected paged: boolean = true;
}
