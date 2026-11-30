---
title: Worktrees
description: A branch for every agent, no collisions
group: Sessions
order: 3
cover: branches
tour: branches
---

New Worktree Session `⌥⇧⌘N` asks for a branch and opens a session in a git worktree of its own, so several agents can work on one repository without stepping on each other.

From a terminal it is `wortel new --branch <name>`, so an agent can start one too. Add `--from <ref>` to fork the branch from something else.

## What a worktree session does

The session takes the branch’s name, and a branch that already has a worktree opens the one it has instead of failing.

Its row carries a small branch mark, because the name alone cannot tell you: a session named for its branch otherwise reads as an ordinary shell that happens to be called the same thing, and which one you are looking at decided where your last commit went.

## Where a new branch starts

A new branch forks from the repository’s default branch, not from wherever you happen to be standing. Opening one from inside another agent’s worktree would otherwise fork that agent’s half-finished branch, which is a thing you find out about later. Both the dialog and the command let you pick something else to fork from.

## Closing one

Closing it `⇧⌘W` keeps the branch and its work, and `⌘P` brings the session back. An agent that is done can close its own session, and its worktree with it, with `wortel close`.
