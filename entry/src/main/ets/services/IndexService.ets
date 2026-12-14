import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { PathUtils } from '../common/PathUtils';
import {
  GraphColorRule,
  GraphDataResult,
  GraphEdgeData,
  GraphNodeData,
  LinkEdgeRecord,
  NoteIndexRecord,
  SearchHit
} from '../models/VaultModels';
import { VaultManager } from './VaultManager';
import { LinkParser } from './LinkParser';

interface ObsidianColorRgb {
  rgb?: number;
}

interface ObsidianColorGroup {
  query?: string;
  color?: ObsidianColorRgb;
}

interface ObsidianGraphJson {
  colorGroups?: ObsidianColorGroup[];
}

export class IndexService {
  private static instance: IndexService | null = null;
  private store: relationalStore.RdbStore | null = null;
  private ready: boolean = false;
  private vault: VaultManager;

  constructor(vault: VaultManager) {
    this.vault = vault;
  }

  public static activate(index: IndexService): void {
    const previous = IndexService.instance;
    IndexService.instance = index;
    if (previous) {
      void previous.close();
    }
  }

  public async close(): Promise<void> {
    const db = this.store;
    this.store = null;
    if (db) {
      await db.close();
    }
  }

  public static getInstance(): IndexService {
    if (!IndexService.instance) {
      throw new Error('索引尚未就绪');
    }
    return IndexService.instance;
  }

