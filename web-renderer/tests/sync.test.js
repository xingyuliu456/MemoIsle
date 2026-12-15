import { it, describe, beforeEach, afterEach, expect, vi } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { randomUUID } from 'node:crypto';
import { VaultSession } from '../../entry/src/main/ets/services/VaultSession.ets';
import { VaultManager } from '../../entry/src/main/ets/services/VaultManager.ets';
import { SyncEngine } from '../../entry/src/main/ets/services/sync/SyncEngine.ets';
import { SecretStore } from '../../entry/src/main/ets/services/SecretStore.ets';
import { GiteeSyncProvider, GitCodeSyncProvider, GitHubSyncProvider } from '../../entry/src/main/ets/services/sync/GiteeSyncProvider.ets';
import { GitLabSyncProvider } from '../../entry/src/main/ets/services/sync/GitLabSyncProvider.ets';

const request = vi.fn();
const prefs = new Map();
const secrets = new Map();
const databases = new Set();
const app = new Map();
let ctx;
vi.mock('@kit.ArkTS', () => ({ util: {
  TextEncoder: class { encodeInto(s) { return new TextEncoder().encode(s); } },
  TextDecoder: { create: () => ({ decodeToString: b => new TextDecoder().decode(b) }) },
  Base64Helper: class {
    encodeToStringSync(b) { return Buffer.from(b).toString('base64'); }
    decodeSync(s) { return Buffer.from(s, 'base64'); }
  },
  generateRandomUUID: () => randomUUID()
} }));
vi.mock('@kit.NetworkKit', () => ({ http: {
  RequestMethod: { GET: 'GET', PUT: 'PUT', DELETE: 'DELETE', POST: 'POST' },
  HttpDataType: { STRING: 'string' },
  createHttp: () => ({ request, destroy() {} })
} }));
vi.mock('@kit.AssetStoreKit', () => ({ asset: {
  Tag: { ALIAS: 1, SECRET: 2 }, Accessibility: {}, ConflictResolution: {}, ReturnType: {},
  add(m) { secrets.set(Buffer.from(m.get(1)).toString(), m.get(2)); },
  query(m) {
    const val = secrets.get(Buffer.from(m.get(1)).toString());
    return val ? [new Map([[2, val]])] : [];
  },
  remove(m) { secrets.delete(Buffer.from(m.get(1)).toString()); }
} }));
vi.mock('@kit.ArkData', () => ({
  preferences: { getPreferences: () => ({
    get: (k, d) => prefs.get(k) ?? d, put: (k, v) => prefs.set(k, v), delete: k => prefs.delete(k), flush() {}
  }) },
  relationalStore: {
    SecurityLevel: { S1: 1 },
    getRdbStore: (_ctx, config) => {
      databases.add(config.name);
      return { executeSql() {}, insert() {}, async close() {} };
    },
    deleteRdbStore: (_ctx, name) => databases.delete(name)
  }
}));
vi.mock('@kit.CoreFileKit', async () => {
  const fs = await import('node:fs');
  return { fileIo: {
    OpenMode: { CREATE: 1, TRUNC: 2, WRITE_ONLY: 4, READ_ONLY: 0, READ_WRITE: 8 },
    accessSync: fs.existsSync, renameSync: fs.renameSync, statSync: fs.statSync, fsyncSync: fs.fsyncSync,
    mkdirSync: p => fs.mkdirSync(p, { recursive: true }), listFileSync: fs.readdirSync,
    openSync: (p, flags) => ({ fd: fs.openSync(p, flags ? 'w' : 'r') }),
    readSync: (fd, b) => fs.readSync(fd, new Uint8Array(b)),
    readTextSync: p => fs.readFileSync(p, 'utf8'),
    writeSync: (fd, b) => fs.writeSync(fd, new Uint8Array(b)),
    closeSync: f => fs.closeSync(f.fd), unlinkSync: fs.unlinkSync,
    rmdirSync: p => fs.rmSync(p, { recursive: true })
  } };
});

const cfg = provider => ({ provider, owner: 'group', repo: 'notes', branch: 'main',
  repoUrl: `https://${provider}.com/group/notes.git`, autoPullOnForeground: false });
const reply = (value, code = 200) => request.mockResolvedValueOnce({ responseCode: code, result: JSON.stringify(value) });
const page = Array.from({ length: 100 }, (_, i) => ({ id: 's' + i, type: 'blob', path: `${i}.md` }));
beforeEach(() => {
  request.mockReset();
  app.clear();
  prefs.clear();
  secrets.clear();
  databases.clear();
  vi.stubGlobal('AppStorage', { get: k => app.get(k), setOrCreate: (k,v) => app.set(k,v) });
  ctx = { filesDir: fs.mkdtempSync(path.join(os.tmpdir(), 'memoisle-')) };
});
afterEach(() => {
  vi.unstubAllGlobals();
  fs.rmSync(ctx.filesDir, { recursive: true });
});

