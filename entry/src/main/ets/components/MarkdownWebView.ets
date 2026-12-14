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

interface WebRenderMessage {
  markdown: string;
  embeds: EmbeddedNote[];
  notePath: string;
  theme: string;
  scrollToHeading: string;
}

class ReaderBridgeProxy {
  private onLinkCb: (payload: WebLinkClickPayload) => void;
  private onTocCb: (toc: TocItem[]) => void;
  private onSwipeBlockedCb: (blocked: boolean) => void;
  private onReadyCb: () => void;

  constructor(
    onLinkCb: (payload: WebLinkClickPayload) => void,
    onTocCb: (toc: TocItem[]) => void,
    onSwipeBlockedCb: (blocked: boolean) => void,
    onReadyCb: () => void
  ) {
    this.onLinkCb = onLinkCb;
    this.onTocCb = onTocCb;
    this.onSwipeBlockedCb = onSwipeBlockedCb;
    this.onReadyCb = onReadyCb;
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

  public onRenderDone(_notePath: string): void {
    // Hook for render completion metrics
  }

  public onExternalLink(_url: string): void {
    // External URL handling can open system browser if needed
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
    this.onReadyCb();
  }
}

@Component
export struct MarkdownWebView {
  @Prop @Watch('onContentOrThemeChanged') version: number = 0;
  @Prop @Watch('onContentOrThemeChanged') markdown: string = '';
  @Prop @Watch('onContentOrThemeChanged') notePath: string = '';
  @Prop @Watch('onThemeChanged') isDark: boolean = false;
  @Prop scrollToHeading: string = '';

  controller: webview.WebviewController = new webview.WebviewController();
  onLinkClick: (payload: WebLinkClickPayload) => void = () => {};
  onTocReady: (toc: TocItem[]) => void = () => {};
  onSwipeBlockedChange: (blocked: boolean) => void = () => {};
  onControllerReady: (ctrl: webview.WebviewController) => void = () => {};

  private webReady: boolean = false;
  private bridge: ReaderBridgeProxy | null = null;

  aboutToAppear(): void {
    this.bridge = new ReaderBridgeProxy(
      (payload: WebLinkClickPayload) => this.onLinkClick(payload),
      (toc: TocItem[]) => this.onTocReady(toc),
      (blocked: boolean) => this.onSwipeBlockedChange(blocked),
      () => {
        this.webReady = true;
        this.pushRenderToWeb();
      }
    );
    this.onControllerReady(this.controller);
  }

  private onContentOrThemeChanged(): void {
    if (this.webReady) {
      this.pushRenderToWeb();
    }
  }

  private onThemeChanged(): void {
    if (!this.webReady) {
      return;
    }
    const themeStr = this.isDark ? 'dark' : 'light';
    void this.controller.runJavaScript(`window.MemoIsleReader && window.MemoIsleReader.setTheme('${themeStr}')`);
  }

  private pushRenderToWeb(): void {
    const vault = VaultManager.getInstance();
    const msg: WebRenderMessage = {
      embeds: this.markdown.includes('![') ? collectEmbeds(this.notePath, this.markdown,
        vault.listMarkdownFiles(), (path: string) => vault.readText(path)) : [],
      markdown: this.markdown,
      notePath: this.notePath,
      theme: this.isDark ? 'dark' : 'light',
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
    Web({ src: `${AppConstants.APP_ORIGIN}index.html`, controller: this.controller })
      .javaScriptAccess(true)
      .domStorageAccess(true)
      .cacheMode(CacheMode.None)
      .zoomAccess(true)
      .javaScriptProxy({
        object: this.bridge!,
        name: 'memoIsleBridge',
        methodList: ['onLinkClick', 'onTocReady', 'onRenderDone', 'onExternalLink', 'onCopyText', 'setSwipeBlocked', 'onReady'],
        controller: this.controller
      })
      .onInterceptRequest((event) => {
        if (!event) {
          return null;
        }
        return this.handleInterceptRequest(event.request.getRequestUrl());
      })
      .onPageEnd(() => {
        this.webReady = true;
        this.pushRenderToWeb();
      })
      .width('100%')
      .height('100%')
      .backgroundColor(this.isDark ? '#16181A' : '#FAF8F5')
  }
}
