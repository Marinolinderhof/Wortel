// /download.md: /download as Markdown, for agents. Linked from the page's <head> as
// rel="alternate" type="text/markdown". Rendered by data/markdown.ts.
import type { APIRoute } from 'astro';
import { downloadMd, markdownResponse } from '../data/markdown';

export const GET: APIRoute = () => markdownResponse(downloadMd());