describe('multi-vault sandbox with mocked HarmonyOS kits', () => {
  it('migrates existing files, sync baseline, read-only preference and token, isolates vaults and deletes only inactive data', async () => {
    const root = ctx.filesDir;
    fs.mkdirSync(root + '/vault/课程', { recursive: true });
    fs.writeFileSync(root + '/vault/课程/A.md', 'original');
    fs.writeFileSync(root + '/vault/课程/fig.png', Buffer.from([0, 1, 255]));
    fs.writeFileSync(root + '/sync_manifest.json', JSON.stringify({ branch: 'main', lastSyncTime: 123,
      entries: [{path: '课程/A.md', remoteSha: 'before', dirty: true}] }));
    prefs.set('sync_config_json', JSON.stringify(cfg('gitee')));
    prefs.set('app_read_only_mode', true);
    prefs.set('memoisle_token_fallback', 'first');
    await VaultSession.init(ctx);
    const first = SyncEngine.getInstance();
    expect(await first.savedToken(cfg('gitee'))).toBe('first');
    expect(await first.savedToken(cfg('github'))).toBe('');
    expect(first.getDirtyPaths().has('课程/A.md')).toBe(true);
    expect(app.get('memoisle_read_only_mode')).toBe(true);
    expect(app.get('memoisle_last_sync_time')).toBe(123);
    expect([...new Uint8Array(VaultManager.getInstance().readBinary('课程/fig.png'))]).toEqual([0,1,255]);
    VaultSession.update('default', true, ['课程']);
    const id = VaultSession.create('另一个库', false);
    await VaultSession.open(ctx, id);
    expect(VaultManager.getInstance().exists('课程/A.md')).toBe(false);
    expect(app.get('memoisle_read_only_mode')).toBe(false);
    expect(app.get('memoisle_last_sync_time')).toBe(0);
    expect(SyncEngine.getInstance().getDirtyPaths().size).toBe(0);
    expect(VaultSession.current().expanded).toEqual([]);
    VaultManager.getInstance().writeText('课程/A.md', 'second');
    await SyncEngine.getInstance().saveConfig(cfg('github'), 'second-key');
    expect(await SyncEngine.getInstance().savedToken({ ...cfg('github'), apiBase: 'https://other.local' })).toBe('');
    expect([...secrets.keys()].sort()).toEqual(['memoisle_pat_default', 'memoisle_pat_' + id].sort());
    expect(databases.size).toBe(2);
    await VaultSession.open(ctx, 'default');
    await VaultSession.init(ctx);
    expect(VaultSession.current().expanded).toEqual(['课程']);
    expect(VaultManager.getInstance().readText('课程/A.md')).toBe('original');
    expect(await SecretStore.getToken('default')).toBe('first');
    await expect(VaultSession.remove(ctx, 'default')).rejects.toThrow();
    await VaultSession.remove(ctx, id);
    expect(fs.existsSync(`${root}/vaults/${id}`)).toBe(false);
    expect(databases.size).toBe(1);
    expect(await SecretStore.getToken(id)).toBe('');
    expect(request).not.toHaveBeenCalled();
  });

  it('renames the display name only, including inactive vaults, and rejects invalid names', async () => {
    await VaultSession.init(ctx);
    VaultManager.getInstance().writeText('笔记.md', '正文');
    VaultSession.rememberView('default', '笔记.md', 230);
    VaultSession.update('default', true, ['资料']);
    const before = VaultSession.current();
    const other = VaultSession.create('课程', false);
    for (const name of ['  ', '课程 ', '长'.repeat(41)]) {
      expect(() => VaultSession.rename('default', name)).toThrow();
    }
    VaultSession.rename('default', '  我的笔记  ');
    VaultSession.rename(other, '学期项目');
    await VaultSession.init(ctx);
    expect(VaultSession.current()).toEqual({ ...before, name: '我的笔记' });
    expect(VaultSession.list().find(v => v.id === other).name).toBe('学期项目');
    expect(VaultManager.getInstance().readText('笔记.md')).toBe('正文');
  });

  it('restores last note and fractional tree offset independently after restart and switching', async () => {
    await VaultSession.init(ctx);
    VaultManager.getInstance().writeText('课程/B.md', 'B');
    VaultSession.rememberView('default', '课程/B.md');
    VaultSession.rememberView('default', undefined, 839.5);
    VaultSession.update('default', true, ['课程']);
    const second = VaultSession.create('工作', false);
    await VaultSession.open(ctx, second);
    expect(app.get('memoisle_active_note_path')).toBe('');
    VaultSession.rememberView('default', undefined, 0);
    VaultManager.getInstance().writeText('C.md', 'C');
    VaultSession.rememberView(second, 'C.md', 44);
    app.clear();
    await VaultSession.init(ctx);
    expect(app.get('memoisle_active_note_path')).toBe('C.md');
    expect(VaultSession.current().treeOffset).toBe(44);
    await VaultSession.open(ctx, 'default');
    expect(app.get('memoisle_active_note_path')).toBe('课程/B.md');
    expect(VaultSession.current().treeOffset).toBe(839.5);
    VaultManager.getInstance().deletePath('课程/B.md');
    await VaultSession.init(ctx);
    expect(app.get('memoisle_active_note_path')).toBe('');
  });

  it('holds switching until sync completes and blocks pushes and conflict overrides in read-only mode', async () => {
    await VaultSession.init(ctx);
    const engine = SyncEngine.getInstance();
    await engine.saveConfig(cfg('gitee'), 'pat');
    VaultManager.getInstance().writeText('new.md', 'local');
    engine.markLocalModified('new.md');
    VaultSession.update('default', true, []);
    const other = VaultSession.create('2', false);
    reply({ tree: [] });
    const running = engine.sync(false);
    await expect(VaultSession.open(ctx, other)).rejects.toThrow();
    expect((await running).pushedCount).toBe(0);
    expect(request).toHaveBeenCalledTimes(1);
    await expect(engine.resolveConflict({}, 'overwrite_remote')).rejects.toThrow();
    await expect(engine.saveConfig(cfg('gitcode'), 'other')).rejects.toThrow();
  });
});

