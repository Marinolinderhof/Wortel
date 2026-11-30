---
title: When an agent needs you
description: It says so, and one key takes you there
group: Sessions
order: 2
cover: attention
tour: needs-you
---

While you work in one session the others carry on. One that stops for you out of sight sends a notification with the start of its question, and `⌥⇧⌘↓` takes you there. A click on the notification or its row does the same. Answer, and it gets back to work; the dot is gone once you have seen it.

## How the agents report

Agents report their own state through the Program Status Protocol, an open standard a program uses to tell its terminal that it is working, blocked on you, done or failed. Claude Code, Codex, Pi, opencode, crush, Qwen Code, GitHub Copilot CLI and Amp speak it. Wortel listens for the protocol and not for a list of names, so the next agent that speaks it works the day it ships.

## An agent that does not report

It shows no spinner and no turn end. Wortel used to guess those from the title and the screen, and stopped: a guess that is right most of the time is a false alarm the rest of it. A version too old to report is marked in the sidebar with the version it needs.

## What is never done

Nothing is written into any agent’s configuration, and a notification never arrives for the session in front of you.

> A session can ask for you from a script too: `wortel notify <text>` raises it, as a build that finishes might. [The wortel command](/docs/cli).
