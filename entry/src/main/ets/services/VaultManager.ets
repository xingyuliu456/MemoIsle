import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppConstants, StorageKeys } from '../common/Constants';
import { PathUtils } from '../common/PathUtils';
import { FileTreeNode, UnusedAttachment } from '../models/VaultModels';
import { LinkParser } from './LinkParser';

export interface VaultStats {
  fileCount: number;
  folderCount: number;
}

export class VaultManager {
  private static instance: VaultManager | null = null;
  private filesDir: string = '';
  private vaultRoot: string = '';
  private textEncoder: util.TextEncoder = new util.TextEncoder();
  private textDecoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });

  public static getInstance(): VaultManager {
    if (!VaultManager.instance) {
      VaultManager.instance = new VaultManager();
    }
    return VaultManager.instance;
  }

  public static activate(vault: VaultManager): void {
    VaultManager.instance = vault;
  }

  public init(context: common.UIAbilityContext, root: string, welcome: boolean): void {
    this.filesDir = context.filesDir;
    this.vaultRoot = root;
    if (!fileIo.accessSync(root)) {
      fileIo.mkdirSync(root, true);
    }
    if (welcome) {
      this.seedWelcomeNoteIfEmpty();
    }
  }

  public getFilesDir(): string {
    return this.filesDir;
  }

  public getVaultRoot(): string {
    return this.vaultRoot;
  }

  public toAbsolutePath(relPath: string): string {
    const norm = PathUtils.normalize(relPath);
    if (!PathUtils.isSafeRelativePath(norm)) {
      throw new Error(`Unsafe vault path: ${relPath}`);
    }
    return `${this.vaultRoot}/${norm}`;
  }

  public ensureDir(absDir: string): void {
    if (!absDir) {
      return;
    }
    try {
      if (!fileIo.accessSync(absDir)) {
        fileIo.mkdirSync(absDir, true);
      }
    } catch {
      try {
        fileIo.mkdirSync(absDir, true);
      } catch {
        // Directory may already exist
      }
    }
  }

  public exists(relPath: string): boolean {
    try {
      return fileIo.accessSync(this.toAbsolutePath(relPath));
    } catch {
      return false;
    }
  }

  public readText(relPath: string): string {
    const buffer = this.readBinary(relPath);
    return this.textDecoder.decodeToString(new Uint8Array(buffer));
  }

  public readBinary(relPath: string): ArrayBuffer {
    const absPath = this.toAbsolutePath(relPath);
    const stat = fileIo.statSync(absPath);
    const buf = new ArrayBuffer(stat.size);
    if (stat.size === 0) {
      return buf;
    }
    const file = fileIo.openSync(absPath, fileIo.OpenMode.READ_ONLY);
    try {
      fileIo.readSync(file.fd, buf);
    } finally {
      fileIo.closeSync(file);
    }
    return buf;
  }

  public writeText(relPath: string, content: string): void {
    const encoded = this.textEncoder.encodeInto(content);
    this.writeBinary(relPath, encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength));
  }

  public writeBinary(relPath: string, data: ArrayBuffer): void {
    const norm = PathUtils.normalize(relPath);
    const parentRel = PathUtils.dirname(norm);
    if (parentRel) {
      this.ensureDir(this.toAbsolutePath(parentRel));
    }
    const absPath = this.toAbsolutePath(norm);
    const file = fileIo.openSync(
      absPath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    try {
      if (data.byteLength > 0) {
        fileIo.writeSync(file.fd, data);
      }
    } finally {
      fileIo.closeSync(file);
    }
    this.bumpVaultVersion();
  }

  public createFolder(relPath: string): void {
    const absPath = this.toAbsolutePath(relPath);
    this.ensureDir(absPath);
    this.bumpVaultVersion();
  }

  public renamePath(oldRelPath: string, newRelPath: string): void {
    const oldAbs = this.toAbsolutePath(oldRelPath);
    const newAbs = this.toAbsolutePath(newRelPath);
    const parentRel = PathUtils.dirname(newRelPath);
    if (parentRel) {
      this.ensureDir(this.toAbsolutePath(parentRel));
    }
    fileIo.renameSync(oldAbs, newAbs);
    this.bumpVaultVersion();
  }

  public listFilesUnder(relDir: string): string[] {
    const norm = PathUtils.normalize(relDir);
    if (!norm || !this.exists(norm)) {
      return [];
    }
    const abs = this.toAbsolutePath(norm);
    const out: string[] = [];
    try {
      const stat = fileIo.statSync(abs);
      if (stat.isDirectory()) {
        this.walkFiles(abs, norm, true, out);
      } else {
        out.push(norm);
      }
    } catch {
      // Ignore unreadable path
    }
    return out;
  }

  public deletePath(relPath: string): void {
    const absPath = this.toAbsolutePath(relPath);
    if (!this.exists(relPath)) {
      return;
    }
    const stat = fileIo.statSync(absPath);
    if (stat.isDirectory()) {
      this.deleteDirRecursive(absPath);
    } else {
      fileIo.unlinkSync(absPath);
    }
    this.bumpVaultVersion();
  }

  private deleteDirRecursive(absDir: string): void {
    let entries: string[] = [];
    try {
      entries = fileIo.listFileSync(absDir);
    } catch {
      entries = [];
    }
    for (let i = 0; i < entries.length; i++) {
      const childAbs = `${absDir}/${entries[i]}`;
      try {
        const stat = fileIo.statSync(childAbs);
        if (stat.isDirectory()) {
          this.deleteDirRecursive(childAbs);
        } else {
          fileIo.unlinkSync(childAbs);
        }
      } catch {
        // Ignore already-removed entries
      }
    }
    try {
      fileIo.rmdirSync(absDir);
    } catch {
      // Ignore if already removed
    }
  }

  public pruneEmptyDirs(): number {
    const removed = this.pruneEmptyDirsInternal(this.vaultRoot, true);
    if (removed > 0) {
      this.bumpVaultVersion();
    }
    return removed;
  }

  private pruneEmptyDirsInternal(absDir: string, isRoot: boolean): number {
    let entries: string[] = [];
    try {
      entries = fileIo.listFileSync(absDir);
    } catch {
      return 0;
    }
    let removed = 0;
    let remainingCount = 0;

    for (let i = 0; i < entries.length; i++) {
      const name = entries[i];
      if (name.startsWith('.')) {
        remainingCount++;
        continue;
      }
      const childAbs = `${absDir}/${name}`;
      try {
        const stat = fileIo.statSync(childAbs);
        if (stat.isDirectory()) {
          removed += this.pruneEmptyDirsInternal(childAbs, false);
          if (fileIo.accessSync(childAbs)) {
            remainingCount++;
          }
        } else {
          remainingCount++;
        }
      } catch {
        // Skip broken entry
      }
    }

    if (!isRoot && remainingCount === 0) {
      try {
        fileIo.rmdirSync(absDir);
        removed++;
      } catch {
        // Ignore
      }
    }
    return removed;
  }

  public countTreeStats(nodes: FileTreeNode[]): VaultStats {
    let fileCount = 0;
    let folderCount = 0;
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i];
      if (n.isDirectory) {
        folderCount++;
        const sub = this.countTreeStats(n.children);
        fileCount += sub.fileCount;
        folderCount += sub.folderCount;
      } else {
        fileCount++;
      }
    }
    return { fileCount, folderCount };
  }

  public getFileMtime(relPath: string): number {
    try {
      const stat = fileIo.statSync(this.toAbsolutePath(relPath));
      return stat.mtime;
    } catch {
      return 0;
    }
  }

  public computeContentHash(data: ArrayBuffer): string {
    const bytes = new Uint8Array(data);
    let h1 = 0x811c9dc5;
    let h2 = 0x01000193;
    for (let i = 0; i < bytes.length; i++) {
      h1 ^= bytes[i];
      h1 = Math.imul(h1, 0x01000193) >>> 0;
      h2 ^= bytes[i];
      h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
    }
    return `${h1.toString(16).padStart(8, '0')}${h2.toString(16).padStart(8, '0')}-${bytes.length}`;
  }

  public computeTextHash(text: string): string {
    const encoded = this.textEncoder.encodeInto(text);
    const buf = encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength);
    return this.computeContentHash(buf);
  }

  public listAllFiles(includeHidden: boolean = false): string[] {
    const result: string[] = [];
    this.walkFiles(this.vaultRoot, '', includeHidden, result);
    result.sort();
    return result;
  }

  public listMarkdownFiles(): string[] {
    return this.listAllFiles(false).filter((p: string) => PathUtils.isMarkdownFile(p));
  }

  public buildFileTree(dirtyPaths: Set<string>, showHidden: boolean = false): FileTreeNode[] {
    return this.scanDirTree(this.vaultRoot, '', dirtyPaths, showHidden);
  }

  public findUnusedAttachments(): UnusedAttachment[] {
    const allFiles = this.listAllFiles(false);
    const mdFiles = allFiles.filter((p: string) => PathUtils.isMarkdownFile(p));
    const imageFiles = allFiles.filter((p: string) => PathUtils.isImageFile(p));

    const referenced = new Set<string>();
    for (let i = 0; i < mdFiles.length; i++) {
      const mdPath = mdFiles[i];
      try {
        const text = this.readText(mdPath);
        const refs = LinkParser.extractAttachmentRefs(text, mdPath);
        for (let j = 0; j < refs.length; j++) {
          referenced.add(refs[j]);
        }
      } catch {
        // Ignore unreadable note
      }
    }

    const unused: UnusedAttachment[] = [];
    for (let i = 0; i < imageFiles.length; i++) {
      const imgPath = imageFiles[i];
      if (!referenced.has(imgPath)) {
        let sizeBytes = 0;
        try {
          sizeBytes = fileIo.statSync(this.toAbsolutePath(imgPath)).size;
        } catch {
          sizeBytes = 0;
        }
        unused.push({ path: imgPath, sizeBytes });
      }
    }
    return unused;
  }

  public bumpVaultVersion(): void {
    const prev = AppStorage.get<number>(StorageKeys.VAULT_VERSION) ?? 0;
    AppStorage.setOrCreate<number>(StorageKeys.VAULT_VERSION, prev + 1);
  }

  private walkFiles(absDir: string, relPrefix: string, includeHidden: boolean, out: string[]): void {
    let entries: string[] = [];
    try {
      entries = fileIo.listFileSync(absDir);
    } catch {
      return;
    }
    for (let i = 0; i < entries.length; i++) {
      const name = entries[i];
      if (!includeHidden && name.startsWith('.')) {
        continue;
      }
      const childAbs = `${absDir}/${name}`;
      const childRel = relPrefix ? `${relPrefix}/${name}` : name;
      try {
        const stat = fileIo.statSync(childAbs);
        if (stat.isDirectory()) {
          this.walkFiles(childAbs, childRel, includeHidden, out);
        } else {
          out.push(childRel);
        }
      } catch {
        // Skip broken entry
      }
    }
  }

  private scanDirTree(
    absDir: string,
    relPrefix: string,
    dirtyPaths: Set<string>,
    showHidden: boolean
  ): FileTreeNode[] {
    let entries: string[] = [];
    try {
      entries = fileIo.listFileSync(absDir);
    } catch {
      return [];
    }

    const dirs: FileTreeNode[] = [];
    const files: FileTreeNode[] = [];

    for (let i = 0; i < entries.length; i++) {
      const name = entries[i];
      if (!showHidden && (name.startsWith('.') || name === 'assets')) {
        continue;
      }
      const childAbs = `${absDir}/${name}`;
      const childRel = relPrefix ? `${relPrefix}/${name}` : name;
      try {
        const stat = fileIo.statSync(childAbs);
        if (stat.isDirectory()) {
          const children = this.scanDirTree(childAbs, childRel, dirtyPaths, showHidden);
          const hasDirtyChild = children.some((c: FileTreeNode) => c.isDirty);
          dirs.push({
            name,
            path: childRel,
            isDirectory: true,
            isDirty: hasDirtyChild,
            children
          });
        } else if (PathUtils.isMarkdownFile(name)) {
          files.push({
            name: PathUtils.stem(name),
            path: childRel,
            isDirectory: false,
            isDirty: dirtyPaths.has(childRel),
            children: []
          });
        }
      } catch {
        // Skip entry
      }
    }

    dirs.sort((a: FileTreeNode, b: FileTreeNode) => a.name.localeCompare(b.name, 'zh-CN'));
    files.sort((a: FileTreeNode, b: FileTreeNode) => a.name.localeCompare(b.name, 'zh-CN'));
    return dirs.concat(files);
  }

  public getDefaultWelcomeContent(legacy: boolean = false): string {
    return [
      '# 欢迎来到知屿（MemoIsle）',
      '',
      '> [!tip] 开始使用你的纯血鸿蒙知识库',
      legacy ? '> 点击右上角 **设置 → Gitee 同步配置**，填入你的 Gitee 仓库地址与私人令牌，即可一键拉取全部笔记。' :
        '> 点击右上角 **Git 同步配置** 连接远端。点击文件树下方的仓库名，可新建或切换知识库。',
      '',
      '## 核心特性预览',
      '- **默认阅读模式**：浏览笔记时不触发意外修改，远离双端同步冲突。',
      '- **完整语法渲染**：支持行内公式 $E = mc^2$、块级公式、表格、Callout 与 Mermaid 图表。',
      '',
      '$$',
      'P(A|B) = \\frac{P(B|A)P(A)}{P(B)}',
      '$$',
      '',
      '```mermaid',
      'flowchart LR',
      '  PC[电脑端 Obsidian] -->|Gitee| Cloud[(Gitee 仓库)]',
      '  Cloud -->|API 增量同步| Phone[知屿 HarmonyOS]',
      '```',
      '',
      '点击右上角 **编辑** 可切换源码编辑并体验底部快捷工具栏。'
    ].join('\n');
  }

  public isUnmodifiedWelcomeNote(): boolean {
    if (!this.exists(AppConstants.WELCOME_NOTE_PATH)) {
      return false;
    }
    try {
      const body = this.readText(AppConstants.WELCOME_NOTE_PATH);
      return body === this.getDefaultWelcomeContent() || body === this.getDefaultWelcomeContent(true);
    } catch {
      return false;
    }
  }

  private seedWelcomeNoteIfEmpty(): void {
    const existing = this.listMarkdownFiles();
    if (existing.length > 0) {
      return;
    }
    this.writeText(AppConstants.WELCOME_NOTE_PATH, this.getDefaultWelcomeContent());
  }
}
