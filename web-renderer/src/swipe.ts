// Walk through nested SVG/MathML labels to their actual scroll container.
export function isHorizontalScroller(target: EventTarget | null): boolean {
  let el = target instanceof Element ? target : target instanceof Node ? target.parentElement : null;
  while (el && el !== document.body && el !== document.documentElement) {
    if (el.matches('.mi-lightbox, input[type=range]')) return true;
    if (el.clientWidth && el.scrollWidth > el.clientWidth + 1 &&
        /^(auto|scroll|overlay)$/.test(getComputedStyle(el).overflowX)) return true;
    el = el.parentElement;
  }
  return false;
}
