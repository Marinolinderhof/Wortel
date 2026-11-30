// /docs/<page>.md: one page of the docs as Markdown, for agents, and what
// "Copy as Markdown" on the page copies. Linked from the page's <head> as
// rel="alternate" type="text/markdown". Rendered by data/docs.ts.
import type { APIRoute, GetStaticPaths } from 'astro';
import { allDocs, docMd, type Doc } from '../../data/docs';
import { markdownResponse } from '../../data/markdown';

export const getStaticPaths: GetStaticPaths = async () => (await allDocs()).map((doc) => ({ params: { slug: doc.id }, props: { doc } }));
export const GET: APIRoute = ({ props }) => markdownResponse(docMd((props as { doc: Doc }).doc));
