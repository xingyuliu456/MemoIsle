import './styles/paper-ink.css';
import { ForceGraph, type GraphPayload } from './graph/ForceGraph';

interface NativeGraphBridge {
  onNodeOpen?: (nodeId: string) => void;
  onGraphReady?: () => void;
}

declare global {
  interface Window {
    memoIsleGraphBridge?: NativeGraphBridge;
    MemoIsleGraph?: {
      setData: (payload: GraphPayload | string) => void;
      setTheme: (theme: 'light' | 'dark') => void;
      setSearch: (query: string) => void;
      resetView: () => void;
    };
  }
}

const canvas = document.getElementById('graph-canvas') as HTMLCanvasElement;
const tooltip = document.getElementById('graph-tooltip') as HTMLElement;

const graph = new ForceGraph(
  canvas,
  (nodeId) => {
    window.memoIsleGraphBridge?.onNodeOpen?.(nodeId);
  },
  (label) => {
    if (!tooltip) return;
    if (label) {
      tooltip.textContent = label;
      tooltip.hidden = false;
    } else {
      tooltip.hidden = true;
    }
  }
);

window.MemoIsleGraph = {
  setData(raw: GraphPayload | string) {
    const payload: GraphPayload = typeof raw === 'string' ? JSON.parse(raw) : raw;
    if (payload.theme) {
      document.documentElement.setAttribute('data-theme', payload.theme);
    }
    graph.setData(payload);
  },
  setTheme(theme: 'light' | 'dark') {
    document.documentElement.setAttribute('data-theme', theme);
    graph.setTheme(theme);
  },
  setSearch(query: string) {
    graph.setSearch(query);
  },
  resetView() {
    graph.resetView();
  }
};

window.memoIsleGraphBridge?.onGraphReady?.();
