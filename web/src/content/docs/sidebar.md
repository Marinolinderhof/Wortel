---
title: The sidebar
description: Colour only when something happened
group: Sessions
order: 1
cover: sidebar
tour: signals
---

The sidebar is where you switch work: every session is a row with a name, and the only colour in it is what an agent reported about itself. A glance says which ones are working and which one needs you.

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

## Names and folders

A session is named for its work: it takes the title its agent gives the conversation, and a name you type with `⌥⌘R` stays.

Put a slash in a name and what is before the last slash becomes a folder: `shop/checkout` is the session checkout in the folder shop. A folder sorts by recent activity, date created, name or by hand, from Sort By in its “…”. Names, folders and the selection come back on launch.

## Getting to a session

- `⌘P` goes to a session or a file, and brings back a worktree session you closed.
- `⌘1` to `⌘9` jump to a session by its place in the list, and `⌥⌘↑` and `⌥⌘↓` walk it.
- `⌥⇧⌘↓` jumps to the next session waiting for you.
- `⌃⌘[` and `⌃⌘]` go back and forward through the sessions and tabs you were on.

## Keeping it in order

- `⌥⌘P` pins a session.
- `⇧⌘U` marks it unread, as if you had not seen it yet.
- `wortel mark <colour>` colours it, and `wortel rename <name>` names it from a script or a hook. [The wortel command](/docs/cli).
- `⌘B` shows or hides the sidebar.
