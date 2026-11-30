// /search.json: what ⌘K searches, on every page (components/Search.astro).
import type { APIRoute } from 'astro';
import { siteIndex } from '../data/search';

export const GET: APIRoute = async () =>
  new Response(JSON.stringify(await siteIndex()), { headers: { 'Content-Type': 'application/json; charset=utf-8' } });
