export interface GraphNodeInput {
  id: string; // vault relative path
  label: string;
  folder: string;
  degree?: number;
  color?: string;
}

export interface GraphEdgeInput {
  source: string;
  target: string;
}

export interface GraphPayload {
  nodes: GraphNodeInput[];
  edges: GraphEdgeInput[];
  activeNodeId?: string;
  mode?: 'global' | 'local';
  theme?: 'light' | 'dark';
  searchQuery?: string;
}

interface SimNode extends GraphNodeInput {
  x: number;
  y: number;
  vx: number;
  vy: number;
  radius: number;
  resolvedColor: string;
}

interface SimEdge {
  a: SimNode;
  b: SimNode;
}

const FOLDER_PALETTE = [
  '#2E6F6D',
  '#B7791F',
  '#3B6EA5',
  '#9B5DE5',
  '#C85A53',
  '#2F855A',
  '#C06C84',
  '#5C6BC0',
  '#D97706',
  '#0D9488'
];

function hashString(s: string): number {
  let h = 0;
  for (let i = 0; i < s.length; i++) {
    h = (h * 31 + s.charCodeAt(i)) | 0;
  }
  return Math.abs(h);
}

export class ForceGraph {
  private canvas: HTMLCanvasElement;
  private ctx: CanvasRenderingContext2D;
  private nodes: SimNode[] = [];
  private edges: SimEdge[] = [];
  private activeNodeId = '';
  private searchQuery = '';
  private theme: 'light' | 'dark' = 'light';

  // Camera transform (screen = world * scale + offset)
  private scale = 1;
  private offsetX = 0;
  private offsetY = 0;

  // Simulation
  private alpha = 1;
  private rafId = 0;

  // Pointer / Touch state
  private pointers = new Map<number, { x: number; y: number }>();
  private draggingNode: SimNode | null = null;
  private isPanning = false;
  private panStartX = 0;
  private panStartY = 0;
  private downX = 0;
  private downY = 0;
  private pinchStartDist = 0;
  private pinchStartScale = 1;
  private selectedNode: SimNode | null = null;

  private onNodeOpen: (nodeId: string) => void;
  private onNodeHover: (label: string | null) => void;

  constructor(
    canvas: HTMLCanvasElement,
    onNodeOpen: (nodeId: string) => void,
    onNodeHover: (label: string | null) => void
  ) {
    this.canvas = canvas;
    const ctx = canvas.getContext('2d');
    if (!ctx) throw new Error('Canvas 2D context unavailable');
    this.ctx = ctx;
    this.onNodeOpen = onNodeOpen;
    this.onNodeHover = onNodeHover;

    this.resize();
    window.addEventListener('resize', () => this.resize());
    this.bindEvents();
  }

  public setTheme(theme: 'light' | 'dark'): void {
    this.theme = theme;
    this.draw();
  }

  public setSearch(query: string): void {
    this.searchQuery = query.trim().toLowerCase();
    this.draw();
  }

  public resetView(): void {
    const rect = this.canvas.getBoundingClientRect();
    this.scale = 1;
    this.offsetX = rect.width / 2;
    this.offsetY = rect.height / 2;
    this.draw();
  }

  public setData(payload: GraphPayload): void {
    this.theme = payload.theme ?? this.theme;
    this.activeNodeId = payload.activeNodeId ?? '';
    this.searchQuery = (payload.searchQuery ?? '').trim().toLowerCase();

    let rawNodes = payload.nodes;
    let rawEdges = payload.edges;

    // 1-hop local graph filter
    if (payload.mode === 'local' && this.activeNodeId) {
      const keep = new Set<string>([this.activeNodeId]);
      for (const e of rawEdges) {
        if (e.source === this.activeNodeId) keep.add(e.target);
        if (e.target === this.activeNodeId) keep.add(e.source);
      }
      rawNodes = rawNodes.filter((n) => keep.has(n.id));
      rawEdges = rawEdges.filter((e) => keep.has(e.source) && keep.has(e.target));
    }

    const degreeMap = new Map<string, number>();
    for (const e of rawEdges) {
      degreeMap.set(e.source, (degreeMap.get(e.source) ?? 0) + 1);
      degreeMap.set(e.target, (degreeMap.get(e.target) ?? 0) + 1);
    }

    const spread = Math.max(160, Math.sqrt(rawNodes.length) * 34);
    const nodeMap = new Map<string, SimNode>();

    this.nodes = rawNodes.map((n, idx) => {
      const angle = (idx / Math.max(1, rawNodes.length)) * Math.PI * 2 * 3;
      const dist = spread * (0.25 + 0.75 * ((idx % 17) / 17));
      const deg = n.degree ?? degreeMap.get(n.id) ?? 0;
      const color =
        n.color ||
        (n.folder
          ? FOLDER_PALETTE[hashString(n.folder) % FOLDER_PALETTE.length]
          : '#7A828E');
      const sim: SimNode = {
        ...n,
        x: Math.cos(angle) * dist,
        y: Math.sin(angle) * dist,
        vx: 0,
        vy: 0,
        radius: Math.min(13, 4.5 + Math.sqrt(deg) * 1.9),
        resolvedColor: color
      };
      nodeMap.set(n.id, sim);
      return sim;
    });

    this.edges = [];
    for (const e of rawEdges) {
      const a = nodeMap.get(e.source);
      const b = nodeMap.get(e.target);
      if (a && b && a !== b) {
        this.edges.push({ a, b });
      }
    }

    this.selectedNode = this.activeNodeId ? nodeMap.get(this.activeNodeId) ?? null : null;
    this.resetView();
    this.alpha = 1;
    this.startLoop();
  }

