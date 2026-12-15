import { DISPLAY_KEY, DisplayPrefs, DARK_ACCENTS, LIGHT_ACCENTS } from '../common/DisplayPrefs';
import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { promptAction } from '@kit.ArkUI';
import { AppConstants } from '../common/Constants';
import { PathUtils } from '../common/PathUtils';
import { TocItem } from '../models/VaultModels';
import { collectEmbeds, EmbeddedNote } from '../services/NoteEmbeds';
import { VaultManager } from '../services/VaultManager';

export interface WebLinkClickPayload {
  type: string;
  target: string;
  heading: string;
}

interface WebRenderMessage extends WebTypography {
  markdown: string;
  embeds: EmbeddedNote[];
  notePath: string;
  theme: string;
  scrollToHeading: string;
}

interface WebTypography {
  bodyFont: string;
  bodySize: number;
  accent: string;
}

class ReaderBridgeProxy {
  editCallback: (text: string) => void = () => {};

  public onEdit(text: string): void {
    if (typeof text === 'string') this.editCallback(text);
  }

  private onLinkCb: (payload: WebLinkClickPayload) => void;
  private onTocCb: (toc: TocItem[]) => void;
  private onSwipeBlockedCb: (blocked: boolean) => void;
  private onReadyCb: () => void;
  private externalLink: (url: string) => void;
  private onDoneCb: (path: string) => void;

  constructor(
    onLinkCb: (payload: WebLinkClickPayload) => void,
    onTocCb: (toc: TocItem[]) => void,
    onSwipeBlockedCb: (blocked: boolean) => void,
    onReadyCb: () => void,
    externalLink: (url: string) => void,
    onDoneCb: (path: string) => void
  ) {
    this.onLinkCb = onLinkCb;
    this.onTocCb = onTocCb;
    this.onSwipeBlockedCb = onSwipeBlockedCb;
    this.onReadyCb = onReadyCb;
    this.externalLink = externalLink;
    this.onDoneCb = onDoneCb;
  }

  public onLinkClick(payloadJson: string): void {
    try {
      const parsed = JSON.parse(payloadJson) as WebLinkClickPayload;
      this.onLinkCb(parsed);
    } catch {
      // ignore malformed payload
    }
  }

  public onTocReady(tocJson: string): void {
    try {
      const parsed = JSON.parse(tocJson) as TocItem[];
      this.onTocCb(parsed);
    } catch {
      this.onTocCb([]);
    }
  }

  public onRenderDone(notePath: string): void {
    this.onDoneCb(notePath);
  }

  public onExternalLink(url: string): void {
    if (typeof url === 'string' && /^https?:\/\/[^\/?#\s@\\]+(?:[\/?#][^\s\\]*)?$/i.test(url) &&
      !url.startsWith(AppConstants.APP_ORIGIN) && !url.startsWith(AppConstants.VAULT_ORIGIN)) {
      setTimeout(() => this.externalLink(url), 0);
    }
  }

  public onCopyText(text: string): void {
    try {
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      void pasteboard.getSystemPasteboard().setData(pasteData);
      promptAction.showToast({ message: '已复制代码', duration: 1500 });
    } catch {
      promptAction.showToast({ message: '复制失败，请重试', duration: 1500 });
    }
  }

  public setSwipeBlocked(blocked: boolean): void {
    this.onSwipeBlockedCb(Boolean(blocked));
  }

  public onReady(): void {
    setTimeout(() => this.onReadyCb(), 0);
  }
}

@Component
export struct MarkdownWebView {
  @Prop @Watch('onContentOrThemeChanged') version: number = 0;
  @Prop @Watch('onContentOrThemeChanged') markdown: string = '';
  @Prop @Watch('onContentOrThemeChanged') notePath: string = '';
  @Prop @Watch('onThemeChanged') isDark: boolean = false;
  @Prop @Watch('onContentOrThemeChanged') paused: boolean = false;
  @StorageProp(DISPLAY_KEY) @Watch('updateTypography') prefs: DisplayPrefs = new DisplayPrefs();
  @Prop liveMode: boolean = false;
  onEdit: (value: string) => void = () => {};
  private liveInitialized: boolean = false;
  @Prop printMode: boolean = false;
  @Prop scrollToHeading: string = '';

  controller: webview.WebviewController = new webview.WebviewController();
  onLinkClick: (payload: WebLinkClickPayload) => void = () => {};
  onTocReady: (toc: TocItem[]) => void = () => {};
  onSwipeBlockedChange: (blocked: boolean) => void = () => {};
  onControllerReady: (ctrl: webview.WebviewController) => void = () => {};

  onPrintReady: (ctrl: webview.WebviewController) => void = () => {};
  private initialUrl: string = '';
  private webReady: boolean = false;
  private bridge: ReaderBridgeProxy | null = null;

  aboutToAppear(): void {
    // Keep the same document when the app theme or edit mode changes.
    const query = this.printMode ? 'print=1' : (this.isDark ? 'theme=dark' : 'theme=light');
    this.initialUrl = `${AppConstants.APP_ORIGIN}${this.liveMode ? 'live.html' : 'index.html'}?${query}`;
    this.bridge = new ReaderBridgeProxy(
      (payload: WebLinkClickPayload) => this.onLinkClick(payload),
      (toc: TocItem[]) => this.onTocReady(toc),
      (blocked: boolean) => this.onSwipeBlockedChange(blocked),
      () => this.startReader(),
      (url: string) => { void this.openExternalLink(url); },
      (path: string) => {
        if (this.printMode && path === this.notePath) {
          // Return from the synchronous JS bridge before calling ArkWeb again.
          setTimeout(() => this.onPrintReady(this.controller), 0);
        }
      }
    );
    if (this.liveMode) this.bridge.editCallback = (text: string) => this.onEdit(text);
    this.onControllerReady(this.controller);
  }

