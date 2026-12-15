import { DISPLAY_KEY, DisplayPrefs } from '../common/DisplayPrefs';
import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { AppConstants, StorageKeys } from '../common/Constants';
import { PathUtils } from '../common/PathUtils';
import { ThemeManager, ThemePalette, ThemePreference } from '../common/ThemeManager';
import { IndexService } from '../services/IndexService';
import { GraphEdgeData, GraphNodeData } from '../models/VaultModels';

interface WebGraphMessage {
  nodes: GraphNodeData[];
  edges: GraphEdgeData[];
  activeNodeId: string;
  mode: string;
  theme: string;
  searchQuery: string;
  accent: string;
  uiFont: string;
  uiSize: number;
}

class GraphBridgeProxy {
  private onOpenCb: (nodeId: string) => void;
  private onReadyCb: () => void;

  constructor(onOpenCb: (nodeId: string) => void, onReadyCb: () => void) {
    this.onOpenCb = onOpenCb;
    this.onReadyCb = onReadyCb;
  }

  public onNodeOpen(nodeId: string): void {
    this.onOpenCb(nodeId);
  }

  public onGraphReady(): void {
    this.onReadyCb();
  }
}

@Entry
@Component
struct GraphPage {
  @StorageProp(DISPLAY_KEY) prefs: DisplayPrefs = new DisplayPrefs();
  @StorageProp(StorageKeys.COLOR_MODE) colorMode: number = 0;
  @StorageProp(StorageKeys.THEME_PREF) themePref: ThemePreference = 'system';
  @StorageProp(StorageKeys.ACTIVE_NOTE_PATH) activeNotePath: string = '';

  @State mode: 'global' | 'local' = 'global';
  @State searchQuery: string = '';
  @State statsText: string = '正在加载关系图谱...';

  private controller: webview.WebviewController = new webview.WebviewController();
  private bridge: GraphBridgeProxy | null = null;
  private graphReady: boolean = false;

  private getPalette(): ThemePalette {
    return ThemeManager.getPalette(this.colorMode, this.themePref, this.prefs.accent);
  }

  aboutToAppear(): void {
    this.bridge = new GraphBridgeProxy(
      (nodeId: string) => {
        AppStorage.setOrCreate<string>(StorageKeys.ACTIVE_NOTE_PATH, nodeId);
        router.back();
      },
      () => {
        if (this.graphReady) return;
        this.graphReady = true;
        void this.pushGraphData();
      }
    );
  }

  private async pushGraphData(): Promise<void> {
    if (!this.graphReady) {
      return;
    }
    const data = await IndexService.getInstance().buildGraphData();
    this.statsText = `${data.nodes.length} 篇笔记 · ${data.edges.length} 条关联`;
    const msg: WebGraphMessage = {
      nodes: data.nodes,
      edges: data.edges,
      activeNodeId: this.activeNotePath,
      mode: this.mode,
      theme: this.getPalette().isDark ? 'dark' : 'light',
      accent: this.getPalette().accent,
      uiFont: this.prefs.uiFont,
      uiSize: this.prefs.uiSize,
      searchQuery: this.searchQuery
    };
    const payload = JSON.stringify(msg);
    const escaped = JSON.stringify(payload);
    void this.controller.runJavaScript(`window.MemoIsleGraph && window.MemoIsleGraph.setData(${escaped})`);
  }

  private handleInterceptRequest(url: string): WebResourceResponse | null {
    if (!url.startsWith(AppConstants.APP_ORIGIN)) {
      return null;
    }
    let rel = url.slice(AppConstants.APP_ORIGIN.length).split('?')[0].split('#')[0];
    if (!rel) {
      rel = 'graph.html';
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

  build() {
    Column() {
      // Top control bar
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_back'))
            .width(20)
            .height(20)
            .fillColor(this.getPalette().textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(this.getPalette().surface)
        .onClick(() => router.back())

        Column() {
          Text('知识关系图谱')
            .fontSize(this.prefs.uiSize * 16 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getPalette().textPrimary)
          Text(this.statsText)
            .fontSize(this.prefs.uiSize * 11 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
            .fontColor(this.getPalette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button(this.mode === 'global' ? '全局' : '局部')
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor('#FFFFFF')
          .backgroundColor(this.getPalette().accent)
          .onClick(() => {
            this.mode = this.mode === 'global' ? 'local' : 'global';
            void this.pushGraphData();
          })

        Button('重置')
          .type(ButtonType.Capsule)
          .height(32)
          .fontSize(this.prefs.uiSize * 12 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.getPalette().textPrimary)
          .backgroundColor(this.getPalette().surface)
          .onClick(() => {
            void this.controller.runJavaScript('window.MemoIsleGraph && window.MemoIsleGraph.resetView()');
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 8 })

      // Filter search bar
      Row() {
        TextInput({ text: this.searchQuery, placeholder: '按笔记名或文件夹高亮节点...' })
          .height(36)
          .fontSize(this.prefs.uiSize * 13 / 14).fontFamily(this.prefs.uiFont || 'HarmonyOS Sans')
          .fontColor(this.getPalette().textPrimary)
          .backgroundColor(this.getPalette().surface)
          .borderRadius(10)
          .width('100%')
          .onChange((val: string) => {
            this.searchQuery = val;
            const qJson = JSON.stringify(val);
            void this.controller.runJavaScript(
              `window.MemoIsleGraph && window.MemoIsleGraph.setSearch(${qJson})`
            );
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: 8 })

      Divider().color(this.getPalette().border)

      Web({ src: `${AppConstants.APP_ORIGIN}graph.html`, controller: this.controller })
        .javaScriptAccess(true)
        .javaScriptProxy({
          object: this.bridge!,
          name: 'memoIsleGraphBridge',
          methodList: ['onNodeOpen', 'onGraphReady'],
          controller: this.controller
        })
        .onInterceptRequest((event) => {
          if (!event) {
            return null;
          }
          return this.handleInterceptRequest(event.request.getRequestUrl());
        })
        .onPageEnd(() => {
          if (this.graphReady) return;
          this.graphReady = true;
          void this.pushGraphData();
        })
        .layoutWeight(1)
        .width('100%')
        .backgroundColor(this.getPalette().bg)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.getPalette().bg)
  }
}
