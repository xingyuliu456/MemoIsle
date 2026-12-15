import mermaid from 'mermaid';

export function configureMermaid(theme: 'light' | 'dark'): void {
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: 'strict',
    theme: theme === 'dark' ? 'dark' : 'neutral',
    themeVariables: theme === 'dark' ? {
      background: '#23272b', primaryColor: '#203d40', primaryBorderColor: '#64b9b2',
      primaryTextColor: '#eef5f5', lineColor: '#92a6b1', edgeLabelBackground: '#23272b',
      clusterBkg: '#1d2227', clusterBorder: '#47565e'
    } : {},
    fontFamily: '"HarmonyOS Sans SC", "HarmonyOS Sans", sans-serif',
    flowchart: { useMaxWidth: true, htmlLabels: true },
    sequence: { useMaxWidth: true }
  });
}

// Inline Mermaid "style" and "classDef" fills override the diagram theme.
export function adaptDarkFlowchart(container: HTMLElement): void {
  for (const node of container.querySelectorAll<SVGGElement>('svg g.node, svg g.cluster')) {
    const shape = node.querySelector<SVGElement>('.label-container, rect, polygon, circle, ellipse, path');
    if (!shape) continue;
    const rgb = getComputedStyle(shape).fill.match(/^rgb\((\d+),\s*(\d+),\s*(\d+)\)$/);
    if (!rgb) continue;
    const [r, g, b] = rgb.slice(1).map(Number);
    const lightness = Math.max(r, g, b) + Math.min(r, g, b);
    if (lightness > 230) {
      // Keep the original hue, but bring pastel and vivid fills down to dark surfaces.
      const min = Math.min(r, g, b);
      const range = Math.max(52, r - min, g - min, b - min);
      const channels = [r, g, b].map(c => (c - min) / range);
      const tint = (base: number, amount: number) =>
        `rgb(${channels.map(c => Math.round(base + c * amount)).join(',')})`;
      shape.style.setProperty('fill', tint(36, 34), 'important');
      shape.style.setProperty('stroke', tint(121, 93), 'important');
    }
    for (const label of node.querySelectorAll<SVGElement | HTMLElement>('text, tspan, .nodeLabel, .nodeLabel *, .cluster-label span')) {
      label.style.setProperty('color', '#eef5f5', 'important');
      label.style.setProperty('fill', '#eef5f5', 'important');
    }
  }
}