  public async init(context: common.UIAbilityContext, dbName: string): Promise<void> {
    if (this.ready && this.store) {
      return;
    }
    const config: relationalStore.StoreConfig = {
      name: dbName,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    this.store = await relationalStore.getRdbStore(context, config);
    await this.store.executeSql(
      'CREATE TABLE IF NOT EXISTS notes (' +
      'path TEXT PRIMARY KEY, ' +
      'title TEXT NOT NULL, ' +
      'folder TEXT NOT NULL, ' +
      'headings TEXT NOT NULL, ' +
      'content TEXT NOT NULL, ' +
      'mtime INTEGER NOT NULL)'
    );
    await this.store.executeSql(
      'CREATE TABLE IF NOT EXISTS links (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
      'source_path TEXT NOT NULL, ' +
      'target_path TEXT NOT NULL, ' +
      'raw_link TEXT NOT NULL, ' +
      'link_type TEXT NOT NULL, ' +
      'context_snippet TEXT NOT NULL)'
    );
    await this.store.executeSql(
      'CREATE INDEX IF NOT EXISTS idx_links_source ON links(source_path)'
    );
    await this.store.executeSql(
      'CREATE INDEX IF NOT EXISTS idx_links_target ON links(target_path)'
    );
    this.ready = true;
    await this.rebuildAll();
  }

  public async rebuildAll(): Promise<void> {
    if (!this.store) {
      return;
    }
    const vault = this.vault;
    const mdPaths = vault.listMarkdownFiles();

    await this.store.executeSql('DELETE FROM notes');
    await this.store.executeSql('DELETE FROM links');

    for (let i = 0; i < mdPaths.length; i++) {
      const notePath = mdPaths[i];
      await this.indexSingleNoteInternal(notePath, mdPaths);
    }
  }

  public async indexNote(notePath: string): Promise<void> {
    if (!this.store) {
      return;
    }
    const vault = this.vault;
    const allMd = vault.listMarkdownFiles();
    await this.removeNoteFromIndex(notePath);
    if (vault.exists(notePath)) {
      await this.indexSingleNoteInternal(notePath, allMd);
    }
  }

  public async removeNoteFromIndex(notePath: string): Promise<void> {
    if (!this.store) {
      return;
    }
    const predNotes = new relationalStore.RdbPredicates('notes');
    predNotes.equalTo('path', notePath);
    await this.store.delete(predNotes);

    const predLinks = new relationalStore.RdbPredicates('links');
    predLinks.equalTo('source_path', notePath);
    await this.store.delete(predLinks);
  }

  private async indexSingleNoteInternal(notePath: string, allMdPaths: string[]): Promise<void> {
    if (!this.store) {
      return;
    }
    const vault = this.vault;
    let content = '';
    try {
      content = vault.readText(notePath);
    } catch {
      return;
    }

    const title = PathUtils.stem(notePath);
    const folder = PathUtils.topFolder(notePath);
    const headings = LinkParser.extractHeadings(content).join('\n');
    const mtime = vault.getFileMtime(notePath);

    const noteBucket: relationalStore.ValuesBucket = {
      'path': notePath,
      'title': title,
      'folder': folder,
      'headings': headings,
      'content': content,
      'mtime': mtime
    };
    await this.store.insert('notes', noteBucket);

    const parsedLinks = LinkParser.extractLinks(content, notePath);
    for (let i = 0; i < parsedLinks.length; i++) {
      const link = parsedLinks[i];
      const resolved = LinkParser.resolveTargetNote(link.target, notePath, allMdPaths);
      if (resolved && resolved !== notePath) {
        const linkBucket: relationalStore.ValuesBucket = {
          'source_path': notePath,
          'target_path': resolved,
          'raw_link': link.rawLink,
          'link_type': link.linkType,
          'context_snippet': link.contextSnippet
        };
        await this.store.insert('links', linkBucket);
      }
    }
  }

  public async searchNotes(query: string, limit: number = 60): Promise<SearchHit[]> {
    const trimmed = query.trim();
    if (!trimmed || !this.store) {
      return [];
    }
    const likePattern = `%${trimmed}%`;
    const sql =
      'SELECT path, title, folder, headings, content FROM notes ' +
      'WHERE title LIKE ? OR headings LIKE ? OR content LIKE ? ' +
      'ORDER BY CASE WHEN title LIKE ? THEN 0 WHEN headings LIKE ? THEN 1 ELSE 2 END, title ASC ' +
      'LIMIT ?';

    const rs = await this.store.querySql(sql, [
      likePattern,
      likePattern,
      likePattern,
      likePattern,
      likePattern,
      limit
    ]);

    const hits: SearchHit[] = [];
    const lowerQ = trimmed.toLowerCase();
    try {
      while (rs.goToNextRow()) {
        const path = rs.getString(0);
        const title = rs.getString(1);
        const folder = rs.getString(2);
        const headings = rs.getString(3);
        const content = rs.getString(4);

        let matchArea: 'title' | 'heading' | 'content' = 'content';
        let snippet = '';

        if (title.toLowerCase().includes(lowerQ)) {
          matchArea = 'title';
          snippet = folder ? `${folder} / ${title}` : title;
        } else if (headings.toLowerCase().includes(lowerQ)) {
          matchArea = 'heading';
          const hLines = headings.split('\n');
          const matchedLine = hLines.find((h: string) => h.toLowerCase().includes(lowerQ));
          snippet = matchedLine ? `# ${matchedLine}` : title;
        } else {
          matchArea = 'content';
          snippet = this.extractContextSnippet(content, trimmed);
        }

        hits.push({ path, title, folder, matchArea, snippet });
      }
    } finally {
      rs.close();
    }
    return hits;
  }

  public async getBacklinks(notePath: string): Promise<LinkEdgeRecord[]> {
    if (!this.store) {
      return [];
    }
    const rs = await this.store.querySql(
      'SELECT source_path, target_path, raw_link, link_type, context_snippet FROM links WHERE target_path = ?',
      [notePath]
    );
    return this.readLinkRows(rs);
  }

  public async getOutlinks(notePath: string): Promise<LinkEdgeRecord[]> {
    if (!this.store) {
      return [];
    }
    const rs = await this.store.querySql(
      'SELECT source_path, target_path, raw_link, link_type, context_snippet FROM links WHERE source_path = ?',
      [notePath]
    );
    return this.readLinkRows(rs);
  }

  public async buildGraphData(): Promise<GraphDataResult> {
    const nodes: GraphNodeData[] = [];
    const edges: GraphEdgeData[] = [];
    if (!this.store) {
      return { nodes, edges };
    }

    const colorRules = this.loadOptionalColorRules();

    const noteRs = await this.store.querySql('SELECT path, title, folder FROM notes', []);
    try {
      while (noteRs.goToNextRow()) {
        const path = noteRs.getString(0);
        const title = noteRs.getString(1);
        const folder = noteRs.getString(2);
        nodes.push({
          id: path,
          label: title,
          folder,
          color: this.resolveNodeColor(path, colorRules)
        });
      }
    } finally {
      noteRs.close();
    }

    const edgeSet = new Set<string>();
    const linkRs = await this.store.querySql('SELECT source_path, target_path FROM links', []);
    try {
      while (linkRs.goToNextRow()) {
        const s = linkRs.getString(0);
        const t = linkRs.getString(1);
        const key = s < t ? `${s}|${t}` : `${t}|${s}`;
        if (!edgeSet.has(key)) {
          edgeSet.add(key);
          edges.push({ source: s, target: t });
        }
      }
    } finally {
      linkRs.close();
    }

    return { nodes, edges };
  }

  private readLinkRows(rs: relationalStore.ResultSet): LinkEdgeRecord[] {
    const out: LinkEdgeRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        out.push({
          sourcePath: rs.getString(0),
          targetPath: rs.getString(1),
          rawLink: rs.getString(2),
          linkType: rs.getString(3),
          contextSnippet: rs.getString(4)
        });
      }
    } finally {
      rs.close();
    }
    return out;
  }

  private extractContextSnippet(content: string, query: string): string {
    const idx = content.toLowerCase().indexOf(query.toLowerCase());
    if (idx === -1) {
      return content.slice(0, 90).replace(/\s+/g, ' ');
    }
    const start = Math.max(0, idx - 32);
    const end = Math.min(content.length, idx + query.length + 58);
    const prefix = start > 0 ? '...' : '';
    const suffix = end < content.length ? '...' : '';
    return `${prefix}${content.slice(start, end).replace(/\s+/g, ' ')}${suffix}`;
  }

  private loadOptionalColorRules(): GraphColorRule[] {
    const rules: GraphColorRule[] = [];
    const vault = this.vault;
    if (!vault.exists('.obsidian/graph.json')) {
      return rules;
    }
    try {
      const raw = vault.readText('.obsidian/graph.json');
      const parsed = JSON.parse(raw) as ObsidianGraphJson;
      const groups = parsed.colorGroups ?? [];
      for (let i = 0; i < groups.length; i++) {
        const g = groups[i];
        const q = (g.query ?? '').trim();
        const rgb = g.color?.rgb;
        if (q.startsWith('path:') && typeof rgb === 'number') {
          const prefix = q.slice(5).trim();
          const hex = `#${(rgb & 0xffffff).toString(16).padStart(6, '0')}`;
          if (prefix) {
            rules.push({ pathPrefix: prefix, hexColor: hex });
          }
        }
      }
    } catch {
      // Optional file: ignore parse error
    }
    return rules;
  }

  private resolveNodeColor(notePath: string, rules: GraphColorRule[]): string {
    for (let i = 0; i < rules.length; i++) {
      if (notePath.includes(rules[i].pathPrefix)) {
        return rules[i].hexColor;
      }
    }
    return '';
  }
}
