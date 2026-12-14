import type MarkdownIt from 'markdown-it';

export const VAULT_VIRTUAL_ORIGIN = 'https://vault.memoisle.local/';

const IMAGE_EXTS = new Set(['.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg', '.bmp', '.avif']);

export function isImagePath(p: string): boolean {
  const clean = p.split('#')[0].split('?')[0].toLowerCase();
  const dot = clean.lastIndexOf('.');
  if (dot === -1) return false;
  return IMAGE_EXTS.has(clean.slice(dot));
}

export function normalizeVaultPath(baseNotePath: string, relativePath: string): string {
  let decoded = relativePath.trim();
  try {
    decoded = decodeURIComponent(decoded);
  } catch {
    // keep original if malformed percent-encoding
  }
  decoded = decoded.replace(/\\/g, '/');

  const isRooted = decoded.startsWith('/');
  const baseDirParts = isRooted
    ? []
    : baseNotePath
        .replace(/\\/g, '/')
        .split('/')
        .slice(0, -1)
        .filter(Boolean);

  const relParts = decoded.split('/').filter((seg) => seg.length > 0 && seg !== '.');
  const stack = [...baseDirParts];
  for (const part of relParts) {
    if (part === '..') {
      if (stack.length > 0) stack.pop();
    } else {
      stack.push(part);
    }
  }
  return stack.join('/');
}

export function toVaultAssetUrl(baseNotePath: string, src: string): string {
  if (/^(https?:|data:|blob:|mailto:)/i.test(src)) {
    return src;
  }
  const resolved = normalizeVaultPath(baseNotePath, src);
  const encodedPath = resolved
    .split('/')
    .map((seg) => encodeURIComponent(seg))
    .join('/');
  return `${VAULT_VIRTUAL_ORIGIN}${encodedPath}`;
}

export interface WikilinkEnv {
  notePath?: string;
  embed?: (path: string, heading: string, label: string, wiki: boolean) => string;
}

export function wikilinkPlugin(md: MarkdownIt): void {
  // Parse ![[embed]] and [[target#heading|alias]]
  md.inline.ruler.before('emphasis', 'memoisle_wikilink', (state, silent) => {
    const start = state.pos;
    const src = state.src;
    const isEmbed = src.startsWith('![[', start);
    if (!isEmbed && !src.startsWith('[[', start)) {
      return false;
    }

    const openLen = isEmbed ? 3 : 2;
    const closeIdx = src.indexOf(']]', start + openLen);
    if (closeIdx === -1) return false;

    const inner = src.slice(start + openLen, closeIdx).trim();
    if (!inner || inner.includes('\n')) return false;

    if (!silent) {
      const pipeIdx = inner.indexOf('|');
      const rawTarget = (pipeIdx === -1 ? inner : inner.slice(0, pipeIdx)).trim();
      const alias = (pipeIdx === -1 ? '' : inner.slice(pipeIdx + 1)).trim();

      const hashIdx = rawTarget.indexOf('#');
      const target = (hashIdx === -1 ? rawTarget : rawTarget.slice(0, hashIdx)).trim();
      const heading = (hashIdx === -1 ? '' : rawTarget.slice(hashIdx + 1)).trim();

      if (isEmbed && isImagePath(target)) {
        const token = state.push('memoisle_wiki_image', 'img', 0);
        token.meta = { target, alt: alias || target };
      } else if (isEmbed && target && !/\.(pdf|mp[34]|wav)$/i.test(target)) {
        const token = state.push('memoisle_embed', '', 0);
        token.meta = { target, heading, alias };
      } else {
        const token = state.push('memoisle_wikilink', 'a', 0);
        token.meta = {
          target,
          heading,
          label: alias || (heading ? `${target || '本页'} › ${heading}` : target)
        };
      }
    }

    state.pos = closeIdx + 2;
    return true;
  });

  md.renderer.rules.memoisle_embed = (tokens, idx, _opts, env: WikilinkEnv) => {
    const { target, heading, alias } = tokens[idx].meta;
    return env.embed?.(target, heading, alias, true) ?? md.utils.escapeHtml(target);
  };

  md.renderer.rules.memoisle_wiki_image = (tokens, idx, _options, env: WikilinkEnv) => {
    const { target, alt } = tokens[idx].meta as { target: string; alt: string };
    const notePath = env?.notePath ?? '';
    const url = toVaultAssetUrl(notePath, target);
    return `<img src="${md.utils.escapeHtml(url)}" alt="${md.utils.escapeHtml(alt)}" loading="lazy" />`;
  };

  md.renderer.rules.memoisle_wikilink = (tokens, idx) => {
    const { target, heading, label } = tokens[idx].meta as {
      target: string;
      heading: string;
      label: string;
    };
    return `<a href="#" class="mi-wikilink" data-link-type="wikilink" data-target="${md.utils.escapeHtml(
      target
    )}" data-heading="${md.utils.escapeHtml(heading)}">${md.utils.escapeHtml(label)}</a>`;
  };

  // Rewrite standard Markdown image URLs to virtual vault origin
  const defaultImgRule =
    md.renderer.rules.image ||
    ((tokens, idx, options, _env, self) => self.renderToken(tokens, idx, options));

  md.renderer.rules.image = (tokens, idx, options, env: WikilinkEnv, self) => {
    const token = tokens[idx];
    const srcIdx = token.attrIndex('src');
    if (srcIdx >= 0 && token.attrs) {
      const origSrc = token.attrs[srcIdx][1];
      const [path, fragment = ''] = origSrc.split('#');
      if (env.embed && /\.md$/i.test(path) && !/^(?:[a-z][\w+.-]*:|\/\/)/i.test(path)) {
        let heading = fragment;
        try { heading = decodeURIComponent(fragment); } catch { /* keep malformed text */ }
        return env.embed(normalizeVaultPath(env.notePath ?? '', path), heading, token.content, false);
      }
      token.attrs[srcIdx][1] = toVaultAssetUrl(env?.notePath ?? '', origSrc);
    }
    token.attrSet('loading', 'lazy');
    return defaultImgRule(tokens, idx, options, env, self);
  };

  // Annotate relative .md links so click handler intercepts them natively
  const defaultLinkOpen =
    md.renderer.rules.link_open ||
    ((tokens, idx, options, _env, self) => self.renderToken(tokens, idx, options));

  md.renderer.rules.link_open = (tokens, idx, options, env: WikilinkEnv, self) => {
    const token = tokens[idx];
    const hrefIdx = token.attrIndex('href');
    if (hrefIdx >= 0 && token.attrs) {
      const href = token.attrs[hrefIdx][1];
      if (href && !/^(https?:|mailto:|tel:|#)/i.test(href)) {
        const [rawPath, rawHash] = href.split('#');
        if (rawPath.toLowerCase().endsWith('.md') || !rawPath.includes('.')) {
          const resolved = normalizeVaultPath(env?.notePath ?? '', rawPath);
          token.attrSet('data-link-type', 'mdlink');
          token.attrSet('data-target', resolved);
          if (rawHash) token.attrSet('data-heading', decodeURIComponent(rawHash));
          token.attrs[hrefIdx][1] = '#';
        }
      }
    }
    return defaultLinkOpen(tokens, idx, options, env, self);
  };
}
