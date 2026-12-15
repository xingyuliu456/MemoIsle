import { describe, it, expect, vi, afterEach } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { renderMarkdown } from '../src/markdown/renderer';
import { ForceGraph } from '../src/graph/ForceGraph';
import { collectEmbeds } from '../../entry/src/main/ets/services/NoteEmbeds.ets';
import { LinkParser } from '../../entry/src/main/ets/services/LinkParser.ets';
import { parseRepoUrl } from '../../entry/src/main/ets/services/sync/RepoAddress.ets';
import { SyncDiffEngine } from '../../entry/src/main/ets/services/sync/SyncDiffEngine.ets';

describe('embedded articles', () => {
  it('renders the relative Git note with assets resolved against its own folder', () => {
    const root = 'D:/My-Knowledge-Vault';
    const file = '00-Blog/git操作.md';
    const target = 'git操作/git核心命令.md';
    const article = '![git核心命令](../git操作/git核心命令.md)';
    const body = '# Markdown\n\n![图](assets/a.svg)\n\n[正文](b.md)';
    const notes = collectEmbeds(file, article, [target], () => body);
    const { html } = renderMarkdown(article, file, notes);
    expect(html).toContain('class="mi-embed"');
    expect(html).toContain('>Markdown</h1>');
    expect(html).toContain('/git%E6%93%8D%E4%BD%9C/assets/a.svg');
    expect(html).toContain('data-target="git操作/b.md"');
    expect(html).not.toContain('.md" alt=');
    if (fs.existsSync(path.join(root, target)) && fs.existsSync(path.join(root, file))) {
      const raw = fs.readFileSync(path.join(root, file), 'utf8');
      if (raw.includes(article)) {
        const real = collectEmbeds(file, raw, [target], p => fs.readFileSync(path.join(root, p), 'utf8'));
        expect(renderMarkdown(raw, file, real).html).toContain('Git 核心心智模型');
      }
    }
  });

  it('supports empty labels, escaped paths, heading slices and cycles without rendering code samples', () => {
    const files = { 'a.md': '![](docs/a%20b.md#Part)\n\n`![](fake.md)`',
      'docs/a b.md': '# Part\n![[a]]\n## Sub\n**included**\n# End\nexcluded', 'fake.md': 'fake' };
    const embeds = collectEmbeds('a.md', files['a.md'], Object.keys(files), p => files[p]);
    expect(embeds.map(n => n.path)).toEqual(['docs/a b.md']);
    const { html } = renderMarkdown(files['a.md'], 'a.md', embeds);
    expect(html).toContain('循环引用');
    expect(html).toContain('<strong>included</strong>');
    expect(html).not.toContain('excluded');
    expect(renderMarkdown('![](404.md)', 'a.md').html).toContain('无法载入引用');
  });

  it('indexes note embeds, excluding images and fenced code', () => {
    const links = LinkParser.extractLinks('![[photo.png]] ![[Home]] ![](../a.md) ![](a.jpg)\n```\n![[fake]]\n```', 'x/y.md');
    expect(links.map(l => l.target)).toEqual(['Home', 'a.md']);
    expect(renderMarkdown('![[photo.png]]', 'a.md').html).toContain('<img');
  });
});

describe('graph default view', () => {
  afterEach(() => vi.unstubAllGlobals());
  it('shows every visible label after zoom, even during selection, search and collisions', () => {
    vi.stubGlobal('window', { addEventListener() {}, devicePixelRatio: 2 });
    const frames = [];
    vi.stubGlobal('requestAnimationFrame', fn => frames.push(fn));
    const handlers = {};
    const labels = [];
    const widths = [];
    const ctx = new Proxy({
      measureText: () => ({width: 60}),
      fillText(label, x, y) { labels.push({label, x, y}); },
      lineTo() {}, stroke() { widths.push(this.strokeStyle); }
    }, { get: (obj, key) => obj[key] ?? (() => {}) });
    const graph = new ForceGraph({ getContext: () => ctx, addEventListener(name, fn) { handlers[name] = fn; },
      getBoundingClientRect: () => ({ width: 375, height: 655 }) }, () => {}, () => {});
    expect(widths).toEqual([]);
    const nodes = Array.from({ length: 257 }, (_, i) => ({ id: String(i), label: '笔记' + i, folder: '' }));
    graph.setData({ nodes, edges: [{ source: '0', target: '1' }], activeNodeId: '0', theme: 'dark' });
    expect(labels).toEqual([]);
    expect(widths[0]).toContain('0.18');
    graph.setSearch('笔记0');
    expect(labels.map(n => n.label)).toEqual(['笔记0']);
    graph.setSearch('');
    for (let i = 0; i < 20; i++) {
      labels.length = 0;
      handlers.wheel({ deltaY: -1, clientX: 188, clientY: 328, preventDefault() {} });
      frames.splice(0).forEach(fn => fn());
    }
    expect(labels.length).toBeGreaterThan(1);
    const onScreen = () => graph.nodes.filter(n => {
      const x = n.x * graph.scale + graph.offsetX;
      const y = n.y * graph.scale + graph.offsetY;
      const nearestX = Math.max(0, Math.min(x, 375));
      const nearestY = Math.max(0, Math.min(y, 655));
      return Math.hypot(x - nearestX, y - nearestY) < graph.drawRadius(n) * graph.scale;
    });
    expect(labels.map(l => l.label).sort()).toEqual(onScreen().map(n => n.label).sort());
    graph.selectedNode = onScreen()[0];
    const overlap = onScreen()[1];
    const prev = [overlap.x, overlap.y];
    overlap.x = graph.selectedNode.x;
    overlap.y = graph.selectedNode.y;
    labels.length = 0;
    graph.setSearch(graph.selectedNode.label);
    expect(labels.map(l => l.label).sort()).toEqual(onScreen().map(n => n.label).sort());
    expect(labels.every(l => l.y >= 0 && l.y < 655)).toBe(true);
    [overlap.x, overlap.y] = prev;
    graph.setSearch('');
    labels.length = 0;
    graph.resetView();
    expect(labels).toEqual([]);
  });
});

describe('remote configuration and diff', () => {
  it('detects known hosts and GitLab subgroups, including a self-managed HTTPS instance', () => {
    for (const host of ['gitlab.com', 'gitlab.cn', 'jihulab.com', 'git.example.org:8443']) {
      expect(parseRepoUrl(`https://${host}/group/sub/repo.git`)).toEqual({
        provider: 'gitlab', apiBase: `https://${host}/api/v4`, owner: 'group/sub', repo: 'repo'
      });
    }
    expect(parseRepoUrl('git@github.com:abc/test.git', 'https://mirror.local/v3/').apiBase).toBe('https://mirror.local/v3');
    expect(parseRepoUrl('https://gitcode.com/x/y.git').provider).toBe('gitcode');
    expect(parseRepoUrl('https://gitee.com/x/y/').provider).toBe('gitee');
    expect(parseRepoUrl('https://github.com/x/y', 'http://proxy')).toBeNull();
    expect(parseRepoUrl('https://key@github.com/x/y')).toBeNull();
    expect(parseRepoUrl('https://github.com/x/y/tree/main')).toBeNull();
  });
  it('uploads a locally tracked file that never existed remotely', () => {
    const plan = SyncDiffEngine.computePlan([], { entries: [
      { path: 'new.md', remoteSha: '', dirty: true, deletedLocally: false }
    ] }, ['new.md']);
    expect(plan.toPushCreate).toEqual(['new.md']);
    expect(plan.conflicts).toEqual([]);
  });
});
