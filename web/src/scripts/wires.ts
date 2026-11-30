// The wires of a flow (site.css, a flow): each `path[data-from][data-to]` in
// its `svg.wires` is drawn from the port named in data-from to the one named
// in data-to (`[data-port]`), in the flow's own pixels, and drawn again
// whenever the flow changes size. A wire leaves a port downwards, turns on a
// rounded corner, and comes into the other from above, or, when that port
// says `--side: left` (a stack on a phone), from the left. A port that says
// `--side: fan` is reached sideways all the way: the wire leaves to the
// right, turns down or up halfway, and comes in from the left (one node
// fanning out to a column of others beside it). A `.packet` with
// data-on="<to>" travels the wire that ends there.
const R = 8;

/** A wire from a to b, with rounded corners. */
function route(a: { x: number; y: number }, b: { x: number; y: number }, side: string) {
  const f = (n: number) => Math.round(n * 2) / 2;
  if (side === 'fan') {
    if (Math.abs(b.y - a.y) < 1) return `M${f(a.x)} ${f(a.y)} H${f(b.x)}`;
    const m = (a.x + b.x) / 2, dir = Math.sign(b.y - a.y);
    const r = Math.min(R, Math.abs(b.y - a.y) / 2, (b.x - a.x) / 2);
    return `M${f(a.x)} ${f(a.y)} H${f(m - r)} Q${f(m)} ${f(a.y)} ${f(m)} ${f(a.y + dir * r)} V${f(b.y - dir * r)} Q${f(m)} ${f(b.y)} ${f(m + r)} ${f(b.y)} H${f(b.x)}`;
  }
  if (side === 'left') {
    const r = Math.min(R, Math.abs(b.x - a.x), Math.abs(b.y - a.y));
    return `M${f(a.x)} ${f(a.y)} V${f(b.y - r)} Q${f(a.x)} ${f(b.y)} ${f(a.x + r)} ${f(b.y)} H${f(b.x)}`;
  }
  if (Math.abs(b.x - a.x) < 1) return `M${f(a.x)} ${f(a.y)} V${f(b.y)}`;
  const m = (a.y + b.y) / 2, dir = Math.sign(b.x - a.x);
  const r = Math.min(R, Math.abs(b.x - a.x) / 2, (b.y - a.y) / 2);
  return `M${f(a.x)} ${f(a.y)} V${f(m - r)} Q${f(a.x)} ${f(m)} ${f(a.x + dir * r)} ${f(m)} H${f(b.x - dir * r)} Q${f(b.x)} ${f(m)} ${f(b.x)} ${f(m + r)} V${f(b.y)}`;
}

export function wires(root: HTMLElement) {
  const svg = root.querySelector<SVGSVGElement>('svg.wires');
  if (!svg) return;
  const paths = Array.from(svg.querySelectorAll<SVGPathElement>('path[data-from]'));
  const port = (name: string) => root.querySelector<HTMLElement>(`[data-port="${name}"]`);
  const draw = () => {
    const box = svg.getBoundingClientRect();
    if (!box.width) return;
    svg.setAttribute('viewBox', `0 0 ${box.width} ${box.height}`);
    const at = (el: HTMLElement) => {
      const r = el.getBoundingClientRect();
      return { x: r.left + r.width / 2 - box.left, y: r.top + r.height / 2 - box.top };
    };
    for (const p of paths) {
      const from = port(p.dataset.from!), to = port(p.dataset.to!);
      const shown = !!from?.offsetParent && !!to?.offsetParent;
      p.style.display = shown ? '' : 'none';
      if (!shown) continue;
      const d = route(at(from!), at(to!), getComputedStyle(to!).getPropertyValue('--side').trim());
      p.setAttribute('d', d);
      root.querySelectorAll<HTMLElement>(`.packet[data-on="${p.dataset.to}"]`).forEach((k) => (k.style.offsetPath = `path('${d}')`));
    }
  };
  new ResizeObserver(draw).observe(root);
  // A node that arrives by moving (a reveal's translate) is measured where it
  // ends up, not where it started.
  root.addEventListener('transitionend', (e) => { if (e.propertyName === 'translate' || e.propertyName === 'transform') draw(); });
  draw();
}
