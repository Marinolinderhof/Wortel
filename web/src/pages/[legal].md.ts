// /privacy.md, /terms.md: a legal page as Markdown, for agents: the file it
// is written in (src/content/legal), under its title. Linked from the page's
// <head> as rel="alternate" type="text/markdown".
import type { APIRoute, GetStaticPaths } from 'astro';
import { getCollection, type CollectionEntry } from 'astro:content';
import { legalMd, markdownResponse } from '../data/markdown';

export const getStaticPaths: GetStaticPaths = async () =>
  (await getCollection('legal')).map((entry) => ({ params: { legal: entry.id }, props: { entry } }));
export const GET: APIRoute = ({ props }) => markdownResponse(legalMd((props as { entry: CollectionEntry<'legal'> }).entry));
