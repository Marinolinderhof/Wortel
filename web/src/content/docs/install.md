---
title: Install
description: From the download to a running agent
group: Get started
order: 1
cover: icon
insert: install
---

Wortel is one app for Apple silicon and Intel Macs, on macOS 14 Sonoma or later. It is free, and its source is open under the GPL, version 3 or later.

## Updates

Wortel updates itself through Sparkle, from a signed and notarized build. That is why it lives in Applications: from there it can replace itself when a new version comes out. [Settings](/docs/settings) has the switch for updating automatically, and one for beta updates, which come a few days before everyone else’s. Every release and what it changed is on the [changelog](/updates).

## Removing it

Close your sessions, quit Wortel and move it to the Trash. A session left open keeps its shell running, as it does after any quit.

What Wortel kept stays until you remove that too: your sessions in `~/Library/Application Support/Wortel`, worktrees in `~/.wortel/worktrees`, the folders it made for agents in `~/Wortel`, and the skill it gave Claude Code in `~/.claude/skills/wortel`. To uninstall it completely, remove those four.

## What it does not come with

An agent. Wortel runs the one you already use, as it is, with nothing written into its configuration. Install Claude Code, Codex, Pi or another one the way its own site says, then [start it in a session](/docs/agents).

Worktrees, and Changes, History and Files, need git, which comes with Apple’s command line tools. On a Mac without them Wortel says so and opens Apple’s installer for you.