  private resize(): void {
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const rect = this.canvas.getBoundingClientRect();
    this.canvas.width = Math.max(1, Math.floor(rect.width * dpr));
    this.canvas.height = Math.max(1, Math.floor(rect.height * dpr));
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    if (this.offsetX === 0 && this.offsetY === 0) {
      this.offsetX = rect.width / 2;
      this.offsetY = rect.height / 2;
    }
    this.draw();
  }

  private screenToWorld(sx: number, sy: number): { x: number; y: number } {
    return {
      x: (sx - this.offsetX) / this.scale,
      y: (sy - this.offsetY) / this.scale
    };
  }

  private findNodeAt(sx: number, sy: number): SimNode | null {
    const { x, y } = this.screenToWorld(sx, sy);
    const hitPad = 12 / this.scale;
    for (let i = this.nodes.length - 1; i >= 0; i--) {
      const n = this.nodes[i];
      const dx = n.x - x;
      const dy = n.y - y;
      const r = n.radius + hitPad;
      if (dx * dx + dy * dy <= r * r) {
        return n;
      }
    }
    return null;
  }

  private bindEvents(): void {
    const c = this.canvas;

    c.addEventListener('pointerdown', (e) => {
      c.setPointerCapture(e.pointerId);
      this.pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });

      if (this.pointers.size === 2) {
        const pts = Array.from(this.pointers.values());
        this.pinchStartDist = Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y);
        this.pinchStartScale = this.scale;
        this.draggingNode = null;
        this.isPanning = false;
        return;
      }