  aboutToDisappear(): void {
    if (this.bridge) this.bridge.editCallback = () => {};
    this.webReady = false;
  }

  private async openExternalLink(url: string): Promise<void> {
    if (this.printMode || this.paused) {
      return;
    }
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      await ctx.openLink(url, { appLinkingOnly: false });
    } catch {
      promptAction.showToast({ message: '无法打开此链接，请检查浏览器或网址' });
    }
  }

  private startReader(): void {
    if (!this.webReady) {
      this.webReady = true;
      this.onContentOrThemeChanged();
    }
  }

  private onContentOrThemeChanged(): void {
    if (this.webReady && !this.paused) {
      this.pushRenderToWeb();
    }
  }

  private onThemeChanged(): void {
    if (!this.webReady || this.printMode || this.paused) {
      return;
    }
    this.updateTypography();
    const themeStr = this.isDark ? 'dark' : 'light';
    void this.controller.runJavaScript(`window.MemoIsleReader && window.MemoIsleReader.setTheme('${themeStr}')`);
  }

  private accent(): string {
    return (this.isDark ? DARK_ACCENTS : LIGHT_ACCENTS)[this.prefs.accent];
  }

  private updateTypography(): void {
    if (!this.webReady || this.printMode || this.paused) return;
    const options: WebTypography = {
      bodyFont: this.prefs.bodyFont, bodySize: this.prefs.bodySize, accent: this.accent()
    };
    void this.controller.runJavaScript(`window.MemoIsleReader?.style(${JSON.stringify(options)})`);
  }

  private pushRenderToWeb(): void {
    // The live editor owns its document, selection and IME state after initialization.
    if (this.liveMode && this.liveInitialized) return;
    this.liveInitialized = this.liveMode;
    const vault = VaultManager.getInstance();
    const msg: WebRenderMessage = {
      bodyFont: this.prefs.bodyFont, bodySize: this.prefs.bodySize, accent: this.accent(),
      embeds: this.markdown.includes('![') ? collectEmbeds(this.notePath, this.markdown,
        vault.listMarkdownFiles(), (path: string) => vault.readText(path)) : [],
      markdown: this.markdown,
      notePath: this.notePath,
      theme: !this.printMode && this.isDark ? 'dark' : 'light',
      scrollToHeading: this.scrollToHeading
    };
    const payload = JSON.stringify(msg);
    const escaped = JSON.stringify(payload);
    void this.controller.runJavaScript(`window.MemoIsleReader && window.MemoIsleReader.renderNote(${escaped})`);
  }

  private handleInterceptRequest(url: string): WebResourceResponse | null {
    // 1. Serve offline renderer assets from rawfile/renderer/
    if (url.startsWith(AppConstants.APP_ORIGIN)) {
      let rel = url.slice(AppConstants.APP_ORIGIN.length).split('?')[0].split('#')[0];
      if (!rel || rel === '/') {
        rel = 'index.html';
      }
      try {
        rel = decodeURIComponent(rel);
      } catch {
        // keep original
      }
      try {
        const ctx = getContext(this) as common.UIAbilityContext;
        const rawBytes = ctx.resourceManager.getRawFileContentSync(`renderer/${rel}`);
        const buf = rawBytes.buffer.slice(rawBytes.byteOffset, rawBytes.byteOffset + rawBytes.byteLength);
        const resp = new WebResourceResponse();
        resp.setResponseData(buf);
        resp.setResponseEncoding('utf-8');
        resp.setResponseMimeType(PathUtils.getMimeType(rel));
        resp.setResponseCode(200);
        resp.setReasonMessage('OK');
        resp.setResponseIsReady(true);
        return resp;
      } catch {
        return null;
      }
    }

    // 2. Serve local vault images/assets from the active sandbox
    if (url.startsWith(AppConstants.VAULT_ORIGIN)) {
      let rel = url.slice(AppConstants.VAULT_ORIGIN.length).split('?')[0].split('#')[0];
      try {
        rel = decodeURIComponent(rel);
      } catch {
        // keep original
      }
      const vault = VaultManager.getInstance();
      if (PathUtils.isSafeRelativePath(rel) && vault.exists(rel)) {
        try {
          const buf = vault.readBinary(rel);
          const resp = new WebResourceResponse();
          resp.setResponseData(buf);
          resp.setResponseEncoding('utf-8');
          resp.setResponseMimeType(PathUtils.getMimeType(rel));
          resp.setResponseCode(200);
          resp.setReasonMessage('OK');
          resp.setResponseIsReady(true);
          return resp;
        } catch {
          return null;
        }
      }
    }

    return null;
  }

  build() {
    Web({ src: this.initialUrl, controller: this.controller })
      .javaScriptAccess(true)
      .darkMode(WebDarkMode.Off)
      .forceDarkAccess(false)
      .domStorageAccess(true)
      .cacheMode(CacheMode.None)
      .zoomAccess(!this.liveMode)
      .javaScriptProxy({
        object: this.bridge!,
        name: 'memoIsleBridge',
        methodList: this.liveMode ? ['onEdit', 'onReady'] : ['onLinkClick', 'onTocReady', 'onRenderDone', 'onExternalLink', 'onCopyText', 'setSwipeBlocked', 'onReady'],
        controller: this.controller
      })
      .onInterceptRequest((event) => {
        if (!event) {
          return null;
        }
        return this.handleInterceptRequest(event.request.getRequestUrl());
      })
      .onPageEnd(() => this.startReader())
      .enabled(!this.paused)
      .width('100%')
      .height('100%')
      .backgroundColor(this.printMode ? '#FFFFFF' : (this.isDark ? '#16181A' : '#FAF8F5'))
  }
}
