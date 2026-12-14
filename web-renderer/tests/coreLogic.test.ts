import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { PathUtils } from '../../entry/src/main/ets/common/PathUtils.ets';
import { LinkParser } from '../../entry/src/main/ets/services/LinkParser.ets';
import { SyncDiffEngine } from '../../entry/src/main/ets/services/sync/SyncDiffEngine.ets';
import type { RemoteTreeEntry, SyncManifest } from '../../entry/src/main/ets/models/SyncModels.ets';

describe('ArkTS Core Logic: PathUtils & LinkParser', () => {
  it('resolves relative paths, MIME types, and conflict copy names', () => {
    expect(PathUtils.resolveRelative('基础物理学B/力学.md', './assets/fig1.svg')).toBe(
      '基础物理学B/assets/fig1.svg'
    );
    expect(PathUtils.getMimeType('diagram.svg')).toBe('image/svg+xml');
    expect(PathUtils.isSafeRelativePath('../secret')).toBe(false);
    expect(PathUtils.isSafeRelativePath('Java/JVM.md')).toBe(true);

    const copy = PathUtils.buildConflictCopyPath('概率论/第1章.md', new Date(2026, 11, 13, 23, 5));
    expect(copy).toBe('概率论/第1章.conflict-20261213-2305.md');
  });

  it('extracts both wikilinks and relative .md links while ignoring code blocks', () => {
    const md = [
      '参见 [[离散数学2/图论#欧拉图|欧拉图]] 和 [概率论基础](../概率论/基础.md#定义)。',
      '```ts',
      'const fake = "[[NotALink]] [nope](./fake.md)";',
      '```',
      '行内代码 `[[AlsoNotALink]]` 不应解析。'
    ].join('\n');

    const links = LinkParser.extractLinks(md, '课程/索引.md');
    expect(links.length).toBe(2);
    expect(links[0].linkType).toBe('wikilink');
    expect(links[0].target).toBe('离散数学2/图论');
    expect(links[0].heading).toBe('欧拉图');
    expect(links[1].linkType).toBe('mdlink');
    expect(links[1].target).toBe('概率论/基础.md');

    const resolved = LinkParser.resolveTargetNote('图论', '课程/索引.md', [
      '离散数学2/图论.md',
      '概率论/基础.md'
    ]);
    expect(resolved).toBe('离散数学2/图论.md');
  });

  it('parses links across all real notes in D:\\My-Knowledge-Vault', () => {
    const vaultRoot = 'D:\\My-Knowledge-Vault';
    if (!fs.existsSync(vaultRoot)) return;

    const relPaths: string[] = [];
    const walk = (dir: string) => {
      for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        if (entry.name.startsWith('.')) continue;
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) walk(full);
        else if (entry.name.endsWith('.md')) {
          relPaths.push(path.relative(vaultRoot, full).replace(/\\/g, '/'));
        }
      }
    };
    walk(vaultRoot);

    let totalResolvedEdges = 0;
    for (const rel of relPaths) {
      const content = fs.readFileSync(path.join(vaultRoot, rel), 'utf-8');
      const links = LinkParser.extractLinks(content, rel);
      for (const l of links) {
        if (LinkParser.resolveTargetNote(l.target, rel, relPaths)) {
          totalResolvedEdges++;
        }
      }
    }
    expect(totalResolvedEdges).toBeGreaterThan(50);
  });
});

describe('ArkTS Core Logic: SyncDiffEngine State Machine', () => {
  it('computes pulls, pushes, deletes, and conflicts deterministically', () => {
    const remoteTree: RemoteTreeEntry[] = [
      { path: 'new_remote.md', sha: 'sha-r1', type: 'blob', size: 10 },
      { path: 'updated_remote.md', sha: 'sha-r2-new', type: 'blob', size: 10 },
      { path: 'edited_local.md', sha: 'sha-r3', type: 'blob', size: 10 },
      { path: 'both_edited.md', sha: 'sha-r4-new', type: 'blob', size: 10 },
      { path: 'deleted_local.md', sha: 'sha-r5', type: 'blob', size: 10 },
      { path: '.git/HEAD', sha: 'ignored', type: 'blob', size: 5 }
    ];

    const manifest: SyncManifest = {
      version: 1,
      branch: 'main',
      lastSyncTime: 1000,
      entries: [
        { path: 'updated_remote.md', remoteSha: 'sha-r2-old', localHash: 'h2', dirty: false, deletedLocally: false, updatedAt: 1 },
        { path: 'edited_local.md', remoteSha: 'sha-r3', localHash: 'h3-new', dirty: true, deletedLocally: false, updatedAt: 1 },
        { path: 'both_edited.md', remoteSha: 'sha-r4-old', localHash: 'h4-new', dirty: true, deletedLocally: false, updatedAt: 1 },
        { path: 'deleted_local.md', remoteSha: 'sha-r5', localHash: 'h5', dirty: true, deletedLocally: true, updatedAt: 1 },
        { path: 'deleted_remote_clean.md', remoteSha: 'sha-r6', localHash: 'h6', dirty: false, deletedLocally: false, updatedAt: 1 },
        { path: 'deleted_remote_dirty.md', remoteSha: 'sha-r7', localHash: 'h7', dirty: true, deletedLocally: false, updatedAt: 1 }
      ]
    };

    const localFiles = [
      'updated_remote.md',
      'edited_local.md',
      'both_edited.md',
      'deleted_remote_clean.md',
      'deleted_remote_dirty.md',
      'new_local.md'
    ];

    const plan = SyncDiffEngine.computePlan(remoteTree, manifest, localFiles);

    expect(plan.toPull.map((x) => x.path).sort()).toEqual(['new_remote.md', 'updated_remote.md']);
    expect(plan.toDeleteLocally).toEqual(['deleted_remote_clean.md']);
    expect(plan.toPushCreate).toEqual(['new_local.md']);
    expect(plan.toPushUpdate.map((x) => x.path)).toEqual(['edited_local.md']);
    expect(plan.toPushDelete.map((x) => x.path)).toEqual(['deleted_local.md']);
    expect(plan.conflicts.map((x) => x.path).sort()).toEqual([
      'both_edited.md',
      'deleted_remote_dirty.md'
    ]);
  });
});
