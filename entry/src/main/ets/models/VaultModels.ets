export interface FileTreeNode {
  name: string;
  path: string;
  isDirectory: boolean;
  isDirty: boolean;
  children: FileTreeNode[];
}

export interface TocItem {
  id: string;
  level: number;
  text: string;
}

export interface ParsedLink {
  rawLink: string;
  target: string;
  heading: string;
  alias: string;
  linkType: 'wikilink' | 'mdlink';
  contextSnippet: string;
}

export interface NoteIndexRecord {
  path: string;
  title: string;
  folder: string;
  headings: string;
  content: string;
  mtime: number;
}

export interface LinkEdgeRecord {
  sourcePath: string;
  targetPath: string;
  rawLink: string;
  linkType: string;
  contextSnippet: string;
}

export type SearchMatchArea = 'title' | 'heading' | 'content';

export interface SearchHit {
  path: string;
  title: string;
  folder: string;
  matchArea: SearchMatchArea;
  snippet: string;
}

export interface GraphNodeData {
  id: string;
  label: string;
  folder: string;
  color: string;
}

export interface GraphEdgeData {
  source: string;
  target: string;
}

export interface GraphDataResult {
  nodes: GraphNodeData[];
  edges: GraphEdgeData[];
}

export interface GraphColorRule {
  pathPrefix: string;
  hexColor: string;
}

export interface UnusedAttachment {
  path: string;
  sizeBytes: number;
}
