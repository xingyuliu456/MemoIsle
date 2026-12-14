import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { renderMarkdown } from '../src/markdown/renderer';
import { normalizeVaultPath, toVaultAssetUrl } from '../src/markdown/wikilinkPlugin';

describe('MemoIsle Offline Markdown Renderer', () => {
  it('renders inline and block LaTeX math with KaTeX', () => {
    const md = '贝叶斯公式 $P(A|B)$ 如下：\n\n$$\nP(A|B) = \\frac{P(B|A)P(A)}{P(B)}\n$$\n';
    const res = renderMarkdown(md, '概率论/bayes.md');
    expect(res.html).toContain('katex');
    expect(res.html).toContain('mi-math-block');
    expect(res.html).not.toContain('mi-math-error');
  });

  it('renders Obsidian-style callouts including foldable variants', () => {
    const md = [
      '> [!tip] 重点提示',
      '> 这里是第一行内容',
      '',
      '> [!warning]- 折叠警告',
      '> 默认收起的内容'
    ].join('\n');
    const res = renderMarkdown(md, 'test.md');
    expect(res.html).toContain('data-callout="tip"');
    expect(res.html).toContain('重点提示');
    expect(res.html).toContain('<details class="mi-callout" data-callout="warning">');
  });

  it('rewrites local PNG/SVG images and HTML <img> to virtual vault origin', () => {
    const md = [
      '![架构图](./assets/arch.svg)',
      '![截图](../shared/pic.png)',
      '<img src="./assets/raw.png" width="200">'
    ].join('\n\n');
    const res = renderMarkdown(md, '计算机组成/ch1.md');
    expect(res.html).toContain('https://vault.memoisle.local/%E8%AE%A1%E7%AE%97%E6%9C%BA%E7%BB%84%E6%88%90/assets/arch.svg');
    expect(res.html).toContain('https://vault.memoisle.local/shared/pic.png');
    expect(res.html).toContain('https://vault.memoisle.local/%E8%AE%A1%E7%AE%97%E6%9C%BA%E7%BB%84%E6%88%90/assets/raw.png');
  });

  it('parses wikilinks and relative .md links with heading anchors', () => {
    const md = '参考 [[概率论#贝叶斯|贝叶斯公式]] 以及 [下一章](./ch2.md#总结)';
    const res = renderMarkdown(md, '课程/ch1.md');
    expect(res.html).toContain('data-link-type="wikilink"');
    expect(res.html).toContain('data-target="概率论"');
    expect(res.html).toContain('data-heading="贝叶斯"');
    expect(res.html).toContain('data-link-type="mdlink"');
    expect(res.html).toContain('data-target="课程/ch2.md"');
  });

  it('emits mermaid blocks and builds heading TOC', () => {
    const md = '# 一级标题\n\n## 二级标题\n\n```mermaid\ngraph TD\n  A-->B\n```\n';
    const res = renderMarkdown(md, 'graph-note.md');
    expect(res.hasMermaid).toBe(true);
    expect(res.html).toContain('<div class="mi-mermaid-wrap"><div class="mermaid">');
    expect(res.toc.length).toBe(2);
    expect(res.toc[0].level).toBe(1);
    expect(res.toc[1].text).toBe('二级标题');
  });

  it('normalizes nested relative paths safely', () => {
    expect(normalizeVaultPath('a/b/note.md', '../c/./img.png')).toBe('a/c/img.png');
    expect(toVaultAssetUrl('dir/note.md', 'https://example.com/a.png')).toBe('https://example.com/a.png');
  });

  it('stress-tests rendering all real Markdown notes from D:\\My-Knowledge-Vault without crashing', () => {
    const vaultRoot = 'D:\\My-Knowledge-Vault';
    if (!fs.existsSync(vaultRoot)) {
      return;
    }
    const mdFiles: string[] = [];
    const walk = (dir: string) => {
      for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        if (entry.name.startsWith('.')) continue;
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) walk(full);
        else if (entry.name.endsWith('.md')) mdFiles.push(full);
      }
    };
    walk(vaultRoot);
    expect(mdFiles.length).toBeGreaterThan(200);

    for (const absPath of mdFiles) {
      const rel = path.relative(vaultRoot, absPath).replace(/\\/g, '/');
      const raw = fs.readFileSync(absPath, 'utf-8');
      const rendered = renderMarkdown(raw, rel);
      expect(typeof rendered.html).toBe('string');
    }
  });
});
