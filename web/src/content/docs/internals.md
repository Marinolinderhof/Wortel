---
title: Under the hood
description: Quit, and it carries on
group: Reference
order: 3
cover: roots
tour: roots
---

The window is what you see. Under it, a small process holds every shell and what it printed. Quit, update or crash: the agents keep working, and the window comes back to them as they are. Wortel is Dutch for root.

## The keeper

The process holding your shells keeps each one’s terminal too: it reads everything a shell prints, whether or not Wortel is open, so the screen and scrollback are always current. It knows nothing about git, sessions or drawing, which is what makes it small enough to trust with outliving everything else.

## What a session costs

Only the terminals on screen are drawn. One out of sight for a minute gives back its screen’s memory and is copied back from the keeper when you select it, so a session costs what you are looking at, not how many you have open. At launch, the session you had selected comes up first and the rest follow behind it.

## The inspector

The inspector belongs to the session, because a shell in your home directory never wants it and one inside a repository always does. Cost tracks the window on screen, never the size of the repository: a collapsed `node_modules` is one row and no work at all.
