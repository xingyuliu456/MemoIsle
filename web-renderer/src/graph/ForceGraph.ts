import { cssFontFamily } from '../typography';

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
  accent?: string;
  uiFont?: string;
  uiSize?: number;
  searchQuery?: string;
}

interface SimNode extends GraphNodeInput {
  x: number;
  y: number;
  vx: number;
  vy: number;
  deg: number;
  radius: number;
  resolvedColor: string;
}

interface SimEdge {
  a: SimNode;
  b: SimNode;
  targetLen: number;
}

interface PlacedDisc {
  cx: number;
  cy: number;
  r: number;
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
  private accent = '';
  private uiFont = '';
  private fontScale = 1;
  private theme: 'light' | 'dark' = 'light';
  private isGlobalMode = true;

  // Camera transform (screen = world * scale + offset)
  private scale = 1;
  private offsetX = 0;
  private offsetY = 0;

  // Simulation
  private alpha = 0;
  private rafId = 0;
  private redrawQueued = false;
  private readonly labelWidths = new Map<string, number>();

  // Pointer / Touch state
  private pointers = new Map<number, { x: number; y: number }>();
  private draggingNode: SimNode | null = null;
  private isPanning = false;
  private panStartX = 0;
  private panStartY = 0;
  private downX = 0;
  private downY = 0;
  private pinchStartDist = 0;
  private pinchWorld = { x: 0, y: 0 };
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
    this.selectedNode = null;
    this.onNodeHover(null);
    this.fitToView();
    this.draw();
  }

  public setData(payload: GraphPayload): void {
    this.accent = payload.accent || '';
    this.uiFont = payload.uiFont ? cssFontFamily(payload.uiFont) : '"HarmonyOS Sans SC", sans-serif';
    this.fontScale = (payload.uiSize || 14) / 14;
    this.onNodeHover(null);
    this.theme = payload.theme ?? this.theme;
    this.activeNodeId = payload.activeNodeId ?? '';
    this.searchQuery = (payload.searchQuery ?? '').trim().toLowerCase();
    this.isGlobalMode = payload.mode !== 'local';

    let rawNodes = payload.nodes;
    let rawEdges = payload.edges;

    // 1-hop local graph filter
    if (!this.isGlobalMode && this.activeNodeId) {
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

    const nodeMap = new Map<string, SimNode>();
    this.nodes = rawNodes.map((n) => {
      const deg = n.degree ?? degreeMap.get(n.id) ?? 0;
      const color =
        n.color ||
        (n.folder
          ? FOLDER_PALETTE[hashString(n.folder) % FOLDER_PALETTE.length]
          : '#7A828E');
      const sim: SimNode = {
        ...n,
        x: 0,
        y: 0,
        vx: 0,
        vy: 0,
        deg,
        radius: Math.min(13.5, 3.6 + Math.sqrt(deg) * 1.75),
        resolvedColor: color
      };
      nodeMap.set(n.id, sim);
      return sim;
    });

    const baseSpringLen = this.nodes.length > 60 ? 162 : 132;
    this.edges = [];
    for (const e of rawEdges) {
      const a = nodeMap.get(e.source);
      const b = nodeMap.get(e.target);
      if (a && b && a !== b) {
        const hubBonus = Math.min(95, (a.deg + b.deg) * 3.2);
        this.edges.push({ a, b, targetLen: baseSpringLen + hubBonus });
      }
    }

    // Seed positions by connected components so clusters start untangled
    this.seedComponentLayout();

    // Synchronously pre-warm layout so the first frame opens spacious & settled
    this.labelWidths.clear();
    this.prewarmSimulation(this.nodes.length > 500 ? 10 : 32);

    this.selectedNode = !this.isGlobalMode && this.activeNodeId ? nodeMap.get(this.activeNodeId) ?? null : null;
    this.fitToView();
    this.alpha = this.nodes.length ? 0.24 : 0;
    this.draw();
    if (this.nodes.length) this.startLoop();
  }

  private seedComponentLayout(): void {
    const n = this.nodes.length;
    if (n === 0) return;

    const adj = new Map<SimNode, SimNode[]>();
    for (const node of this.nodes) {
      adj.set(node, []);
    }
    for (const edge of this.edges) {
      adj.get(edge.a)?.push(edge.b);
      adj.get(edge.b)?.push(edge.a);
    }

    const visited = new Set<SimNode>();
    const multiComponents: SimNode[][] = [];
    const orphans: SimNode[] = [];

    for (const node of this.nodes) {
      if (visited.has(node)) continue;
      const comp: SimNode[] = [];
      const queue: SimNode[] = [node];
      visited.add(node);
      while (queue.length > 0) {
        const cur = queue.shift()!;
        comp.push(cur);
        const neighbors = adj.get(cur) || [];
        for (const nb of neighbors) {
          if (!visited.has(nb)) {
            visited.add(nb);
            queue.push(nb);
          }
        }
      }
      if (comp.length === 1) {
        orphans.push(comp[0]);
      } else {
        multiComponents.push(comp);
      }
    }

    // Largest clusters first
    multiComponents.sort((a, b) => b.length - a.length);

    const placed: PlacedDisc[] = [];
    const goldenAngle = Math.PI * (3 - Math.sqrt(5));
    let maxClusterExtent = 180;

    for (let cIdx = 0; cIdx < multiComponents.length; cIdx++) {
      const comp = multiComponents[cIdx];
      const compRadius = 60 + Math.sqrt(comp.length) * 52;

      // Find non-overlapping center along golden-angle spiral
      let cx = 0;
      let cy = 0;
      if (placed.length > 0) {
        let step = 1;
        while (step < 800) {
          const r = 45 * Math.sqrt(step);
          const theta = step * goldenAngle;
          const tx = Math.cos(theta) * r;
          const ty = Math.sin(theta) * r;
          let ok = true;
          for (const d of placed) {
            const minD = d.r + compRadius + 75;
            const dx = tx - d.cx;
            const dy = ty - d.cy;
            if (dx * dx + dy * dy < minD * minD) {
              ok = false;
              break;
            }
          }
          if (ok) {
            cx = tx;
            cy = ty;
            break;
          }
          step++;
        }
      }
      placed.push({ cx, cy, r: compRadius });
      maxClusterExtent = Math.max(maxClusterExtent, Math.hypot(cx, cy) + compRadius);

      // Seed nodes inside component by BFS rings from highest-degree hub
      let hub = comp[0];
      for (const item of comp) {
        if (item.deg > hub.deg) hub = item;
      }

      const depthMap = new Map<SimNode, number>([[hub, 0]]);
      const bfsQueue: SimNode[] = [hub];
      const rings = new Map<number, SimNode[]>();

      while (bfsQueue.length > 0) {
        const cur = bfsQueue.shift()!;
        const depth = depthMap.get(cur) ?? 0;
        const list = rings.get(depth) ?? [];
        list.push(cur);
        rings.set(depth, list);
        for (const nb of adj.get(cur) || []) {
          if (!depthMap.has(nb)) {
            depthMap.set(nb, depth + 1);
            bfsQueue.push(nb);
          }
        }
      }

      rings.forEach((ringNodes, depth) => {
        if (depth === 0) {
          ringNodes[0].x = cx;
          ringNodes[0].y = cy;
          return;
        }
        const ringRadius = depth * 72 + Math.sqrt(ringNodes.length) * 20;
        const phaseOffset = cIdx * 1.1 + depth * 0.45;
        for (let i = 0; i < ringNodes.length; i++) {
          const angle = phaseOffset + (i / ringNodes.length) * Math.PI * 2;
          const jitter = ((i % 3) - 1) * 14;
          ringNodes[i].x = cx + Math.cos(angle) * (ringRadius + jitter);
          ringNodes[i].y = cy + Math.sin(angle) * (ringRadius + jitter);
        }
      });
    }

    // Place orphan nodes in a spacious outer halo ring (Obsidian-style starry periphery)
    if (orphans.length > 0) {
      orphans.sort((a, b) => a.folder.localeCompare(b.folder));
      const baseRing = multiComponents.length > 0 ? maxClusterExtent + 95 : 140;
      for (let i = 0; i < orphans.length; i++) {
        const layer = Math.floor(i / 48);
        const angle = i * goldenAngle;
        const dist = baseRing + layer * 85 + (i % 7) * 14;
        orphans[i].x = Math.cos(angle) * dist;
        orphans[i].y = Math.sin(angle) * dist;
      }
    }
  }

  private prewarmSimulation(steps: number): void {
    this.alpha = 1;
    for (let s = 0; s < steps; s++) {
      this.stepSimulation(0.985);
    }
    for (const node of this.nodes) {
      node.vx = 0;
      node.vy = 0;
    }
  }

  private fitToView(): void {
    const rect = this.canvas.getBoundingClientRect();
    const w = rect.width || window.innerWidth || 380;
    const h = rect.height || window.innerHeight || 640;

    if (this.nodes.length === 0) {
      this.scale = 1;
      this.offsetX = w / 2;
      this.offsetY = h / 2;
      return;
    }

    let minX = Infinity;
    let maxX = -Infinity;
    let minY = Infinity;
    let maxY = -Infinity;

    for (const n of this.nodes) {
      if (n.x - n.radius < minX) minX = n.x - n.radius;
      if (n.x + n.radius > maxX) maxX = n.x + n.radius;
      if (n.y - n.radius < minY) minY = n.y - n.radius;
      if (n.y + n.radius > maxY) maxY = n.y + n.radius;
    }

    const spanX = Math.max(120, maxX - minX + 90);
    const spanY = Math.max(120, maxY - minY + 110);
    const fitScale = Math.min((w - 36) / spanX, (h - 56) / spanY);
    this.scale = Math.max(0.14, Math.min(1.25, fitScale));

    const midX = (minX + maxX) / 2;
    const midY = (minY + maxY) / 2;
    this.offsetX = w / 2 - midX * this.scale;
    this.offsetY = h / 2 - midY * this.scale;
  }

  private resize(): void {
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const rect = this.canvas.getBoundingClientRect();
    this.canvas.width = Math.max(1, Math.floor(rect.width * dpr));
    this.canvas.height = Math.max(1, Math.floor(rect.height * dpr));
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    if (this.nodes.length > 0 && this.offsetX === 0 && this.offsetY === 0) {
      this.fitToView();
    } else if (this.offsetX === 0 && this.offsetY === 0) {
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
    const hitPad = 14 / this.scale;
    let closest: SimNode | null = null;
    let best = Infinity;
    for (let i = this.nodes.length - 1; i >= 0; i--) {
      const n = this.nodes[i];
      const dx = n.x - x;
      const dy = n.y - y;
      const r = n.radius + hitPad;
      const distance = dx * dx + dy * dy;
      if (distance <= r * r && distance < best) {
        best = distance;
        closest = n;
      }
    }
    return closest;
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
        this.pinchWorld = this.screenToWorld((pts[0].x + pts[1].x) / 2, (pts[0].y + pts[1].y) / 2);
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
        this.alpha = Math.max(this.alpha, 0.22);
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
        const nextScale = Math.max(0.1, Math.min(5, this.pinchStartScale * (dist / this.pinchStartDist)));
        this.offsetX = midX - this.pinchWorld.x * nextScale;
        this.offsetY = midY - this.pinchWorld.y * nextScale;
        this.scale = nextScale;
        this.queueDraw();
        return;
      }

      if (this.draggingNode) {
        const w = this.screenToWorld(e.clientX, e.clientY);
        this.draggingNode.x = w.x;
        this.draggingNode.y = w.y;
        this.draggingNode.vx = 0;
        this.draggingNode.vy = 0;
        this.queueDraw();
      } else if (this.isPanning) {
        this.offsetX = e.clientX - this.panStartX;
        this.offsetY = e.clientY - this.panStartY;
        this.queueDraw();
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
        this.queueDraw();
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
        const nextScale = Math.max(0.1, Math.min(5, this.scale * factor));
        const ratio = nextScale / this.scale;
        this.offsetX = e.clientX - (e.clientX - this.offsetX) * ratio;
        this.offsetY = e.clientY - (e.clientY - this.offsetY) * ratio;
        this.scale = nextScale;
        this.queueDraw();
      },
      { passive: false }
    );
  }

  private queueDraw(): void {
    if (this.rafId || this.redrawQueued) return;
    this.redrawQueued = true;
    requestAnimationFrame(() => {
      this.redrawQueued = false;
      if (!this.rafId) this.draw();
    });
  }

  private startLoop(): void {
    if (this.rafId) return;
    const tick = () => {
      this.stepSimulation(0.935);
      this.draw();
      if (this.alpha > 0.01 || this.draggingNode) {
        this.rafId = requestAnimationFrame(tick);
      } else {
        this.rafId = 0;
      }
    };
    this.rafId = requestAnimationFrame(tick);
  }

  private stepSimulation(decay: number): void {
    const n = this.nodes.length;
    if (n === 0) { this.alpha = 0; return; }

    const isLarge = n > 60;
    const repulsion = isLarge ? 4800 : 2800;
    const cutoffSq = isLarge ? 810000 : 360000; // 900px long-range separation for clusters
    const springK = 0.022;
    const centerPull = isLarge ? 0.0022 : 0.005;
    const damping = 0.82;
    const maxSpeed = 28 * Math.max(0.25, this.alpha);

    // Sweep on X so distant clusters never enter the repulsion loop.
    const ordered = this.nodes.slice().sort((a, b) => a.x - b.x);
    const cutoff = Math.sqrt(cutoffSq);
    for (let i = 0; i < n; i++) {
      const a = ordered[i];
      for (let j = i + 1; j < n; j++) {
        const b = ordered[j];
        if (b.x - a.x > cutoff) break;
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let distSq = dx * dx + dy * dy + 0.25;
        if (distSq > cutoffSq) continue;

        const dist = Math.sqrt(distSq);
        let force = (repulsion * this.alpha) / distSq;

        // Extra soft collision push so nodes never overlap
        const minSep = a.radius + b.radius + 36;
        if (dist < minSep) {
          force += (minSep - dist) * 0.16 * this.alpha;
        }

        const fx = (dx / dist) * force;
        const fy = (dy / dist) * force;
        a.vx -= fx;
        a.vy -= fy;
        b.vx += fx;
        b.vy += fy;
      }
    }

    // Spring attraction along edges (hub-aware rest lengths)
    for (const edge of this.edges) {
      const dx = edge.b.x - edge.a.x;
      const dy = edge.b.y - edge.a.y;
      const dist = Math.sqrt(dx * dx + dy * dy) || 1;
      const diff = (dist - edge.targetLen) * springK * this.alpha;
      const fx = (dx / dist) * diff;
      const fy = (dy / dist) * diff;
      edge.a.vx += fx;
      edge.a.vy += fy;
      edge.b.vx -= fx;
      edge.b.vy -= fy;
    }

    // Integrate + gentle center gravity (lighter on orphans so they form a serene outer halo)
    for (const node of this.nodes) {
      if (node === this.draggingNode) continue;
      const pull = node.deg === 0 ? centerPull * 0.45 : centerPull;
      let vx = (node.vx - node.x * pull * this.alpha) * damping;
      let vy = (node.vy - node.y * pull * this.alpha) * damping;
      const speed = Math.hypot(vx, vy);
      if (speed > maxSpeed) {
        const ratio = maxSpeed / speed;
        vx *= ratio;
        vy *= ratio;
      }
      node.vx = vx;
      node.vy = vy;
      node.x += vx;
      node.y += vy;
    }

    this.alpha *= decay;
  }

  private drawRadius(node: SimNode): number {
    return Math.max((1.7 + Math.min(3, Math.sqrt(node.deg) * 0.36)) / this.scale, node.radius);
  }

  private draw(): void {
    const rect = this.canvas.getBoundingClientRect();
    const ctx = this.ctx;
    const isDark = this.theme === 'dark';

    ctx.clearRect(0, 0, rect.width, rect.height);
    ctx.fillStyle = isDark ? '#16181A' : '#FAF8F5';
    ctx.fillRect(0, 0, rect.width, rect.height);
    if (this.nodes.length === 0) return;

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

    const left = -this.offsetX / this.scale;
    const right = left + rect.width / this.scale;
    const topEdge = -this.offsetY / this.scale;
    const bottom = topEdge + rect.height / this.scale;
    // Batch the visible edges by stroke style instead of issuing one stroke per edge.
    const accent = this.accent || (isDark ? '#5BB5B0' : '#2E6F6D');
    for (let pass = 0; pass < (focusNode ? 2 : 1); pass++) {
      ctx.beginPath();
      for (const e of this.edges) {
        const highlighted = focusNode && (e.a === focusNode || e.b === focusNode);
        if (Boolean(highlighted) !== (pass === 1)) continue;
        if (Math.max(e.a.x, e.b.x) < left || Math.min(e.a.x, e.b.x) > right ||
            Math.max(e.a.y, e.b.y) < topEdge || Math.min(e.a.y, e.b.y) > bottom) continue;
        ctx.moveTo(e.a.x, e.a.y);
        ctx.lineTo(e.b.x, e.b.y);
      }
      ctx.lineWidth = (pass ? 0.95 : 0.5) / this.scale;
      ctx.strokeStyle = pass ? accent + '90' : isDark ?
        (focusNode ? 'rgba(155, 163, 171, 0.08)' : 'rgba(155, 163, 171, 0.18)') :
        (focusNode ? 'rgba(101, 109, 118, 0.08)' : 'rgba(101, 109, 118, 0.17)');
      ctx.stroke();
    }

    // Draw nodes
    for (const node of this.nodes) {
      if (node.x < left - 32 || node.x > right + 32 || node.y < topEdge - 32 || node.y > bottom + 32) continue;
      const matchesSearch =
        !this.searchQuery ||
        node.label.toLowerCase().includes(this.searchQuery) ||
        node.folder.toLowerCase().includes(this.searchQuery);
      const dimmed =
        (Boolean(this.searchQuery) && !matchesSearch) || (Boolean(focusNode) && !neighbors.has(node.id));

      const radius = this.drawRadius(node);
      ctx.globalAlpha = dimmed ? 0.36 : 1;

      if (node.id === this.activeNodeId || node === focusNode) {
        ctx.beginPath();
        ctx.arc(node.x, node.y, radius + 2 / this.scale, 0, Math.PI * 2);
        ctx.fillStyle = accent + '38';
        ctx.fill();
      }

      ctx.beginPath();
      ctx.arc(node.x, node.y, radius, 0, Math.PI * 2);
      ctx.fillStyle = node.resolvedColor;
      ctx.fill();

      if (node.id === this.activeNodeId || node === focusNode) {
        ctx.lineWidth = 1.0 / this.scale;
        ctx.strokeStyle = isDark ? '#FFFFFF' : '#1F2328';
        ctx.stroke();
      }
    }

    ctx.restore();

    // Draw in screen space so text measurements and collision boxes use the same units.
    const fade = Math.max(0, Math.min(1, (this.scale - 0.78) / 0.38));
    if (!fade && !focusNode && !this.searchQuery) return;
    ctx.save();
    const fontPx = Math.round(Math.min(12, 8 + this.scale * 2) * this.fontScale);
    ctx.font = `${fontPx}px ${this.uiFont}`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'top';
    ctx.lineJoin = 'round';
    ctx.strokeStyle = isDark ? '#16181A' : '#FAF8F5';
    ctx.fillStyle = isDark ? '#E6E3DC' : '#1F2328';
    ctx.lineWidth = 2.5;
    // Selection and search affect emphasis, never the set of labels once zoomed in.
    const visible = this.nodes.map(n => ({
      n, x: n.x * this.scale + this.offsetX, y: n.y * this.scale + this.offsetY,
      r: this.drawRadius(n) * this.scale,
      match: !!this.searchQuery && (n.label.toLowerCase().includes(this.searchQuery) ||
        n.folder.toLowerCase().includes(this.searchQuery))
    })).filter(p => {
      const dx = Math.max(0, -p.x, p.x - rect.width);
      const dy = Math.max(0, -p.y, p.y - rect.height);
      return dx * dx + dy * dy < p.r * p.r;
    });
    // Only test collisions with labels and nodes in nearby horizontal bands.
    const bands = new Map<number, { x: number; half: number }[]>();
    const band = (y: number) => Math.floor(y / 4);
    function occupy(x: number, half: number, start: number, end: number) {
      for (let i = band(start); i <= band(end); i++) {
        if (!bands.has(i)) bands.set(i, []);
        bands.get(i)!.push({ x, half });
      }
    }
    for (const dot of visible) occupy(dot.x, dot.r, dot.y - dot.r, dot.y + dot.r);
    const priority = (p: typeof visible[number]) =>
      p.n === focusNode ? 30000 : p.match ? 20000 : p.n.id === this.activeNodeId ? 10000 : p.n.deg;
    visible.sort((a, b) => priority(b) - priority(a));
    const maxWidth = Math.max(1, rect.width - 6);
    for (const { n, x, y, r, match } of visible) {
      const highlighted = n === focusNode || match;
      if (!fade && !highlighted) continue;
      const key = fontPx + ':' + n.label;
      if (!this.labelWidths.has(key)) this.labelWidths.set(key, ctx.measureText(n.label).width);
      const half = Math.min(this.labelWidths.get(key)!, maxWidth) / 2 + 3;
      const cx = Math.max(half, Math.min(rect.width - half, x));
      const below = y + r + 3;
      const above = y - r - fontPx - 3;
      const fits = (top: number) => top >= 0 && top + fontPx + 2 <= rect.height;
      const line = fontPx + 4;
      const candidates = [below, above, below + line, above - line, below + 2 * line, above - 2 * line].filter(fits);
      // Prefer a free spot, but never discard a name in a crowded cluster.
      const free = candidates.find(t => {
        for (let i = band(t); i <= band(t + fontPx + 1); i++) {
          if (bands.get(i)?.some(box => Math.abs(cx - box.x) < half + box.half)) return false;
        }
        return true;
      });
      const top = free ?? candidates[0] ?? Math.max(0, Math.min(rect.height - fontPx - 2, below));
      occupy(cx, half, top, top + fontPx + 1);
      ctx.globalAlpha = highlighted ? 1 : fade * (free === undefined ? 0.48 : 0.86);
      ctx.strokeText(n.label, cx, top, maxWidth);
      ctx.fillText(n.label, cx, top, maxWidth);
    }
    ctx.restore();
  }
}
