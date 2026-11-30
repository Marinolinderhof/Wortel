---
title: Start an agent
description: It is one more command in a session
group: Get started
order: 2
cover: settings
tour: start
---

A new session `⌘N` is a shell, with a row of its own in the sidebar. Type your agent’s command, `claude`, `codex` or `pi`, and it runs right there. Any agent runs in Wortel as it is: there is no integration to install per agent.

## In every new session

In Settings `⌘,`, “New sessions start with” takes any command. Type one, like `claude` or `codex`, or pick one of the agents Wortel finds on your Mac from the menu beside it, and every new session starts with it: `⌘N`, `⌥⌘N`, `⌥⇧⌘N`, `⌘O`, a folder’s + and a folder dropped on the sidebar.

Session ▸ New Terminal `⌃⌘N` opens one without it, and only exists while the field is filled. Left empty, a new session is a plain terminal. `wortel new` and the sessions brought back at launch never use it.

## A folder of its own

An agent session that would start in your home folder gets a folder of its own instead, in `~/Wortel`, named for the day: `~/Wortel/2026-11-19/1`, then `2`. Files the agent makes for you are there.

Claude Code asks whether to trust a folder the first time it runs in it, and never remembers the answer for your home folder, so the first one starts in `~/Wortel` itself and asks once. Every one after that is covered by that answer.

When a conversation there turns to a project somewhere else, Claude offers to move the session to it, and once you agree, the same conversation carries on in that folder, with its git. Claude Code learns what it can ask Wortel for from a skill Wortel puts in `~/.claude/skills/wortel`. Edit it and Wortel leaves it alone; delete it and it stays deleted.

## Memory given back

A Claude Code agent that has finished its turn, in a session that has not been on screen for an hour, is ended to give its memory back (130 to 400 MB each), and the shell stays. Select the session and the same conversation is resumed.

One waiting on your answer, with something still running under it, with a prompt typed and not sent, or with Remote Control on, gets eight hours instead. A working agent and the session in front of you are never touched, and neither is an agent in your home folder, where Claude Code would ask again whether to trust it.

## Knowing what it is doing

Claude Code, Codex, Pi, opencode and others tell Wortel when they are working, waiting on you, done or failed, and the sidebar shows it. [How that works](/docs/attention).
