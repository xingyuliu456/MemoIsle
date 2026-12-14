import { SyncConfig, SyncProviderType } from '../../models/SyncModels';

export interface RepoAddress {
  provider: SyncProviderType;
  owner: string;
  repo: string;
  apiBase: string;
}

export function parseRepoUrl(input: string, mirror: string = ''): RepoAddress | null {
  const url = input.trim().replace(/^git@([^:]+):/i, 'https://$1/').replace(/\/+$/, '').replace(/\.git$/i, '');
  const match = /^https:\/\/([a-z0-9.-]+(?::\d{1,5})?)\/([^?#\s\\]+)$/i.exec(url);
  if (!match) {
    return null;
  }
  const host = match[1].toLowerCase();
  const parts = match[2].split('/');
  if (parts.length < 2 || parts.some((s: string) => !s || s === '.' || s === '..' || s === '-' || /[@:%]/.test(s))) {
    return null;
  }
  let provider: SyncProviderType = 'gitlab';
  let apiBase = `https://${host}/api/v4`;
  if (host === 'github.com') {
    provider = 'github';
    apiBase = mirror.trim().replace(/\/+$/, '') || 'https://api.github.com';
    if (!/^https:\/\/[a-z0-9.-]+(?::\d{1,5})?(?:\/[\w.-]+)*$/i.test(apiBase) ||
      /\/\.\.?(\/|$)/.test(apiBase)) {
      return null;
    }
  } else if (host === 'gitcode.com') {
    provider = 'gitcode';
    apiBase = 'https://api.gitcode.com/api/v5';
  } else if (host === 'gitee.com') {
    provider = 'gitee';
    apiBase = 'https://gitee.com/api/v5';
  }
  if (provider !== 'gitlab' && parts.length !== 2) {
    return null;
  }
  const repo = parts.pop()!;
  return { provider, apiBase, owner: parts.join('/'), repo };
}

export function endpoint(cfg: SyncConfig): string {
  if (cfg.provider === 'gitee') {
    return 'https://gitee.com/api/v5';
  }
  const parsed = parseRepoUrl(cfg.repoUrl, cfg.apiBase);
  if (!parsed || cfg.provider !== parsed.provider) {
    throw new Error('请核对仓库与 API 地址');
  }
  return parsed.apiBase;
}

export function sameRepo(a: SyncConfig, b: SyncConfig): boolean {
  return a.provider === b.provider && a.owner === b.owner && a.repo === b.repo &&
    a.branch === b.branch && (a.provider !== 'gitlab' || endpoint(a) === endpoint(b));
}

export function tokenHint(provider: SyncProviderType): string {
  switch (provider) {
    case 'github': return 'GitHub · 选择目标仓库，Contents 设为只读或读写';
    case 'gitlab': return 'GitLab · 只读选 read_api，推送选 api';
    case 'gitcode': return 'GitCode · 授予目标仓库的读取或读写权限';
    default: return 'Gitee · 勾选 projects 权限';
  }
}
