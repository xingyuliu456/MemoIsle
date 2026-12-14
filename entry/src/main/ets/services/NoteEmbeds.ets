import { LinkParser } from './LinkParser';

export interface EmbeddedNote {
  path: string;
  markdown: string;
}

// Only pass referenced local notes to ArkWeb. Never expose a general filesystem bridge.
export function collectEmbeds(source: string, markdown: string, paths: string[],
  read: (path: string) => string): EmbeddedNote[] {
  const notes: EmbeddedNote[] = [];
  const seen = new Set<string>([source]);
  let remaining = 2000000;
  const visit = (path: string, text: string, depth: number): void => {
    if (depth >= 5 || !text.includes('![')) {
      return;
    }
    for (const link of LinkParser.extractLinks(text, path)) {
      if (!link.rawLink.startsWith('!') || notes.length >= 48) {
        continue;
      }
      const target = link.linkType === 'mdlink' ? link.target :
        LinkParser.resolveTargetNote(link.target, path, paths);
      if (!target || seen.has(target) || !paths.includes(target)) {
        continue;
      }
      seen.add(target);
      let body = '';
      try {
        body = read(target);
      } catch {
        continue;
      }
      if (body.length > remaining) {
        continue;
      }
      remaining -= body.length;
      notes.push({ path: target, markdown: body });
      visit(target, body, depth + 1);
    }
  };
  visit(source, markdown, 0);
  return notes;
}
