---
title: The sidebar
description: Colour only when something happened
group: Sessions
order: 1
cover: sidebar
tour: signals
---

Every session is a row, named for its work. The only colour in the sidebar is what an agent reported about itself.

## What the marks mean

| Mark | What it means |
| --- | --- |
| Working | Three small dots in a wave: a turn or a long command is running |
| Needs you | An orange dot: a permission, a question. Also on the Dock and, out of sight, a notification |
| Done | A mint dot: the agent’s turn ended. Your move |
| Failed | A red dot: the turn or the command ended in an error |
| On a branch | A grey line under the name, with a branch mark: a [worktree session](/docs/worktrees) |
| In a folder | Sessions filed together under one name. Folded, it shows the loudest dot inside it |

A dot means what the agent said, not what its screen looked like. [How the agents report](/docs/attention).

## Getting to a session

- `⌘P` goes to a session or a file, and brings back one you closed.
- `⌘1` to `⌘9` jump to a session by its place in the list, and `⌥⌘↑` and `⌥⌘↓` walk it.
- `⌥⇧⌘↓` jumps to the next session waiting for you.
- `⌃⌘[` and `⌃⌘]` go back and forward through the sessions and tabs you were on.

## Keeping it in order

- `⌥⌘R` renames a session, and `⌥⌘P` pins it.
- `⇧⌘U` marks it unread, as if you had not seen it yet.
- `wortel mark <colour>` colours it, and `wortel rename <name>` names it from a script or a hook. [The wortel command](/docs/cli).
- `⌘B` shows or hides the sidebar.