describe('Git API request contracts', () => {
  it('uses GitHub PUT for creation and a JSON SHA on DELETE, with a dedicated proxy origin', async () => {
    const provider = new GitHubSyncProvider();
    const config = { ...cfg('github'), apiBase: 'https://proxy.example/v3' };
    reply({content: {sha: 'v1'}});
    reply({});
    expect(await provider.createFile(config,'pat','a/b c.md',new Uint8Array([65]).buffer,'new')).toBe('v1');
    await provider.deleteFile(config,'pat','a/b c.md','v1','del');
    const [[url, put], [, del]] = request.mock.calls;
    expect(url).toBe('https://proxy.example/v3/repos/group/notes/contents/a/b%20c.md');
    expect(put.method).toBe('PUT');
    expect(put.header.Authorization).toBe('Bearer pat');
    expect(JSON.parse(put.extraData).content).toBe('QQ==');
    expect(del.method).toBe('DELETE');
    expect(JSON.parse(del.extraData).sha).toBe('v1');
  });

  it('pages a stable GitLab tree and verifies last_commit_id and blob_id on updates', async () => {
    const provider = new GitLabSyncProvider();
    const config = { ...cfg('gitlab'), owner: 'group/sub', repoUrl: 'https://gitlab.cn/group/sub/notes' };
    reply({ commit: { id: 'head' } });
    reply(page);
    reply([{ type: 'blob', id: 'last', path: 'end.md' }]);
    const files = await provider.fetchRemoteTree(config, 'pat');
    expect(files).toHaveLength(101);
    expect(request.mock.calls[2][0]).toContain('gitlab.cn/api/v4/projects/group%2Fsub%2Fnotes/repository/tree?recursive=true&ref=head&per_page=100&page=2');
    reply({blob_id: 'base', last_commit_id: 'commit'});
    reply({branch: 'main'});
    reply({blob_id: 'updated', content: 'Yg=='});
    expect(await provider.updateFile(config,'pat','a/b.md',new Uint8Array([98]).buffer,'base','edit')).toBe('updated');
    expect(JSON.parse(request.mock.calls[4][1].extraData).last_commit_id).toBe('commit');
    reply({blob_id: 'changed', last_commit_id: 'other'});
    await expect(provider.deleteFile(config,'pat','a/b.md','base','del')).rejects.toThrow();
  });

  it('rejects truncated or repeated trees before computing deletes', async () => {
    reply({ tree: [], truncated: true });
    await expect(new GiteeSyncProvider().fetchRemoteTree(cfg('gitee'),'pat')).rejects.toThrow();
    reply({commit:{sha:'head'}});
    reply({tree: page});
    reply({tree: page});
    await expect(new GitCodeSyncProvider().fetchRemoteTree(cfg('gitcode'),'pat')).rejects.toThrow();
  });

  it('reads GitCode file SHA when only the commit was returned', async () => {
    reply({commit:{sha:'commit'}});
    reply({sha:'blob', content:'YQ=='});
    expect(await new GitCodeSyncProvider().createFile(cfg('gitcode'),'pat','a.md',
      new Uint8Array([97]).buffer,'new')).toBe('blob');
    expect(request.mock.calls[0][0]).toContain('https://api.gitcode.com/api/v5/repos/');
  });
});
