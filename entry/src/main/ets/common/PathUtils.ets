export class PathUtils {
  public static normalize(rawPath: string): string {
    const cleaned = rawPath.replace(/\\/g, '/').trim();
    const parts = cleaned.split('/');
    const stack: string[] = [];
    for (let i = 0; i < parts.length; i++) {
      const seg = parts[i];
      if (!seg || seg === '.') {
        continue;
      }
      if (seg === '..') {
        if (stack.length > 0) {
          stack.pop();
        }
      } else {
        stack.push(seg);
      }
    }
    return stack.join('/');
  }

  public static resolveRelative(baseNotePath: string, relativePath: string): string {
    let decoded = relativePath.trim();
    try {
      decoded = decodeURIComponent(decoded);
    } catch {
      // Keep original string if URI decoding fails
    }
    decoded = decoded.replace(/\\/g, '/');
    if (decoded.startsWith('/')) {
      return PathUtils.normalize(decoded.slice(1));
    }
    const baseDir = PathUtils.dirname(baseNotePath);
    if (!baseDir) {
      return PathUtils.normalize(decoded);
    }
    return PathUtils.normalize(`${baseDir}/${decoded}`);
  }

  public static dirname(filePath: string): string {
    const norm = PathUtils.normalize(filePath);
    const idx = norm.lastIndexOf('/');
    return idx === -1 ? '' : norm.slice(0, idx);
  }

  public static basename(filePath: string): string {
    const norm = PathUtils.normalize(filePath);
    const idx = norm.lastIndexOf('/');
    return idx === -1 ? norm : norm.slice(idx + 1);
  }

  public static stem(filePath: string): string {
    const base = PathUtils.basename(filePath);
    const dot = base.lastIndexOf('.');
    return dot <= 0 ? base : base.slice(0, dot);
  }

  public static extension(filePath: string): string {
    const base = PathUtils.basename(filePath);
    const dot = base.lastIndexOf('.');
    return dot <= 0 ? '' : base.slice(dot).toLowerCase();
  }

  public static topFolder(filePath: string): string {
    const norm = PathUtils.normalize(filePath);
    const idx = norm.indexOf('/');
    return idx === -1 ? '' : norm.slice(0, idx);
  }

  public static isSafeRelativePath(relPath: string): boolean {
    if (!relPath || relPath.startsWith('/') || relPath.includes('\0')) {
      return false;
    }
    const parts = relPath.replace(/\\/g, '/').split('/');
    for (let i = 0; i < parts.length; i++) {
      if (parts[i] === '..') {
        return false;
      }
    }
    return true;
  }

  public static isMarkdownFile(filePath: string): boolean {
    return PathUtils.extension(filePath) === '.md';
  }

  public static isImageFile(filePath: string): boolean {
    const ext = PathUtils.extension(filePath);
    return ext === '.png' || ext === '.jpg' || ext === '.jpeg' ||
      ext === '.gif' || ext === '.webp' || ext === '.svg' || ext === '.bmp';
  }

  public static getMimeType(filePath: string): string {
    const ext = PathUtils.extension(filePath);
    switch (ext) {
      case '.html':
        return 'text/html';
      case '.js':
      case '.mjs':
        return 'application/javascript';
      case '.css':
        return 'text/css';
      case '.json':
        return 'application/json';
      case '.svg':
        return 'image/svg+xml';
      case '.png':
        return 'image/png';
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.gif':
        return 'image/gif';
      case '.webp':
        return 'image/webp';
      case '.woff2':
        return 'font/woff2';
      case '.woff':
        return 'font/woff';
      case '.ttf':
        return 'font/ttf';
      default:
        return 'application/octet-stream';
    }
  }

  public static buildConflictCopyPath(originalPath: string, timestamp: Date): string {
    const dir = PathUtils.dirname(originalPath);
    const name = PathUtils.stem(originalPath);
    const ext = PathUtils.extension(originalPath) || '.md';
    const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    const stamp = `${timestamp.getFullYear()}${pad(timestamp.getMonth() + 1)}${pad(timestamp.getDate())}-${pad(timestamp.getHours())}${pad(timestamp.getMinutes())}`;
    const fileName = `${name}.conflict-${stamp}${ext}`;
    return dir ? `${dir}/${fileName}` : fileName;
  }
}
