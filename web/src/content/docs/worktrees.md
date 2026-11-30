---
title: Worktrees
description: A branch for every agent, no collisions
group: Sessions
order: 3
cover: branches
tour: branches
---

A worktree session gives an agent a branch and a folder of its own, so several agents can work on one repository without editing the same files. New Worktree Session `⌥⇧⌘N` asks for the branch.

From a terminal it is `wortel new --branch <name>`, so an agent can start one too. Add `--from <ref>` to fork the branch from something else.

## What a worktree session does

The session takes the branch’s name, and a branch that already has a worktree opens the one it has instead of failing. The worktree is a folder outside the repository, in `~/.wortel/worktrees`, where it cannot be committed by accident. It shares the repository’s history, objects and remotes, so it costs a folder, not a clone.

Its row carries a small branch mark, because the name alone cannot tell you: a session named for its branch otherwise reads as an ordinary shell that happens to be called the same thing, and which one you are looking at decided where your last commit went.

## Where a new branch starts

A new branch forks from the repository’s default branch, not from wherever you happen to be standing. Opening one from inside another agent’s worktree would otherwise fork that agent’s half-finished branch, which is a thing you find out about later. Both the dialog and the command let you pick something else to fork from.

## Closing one

Closing it `⇧⌘W` archives the session: the worktree, the branch and the agent’s conversation are kept, and `⌘P` brings it back. A worktree with nothing in it worth keeping, clean and with its commits already somewhere else, goes to the Trash instead.

An agent that is done can close its own session, and its worktree with it, with `wortel close`.
