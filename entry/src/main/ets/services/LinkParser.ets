import { PathUtils } from '../common/PathUtils';
import { ParsedLink } from '../models/VaultModels';

export class LinkParser {
  public static stripCodeBlocks(markdown: string): string {
    // Replace fenced code blocks with newlines so line offsets stay sane
    let cleaned = markdown.replace(/```[\s\S]*?```/g, '\n');
    cleaned = cleaned.replace(/~~~[\s\S]*?~~~/g, '\n');
    cleaned = cleaned.replace(/`[^`\r\n]+`/g, ' ');
    return cleaned;
  }

  public static extractHeadings(markdown: string): string[] {
    const cleaned = LinkParser.stripCodeBlocks(markdown);
    const lines = cleaned.split(/\r?\n/);
    const headings: string[] = [];
    const headingRe = /^#{1,6}\s+(.+?)\s*#*\s*$/;
    for (let i = 0; i < lines.length; i++) {
      const m = headingRe.exec(lines[i]);
      if (m && m[1]) {
        headings.push(m[1].trim());
      }
    }
    return headings;
  }

  public static extractLinks(markdown: string, sourceNotePath: string): ParsedLink[] {
    const cleaned = LinkParser.stripCodeBlocks(markdown);
    const lines = cleaned.split(/\r?\n/);
    const links: ParsedLink[] = [];

    const wikiRe = /!?\[\[([^\]\r\n]+)\]\]/g;
    const mdRe = /!?\[([^\]]*)\]\((<[^>\r\n]+>|(?:[^()\r\n]|\([^()\r\n]*\))+)\)/g;

    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const snippet = line.trim().slice(0, 140);

      // 1. Wikilinks: [[Target#Heading|Alias]]
      wikiRe.lastIndex = 0;
      let wm: RegExpExecArray | null = wikiRe.exec(line);
      while (wm !== null) {
        const inner = wm[1].trim();
        const pipeIdx = inner.indexOf('|');
        const rawTarget = (pipeIdx === -1 ? inner : inner.slice(0, pipeIdx)).trim();
        const alias = (pipeIdx === -1 ? '' : inner.slice(pipeIdx + 1)).trim();
        const hashIdx = rawTarget.indexOf('#');
        const target = (hashIdx === -1 ? rawTarget : rawTarget.slice(0, hashIdx)).trim();
        const heading = (hashIdx === -1 ? '' : rawTarget.slice(hashIdx + 1)).trim();

        if (target.length > 0 && !(wm[0].startsWith('!') && /\.(png|jpe?g|gif|webp|svg|bmp|avif|pdf|mp[34]|wav)$/i.test(target))) {
          links.push({
            rawLink: wm[0],
            target,
            heading,
            alias,
            linkType: 'wikilink',
            contextSnippet: snippet
          });
        }
        wm = wikiRe.exec(line);
      }

      // 2. Relative Markdown note links: [Text](./path/note.md#heading)
      mdRe.lastIndex = 0;
      let mm: RegExpExecArray | null = mdRe.exec(line);
      while (mm !== null) {
        const label = mm[1].trim();
        const href = mm[2].trim().replace(/\s+["'][^"']*["']$/, '').replace(/^<|>$/g, '');
        if (href && !/^(https?:|mailto:|tel:|#)/i.test(href)) {
          const hashIdx = href.indexOf('#');
          const rawPath = (hashIdx === -1 ? href : href.slice(0, hashIdx)).trim();
          const rawHeading = (hashIdx === -1 ? '' : href.slice(hashIdx + 1)).trim();
          if (rawPath && (rawPath.toLowerCase().endsWith('.md') || (!mm[0].startsWith('!') && !rawPath.includes('.')))) {
            const resolved = PathUtils.resolveRelative(sourceNotePath, rawPath);
            let decodedHeading = rawHeading;
            try {
              decodedHeading = decodeURIComponent(rawHeading);
            } catch {
              // ignore
            }
            links.push({
              rawLink: mm[0],
              target: resolved,
              heading: decodedHeading,
              alias: label,
              linkType: 'mdlink',
              contextSnippet: snippet
            });
          }
        }
        mm = mdRe.exec(line);
      }
    }

    return links;
  }

  public static extractAttachmentRefs(markdown: string, sourceNotePath: string): string[] {
    const refs: string[] = [];
    const mdImgRe = /!\[[^\]]*\]\(([^)\r\n]+)\)/g;
    const wikiEmbedRe = /!\[\[([^\]\r\n]+)\]\]/g;
    const htmlImgRe = /<img\b[^>]*\bsrc=["']([^"']+)["'][^>]*>/gi;

    let m: RegExpExecArray | null = mdImgRe.exec(markdown);
    while (m !== null) {
      const src = m[1].trim().split(' ')[0];
      if (src && !/^(https?:|data:)/i.test(src) && !/\.md(#|$)/i.test(src)) {
        refs.push(PathUtils.resolveRelative(sourceNotePath, src));
      }
      m = mdImgRe.exec(markdown);
    }

    m = wikiEmbedRe.exec(markdown);
    while (m !== null) {
      const inner = m[1].split('|')[0].trim();
      if (inner && PathUtils.isImageFile(inner)) {
        refs.push(PathUtils.resolveRelative(sourceNotePath, inner));
      }
      m = wikiEmbedRe.exec(markdown);
    }

    m = htmlImgRe.exec(markdown);
    while (m !== null) {
      const src = m[1].trim();
      if (src && !/^(https?:|data:)/i.test(src) && !/\.md(#|$)/i.test(src)) {
        refs.push(PathUtils.resolveRelative(sourceNotePath, src));
      }
      m = htmlImgRe.exec(markdown);
    }

    return refs;
  }

  public static resolveTargetNote(
    target: string,
    sourceNotePath: string,
    allNotePaths: string[]
  ): string | null {
    const clean = target.replace(/\\/g, '/').trim();
    if (!clean) {
      return null;
    }

    const withMd = clean.toLowerCase().endsWith('.md') ? clean : `${clean}.md`;
    const pathSet = new Set<string>(allNotePaths);

    // 1. Exact path from vault root
    const normDirect = PathUtils.normalize(withMd);
    if (pathSet.has(normDirect)) {
      return normDirect;
    }

    // 2. Relative to current note's directory
    const relResolved = PathUtils.resolveRelative(sourceNotePath, withMd);
    if (pathSet.has(relResolved)) {
      return relResolved;
    }

    // 3. Suffix match (e.g. [[Java/JVM]] or [[笔记名]])
    const targetLower = normDirect.toLowerCase();
    const targetStemLower = PathUtils.stem(normDirect).toLowerCase();
    let stemCandidate: string | null = null;

    for (let i = 0; i < allNotePaths.length; i++) {
      const candidate = allNotePaths[i];
      const candLower = candidate.toLowerCase();
      if (candLower === targetLower || candLower.endsWith(`/${targetLower}`)) {
        return candidate;
      }
      if (!stemCandidate && PathUtils.stem(candidate).toLowerCase() === targetStemLower) {
        stemCandidate = candidate;
      }
    }

    return stemCandidate;
  }
}
