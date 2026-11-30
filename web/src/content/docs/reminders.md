---
title: Reminders
description: Bring a session back to you later
group: Sessions
order: 4
cover: reminder
---

Remind Me brings a session back to you later, at a time you pick, so an agent can run on while you do something else. It is in a session’s menu and the Session menu: in 30 minutes, in 1 hour, in 3 hours, tomorrow at 09:00, on Monday at 09:00, or at a day and time you pick with Custom…. While it waits, the row says when on a small grey line under its name.

When the time comes, the session gets the unread ring and you get a notification, or only a flash of the ring if you are already looking at it. A reminder that came due while Wortel was closed goes off when you open it. A session has one reminder, setting another replaces it, and closing the session ends it.

## From a terminal

| `wortel remind` takes | For example |
| --- | --- |
| A duration | `20m`, `1h` |
| A time on the clock | `15:00`, `3pm` |
| A day | `fri`, `friday 14:00`, `tomorrow 3pm` |
| A date | `2026-12-03 10:00` |

`wortel remind none` cancels it. A day on its own means 09:00.