      this.downX = e.clientX;
      this.downY = e.clientY;
      const hit = this.findNodeAt(e.clientX, e.clientY);
      if (hit) {
        this.draggingNode = hit;
        this.selectedNode = hit;
        this.onNodeHover(hit.label);
        this.alpha = Math.max(this.alpha, 0.25);
        this.startLoop();
      } else {
        this.isPanning = true;
        this.panStartX = e.clientX - this.offsetX;
        this.panStartY = e.clientY - this.offsetY;
      }
    });

    c.addEventListener('pointermove', (e) => {
      if (!this.pointers.has(e.pointerId)) return;
      this.pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });

      if (this.pointers.size === 2 && this.pinchStartDist > 0) {
        const pts = Array.from(this.pointers.values());
        const dist = Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y);
        const midX = (pts[0].x + pts[1].x) / 2;
        const midY = (pts[0].y + pts[1].y) / 2;
        const nextScale = Math.max(0.2, Math.min(4, this.pinchStartScale * (dist / this.pinchStartDist)));
        const ratio = nextScale / this.scale;
        this.offsetX = midX - (midX - this.offsetX) * ratio;
        this.offsetY = midY - (midY - this.offsetY) * ratio;
        this.scale = nextScale;
        this.draw();
        return;
      }

      if (this.draggingNode) {
        const w = this.screenToWorld(e.clientX, e.clientY);
        this.draggingNode.x = w.x;
        this.draggingNode.y = w.y;
        this.draggingNode.vx = 0;
        this.draggingNode.vy = 0;
        this.draw();
      } else if (this.isPanning) {
        this.offsetX = e.clientX - this.panStartX;
        this.offsetY = e.clientY - this.panStartY;
        this.draw();
      }
    });

    const endPointer = (e: PointerEvent) => {
      this.pointers.delete(e.pointerId);
      const moved = Math.hypot(e.clientX - this.downX, e.clientY - this.downY);
      if (this.draggingNode && moved < 8) {
        this.onNodeOpen(this.draggingNode.id);
      } else if (!this.draggingNode && moved < 8 && this.pointers.size === 0) {
        this.selectedNode = null;
        this.onNodeHover(null);
        this.draw();
      }
      this.draggingNode = null;
      this.isPanning = false;
    };

    c.addEventListener('pointerup', endPointer);
    c.addEventListener('pointercancel', endPointer);

    c.addEventListener(
      'wheel',
      (e) => {
        e.preventDefault();
        const factor = e.deltaY < 0 ? 1.12 : 0.89;
        const nextScale = Math.max(0.2, Math.min(4, this.scale * factor));
        const ratio = nextScale / this.scale;
        this.offsetX = e.clientX - (e.clientX - this.offsetX) * ratio;
        this.offsetY = e.clientY - (e.clientY - this.offsetY) * ratio;
        this.scale = nextScale;
        this.draw();
      },
      { passive: false }
    );
  }

  private startLoop(): void {
    if (this.rafId) return;
    const tick = () => {
      this.stepSimulation();
      this.draw();
      if (this.alpha > 0.012 || this.draggingNode) {
        this.rafId = requestAnimationFrame(tick);
      } else {
        this.rafId = 0;
      }
    };
    this.rafId = requestAnimationFrame(tick);
  }

  private stepSimulation(): void {
    const n = this.nodes.length;
    if (n === 0) return;

    const repulsion = 900;
    const springLen = 78;
    const springK = 0.035;
    const centerPull = 0.008;
    const damping = 0.84;

    // Pairwise repulsion
    for (let i = 0; i < n; i++) {
      const a = this.nodes[i];
      for (let j = i + 1; j < n; j++) {
        const b = this.nodes[j];
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let distSq = dx * dx + dy * dy + 0.1;
        if (distSq > 90000) continue; // cutoff at 300px for perf
        const force = (repulsion * this.alpha) / distSq;
        const invDist = 1 / Math.sqrt(distSq);
        const fx = dx * invDist * force;
        const fy = dy * invDist * force;
        a.vx -= fx;
        a.vy -= fy;
        b.vx += fx;
        b.vy += fy;
      }
    }

    // Spring attraction along edges
    for (const edge of this.edges) {
      const dx = edge.b.x - edge.a.x;
      const dy = edge.b.y - edge.a.y;
      const dist = Math.sqrt(dx * dx + dy * dy) || 1;
      const diff = (dist - springLen) * springK * this.alpha;
      const fx = (dx / dist) * diff;
      const fy = (dy / dist) * diff;
      edge.a.vx += fx;
      edge.a.vy += fy;
      edge.b.vx -= fx;
      edge.b.vy -= fy;
    }

    // Integrate + center gravity
    for (const node of this.nodes) {
      if (node === this.draggingNode) continue;
      node.vx = (node.vx - node.x * centerPull * this.alpha) * damping;
      node.vy = (node.vy - node.y * centerPull * this.alpha) * damping;
      node.x += node.vx;
      node.y += node.vy;
    }

    this.alpha *= 0.985;
  }

  private draw(): void {
    const rect = this.canvas.getBoundingClientRect();
    const ctx = this.ctx;
    const isDark = this.theme === 'dark';

    ctx.clearRect(0, 0, rect.width, rect.height);
    ctx.fillStyle = isDark ? '#16181A' : '#FAF8F5';
    ctx.fillRect(0, 0, rect.width, rect.height);

    ctx.save();
    ctx.translate(this.offsetX, this.offsetY);
    ctx.scale(this.scale, this.scale);

    const neighbors = new Set<string>();
    const focusNode = this.selectedNode;
    if (focusNode) {
      neighbors.add(focusNode.id);
      for (const e of this.edges) {
        if (e.a.id === focusNode.id) neighbors.add(e.b.id);
        if (e.b.id === focusNode.id) neighbors.add(e.a.id);
      }
    }

    // Draw edges
    for (const e of this.edges) {
      const isHighlighted = focusNode && (e.a.id === focusNode.id || e.b.id === focusNode.id);
      ctx.beginPath();
      ctx.moveTo(e.a.x, e.a.y);
      ctx.lineTo(e.b.x, e.b.y);
      ctx.lineWidth = isHighlighted ? 1.8 / this.scale : 0.9 / this.scale;
      ctx.strokeStyle = isHighlighted
        ? isDark
          ? 'rgba(91, 181, 176, 0.85)'
          : 'rgba(46, 111, 109, 0.75)'
        : isDark
        ? 'rgba(155, 163, 171, 0.2)'
        : 'rgba(101, 109, 118, 0.22)';
      ctx.stroke();
    }

    // Draw nodes
    const showLabels = this.scale >= 0.72 || this.nodes.length <= 45;
    ctx.font = `${Math.max(9, 11 / Math.sqrt(this.scale))}px "HarmonyOS Sans SC", sans-serif`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'top';

    for (const node of this.nodes) {
      const matchesSearch =
        !this.searchQuery ||
        node.label.toLowerCase().includes(this.searchQuery) ||
        node.folder.toLowerCase().includes(this.searchQuery);
      const dimmed =
        (this.searchQuery && !matchesSearch) || (focusNode && !neighbors.has(node.id));

      ctx.globalAlpha = dimmed ? 0.2 : 1;
      ctx.beginPath();
      ctx.arc(node.x, node.y, node.radius, 0, Math.PI * 2);
      ctx.fillStyle = node.resolvedColor;
      ctx.fill();

      if (node.id === this.activeNodeId || node === focusNode) {
        ctx.lineWidth = 2.2 / this.scale;
        ctx.strokeStyle = isDark ? '#FFFFFF' : '#1F2328';
        ctx.stroke();
      }

      if (showLabels || node.id === this.activeNodeId || (this.searchQuery && matchesSearch)) {
        ctx.fillStyle = isDark ? '#E6E3DC' : '#1F2328';
        ctx.fillText(node.label, node.x, node.y + node.radius + 3);
      }
    }

    ctx.globalAlpha = 1;
    ctx.restore();
  }
}
