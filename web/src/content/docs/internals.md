---
title: Under the hood
description: Quit, and it carries on
group: Reference
order: 3
cover: roots
tour: roots
---

What you see is a window. What does the work is under it, and that part keeps going when the window is gone: quit, update or crash, and the agents carry on. That is the name: wortel is Dutch for root.

## The process under the window

Your shells are not the app’s children. A small process, `wortel-keeper`, holds each one and its terminal: it reads everything a shell prints, whether or not Wortel is open, so the screen and scrollback are always current. It knows nothing about git, sessions or drawing, which is what makes it small enough to trust with outliving everything else.

## The engine

The terminal is Ghostty’s: its parser, its Metal renderer and its glyph atlas, through libghostty. Wortel builds it from Ghostty’s source with two additions, one to keep each terminal whole while the app is closed and one for the system’s mono font. Nothing of Ghostty’s is changed. Its own tabs and splits are not used, since those are Wortel’s, and your `~/.config/ghostty` is never read.

## What a session costs

Only the terminals on screen are drawn. One out of sight for a minute gives back its screen’s memory and is copied back from that process when you select it, so a session costs what you are looking at, not how many you have open. At launch, the session you had selected comes up first and the rest follow behind it.

## Changes, History and Files

Whether they are open is kept per session, because a shell in your home folder never wants them and one inside a repository always does. Cost tracks the window on screen, never the size of the repository: a collapsed `node_modules` is one row and no work at all.
