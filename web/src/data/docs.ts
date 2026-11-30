// The docs: the pages in src/content/docs, in order, and what is made from
// them besides the pages themselves (the Markdown copies, the search index).
// The pages render in pages/docs/[slug].astro and pages/docs.astro.
import { getCollection, render, type CollectionEntry } from 'astro:content';
import { DOC_GROUPS } from '../content.config';
import { SITE, SHORTCUTS, SHORTCUT_TOPICS, INSTALL_STEPS, LEARN, betaNote, type ShortcutTopic } from './site';

export type Doc = CollectionEntry<'docs'>;
export const docPath = (d: Doc | string) => `/docs/${typeof d === 'string' ? d : d.id}`;
const abs = (p: string) => new URL(p, SITE.url).href;

/** Every page, in the order the nav lists them. */
export async function allDocs(): Promise<Doc[]> {
  const docs = await getCollection('docs');
  return docs.sort((a, b) => DOC_GROUPS.indexOf(a.data.group) - DOC_GROUPS.indexOf(b.data.group) || a.data.order - b.data.order);
}

/** The pages by group, for the nav and the index. */
export const grouped = (docs: Doc[]) => DOC_GROUPS.map((g) => ({ group: g, docs: docs.filter((d) => d.data.group === g) }));

/** Markdown as one plain line: for a meta description and the search index. */
export const plain = (md: string) =>
  md
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/^\s*\|?\s*-{3,}.*$/gm, ' ')
    // A mark that wraps a word leaves no space behind (`claude`, was "claude ,").
    .replace(/[`*]/g, '')
    // A quote's or a heading's mark at the start of a line; a > inside text
    // (`<text>`) stays.
    .replace(/^\s*[>#]+/gm, ' ')
    .replace(/[|]/g, ' ')
    .replace(/\s*\(beta\)/g, '')
    .replace(/\s+/g, ' ')
    .trim();

/** The page's first paragraph as a description: its whole sentences while
 *  they fit in about 158 characters, so it never stops mid-sentence. Only a
 *  first sentence longer than that is cut, at a word. */
export function summary(d: Doc): string {
  const first = plain((d.body ?? '').trim().split(/\n\s*\n/)[0] ?? d.data.description);
  if (first.length <= 158) return first;
  let out = '';
  for (const sentence of first.split(/(?<=[.?])\s+/)) {
    if ((out + ' ' + sentence).trim().length > 158) break;
    out = (out + ' ' + sentence).trim();
  }
  return out || first.slice(0, 155).replace(/\s+\S*$/, '') + '…';
}

/** A topic of shortcuts as an id on the page. */
export const topicId = (t: ShortcutTopic) => t.toLowerCase().replace(/[^a-z]+/g, '-').replace(/^-|-$/g, '');

/** The part of /learn a page's film is in, and its name there. */
export const tourOf = (d: Doc) => {
  const part = LEARN.parts.find((p) => p.id === d.data.tour);
  return part ? { href: `${LEARN.path}#${part.id}`, title: part.title } : null;
};

// ---- as Markdown ------------------------------------------------------------

export const installMd = () => INSTALL_STEPS.map(([step, text], i) => `${i + 1}. **${step}.** ${text}`).join('\n');

export const shortcutsMd = (level = 2) =>
  SHORTCUT_TOPICS.map((t) => [
    `${'#'.repeat(level)} ${t}`,
    '',
    '| Shortcut | What it does |',
    '| --- | --- |',
    ...SHORTCUTS.filter((s) => s.topic === t).map((s) => `| ${s.keys} | ${s.does}${s.where ? ` (${s.where.toLowerCase()})` : ''}${betaNote(s)} |`),
  ].join('\n')).join('\n\n');

/** A page's body with what it inserts, its headings `shift` levels down. */
export function docBody(d: Doc, shift = 0): string {
  const body = (d.body ?? '').trim().replace(/^(#{2,})\s/gm, (_, h: string) => `${'#'.repeat(h.length + shift)} `);
  return [
    d.data.insert === 'install' ? installMd() : '',
    body,
    d.data.insert === 'shortcuts' ? shortcutsMd(2 + shift) : '',
  ].filter(Boolean).join('\n\n');
}

/** One page as Markdown, standing on its own. */
export const docMd = (d: Doc) => [
  `# ${d.data.title}${betaNote(d.data)}`,
  '',
  `> ${d.data.description}`,
  '',
  `Source: ${abs(docPath(d))}`,
  `Download: ${SITE.download}`,
  '',
  '---',
  '',
  docBody(d),
  '',
].join('\n');

/** Every page, its title a level under `level`. */
export async function docsMd(level = 2): Promise<string[]> {
  const docs = await allDocs();
  return docs.flatMap((d) => ['', `${'#'.repeat(level)} ${d.data.title}${betaNote(d.data)}`, '', `${d.data.description}. Source: ${abs(docPath(d))}`, '', docBody(d, level - 1)]);
}

// ---- in search ---------------------------------------------------------------

/** Each page of the docs and each of its sections, for ⌘K (data/search.ts). */
export async function docSearch() {
  const docs = await allDocs();
  const hits: { t: string; h?: string; g: string; u: string; x: string; b?: 1 }[] = [];
  for (const d of docs) {
    const { headings } = await render(d);
    const slug = new Map(headings.map((h) => [h.text, h.slug]));
    const [intro, ...parts] = (d.body ?? '').split(/^## /m);
    hits.push({ t: d.data.title, g: `Docs · ${d.data.group}`, u: docPath(d), x: plain(`${d.data.description}. ${intro}`), ...(d.data.beta ? { b: 1 as const } : {}) });
    for (const part of parts) {
      const [head, ...rest] = part.split('\n');
      hits.push({ t: d.data.title, h: head.trim(), g: `Docs · ${d.data.group}`, u: `${docPath(d)}#${slug.get(head.trim()) ?? ''}`, x: plain(rest.join('\n')), ...(d.data.beta ? { b: 1 as const } : {}) });
    }
  }
  return hits;
}
