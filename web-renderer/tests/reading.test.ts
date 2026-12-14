import { describe, expect, it } from 'vitest';
import { renderMarkdown } from '../src/markdown/renderer';

describe('Chinese Markdown reading', () => {
  const html = (source: string) => renderMarkdown(source, '学习/示例.md').html;

  it('pairs quoted strong spans in Chinese without swallowing later text', () => {
    const result = html('> [!tip] 直觉\n> 一座**“分柜子的快递驿站”**：共 $S$ 个。把**“翻译地址 → 动手改状态”**拆成步骤。');
    expect(result).toContain('一座<strong>“分柜子的快递驿站”</strong>：共');
    expect(result).toContain('把<strong>“翻译地址 → 动手改状态”</strong>拆成步骤');
    expect(result).not.toContain('**');
  });

  it('keeps inline math inside strong, without changing fenced or inline code', () => {
    const result = html('围绕**“单点振动 $x$ → 空间传播”**的逻辑');
    expect(result).toMatch(/<strong>“单点振动 <span class="katex"[\s\S]*空间传播”<\/strong>的逻辑/);
    expect(html('`**“示例”**`')).toContain('<code>**“示例”**</code>');
    expect(html('```\n**“示例”**\n```')).not.toContain('<strong>');
    expect(html('**普通**“原文”')).toContain('<strong>普通</strong>“原文”');
    expect(html('还要**“先做”**再**“检查”**一遍')).toContain('还要<strong>“先做”</strong>再<strong>“检查”</strong>一遍');
    expect(html('未完成**“引用”')).toContain('**“引用”');
    expect(html('**正常**与**普通**')).toContain('<strong>正常</strong>与<strong>普通</strong>');
  });

  it('preserves external URL query and fragment, and routes only local notes internally', () => {
    const result = html('[**外链**](https://example.org/search?q=%E4%B9%A6&n=2#p) [笔记](a.md)');
    expect(result).toContain('href="https://example.org/search?q=%E4%B9%A6&amp;n=2#p"><strong>外链</strong>');
    expect(result.match(/data-link-type="mdlink"/g)).toHaveLength(1);
  });
});
