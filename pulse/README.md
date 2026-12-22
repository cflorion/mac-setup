# Pulse

Pulse is the page Florion opens to take the pulse of his projects without
reading agent conversations: what waits for him, what changed, what is
planned, what broke, how the builds and the Macs are doing, how each process
works. One page for every project, read on the phone, in French.

It is a private Claude artifact with its own database. Its address is not
written here (this repo is public): it is in the prompt of the scheduled task
that refreshes it and in the `pulse` skill of Florion's account.

## Who writes what

| Source | Writes | How |
| --- | --- | --- |
| `collect.py` | builds, checks, durations, deploys, scheduled workflows, Mac load, the Macs and their background jobs | no AI: `gh api` and this repo's files |
| the refresh session | cloud scheduled tasks and their last run, plain release notes from recent commits, what a new check verifies, new documents | follows `REFRESH.md`, a few times a day |
| agents at work | where they are, step by step, while they work; what they changed, decided, put off or need from Florion | the `pulse` skill: at the start of a task, at each step, when they stop to wait for him, and at the end |
| Florion | answers to the cards, ideas, a line he removes | in the page |
| the Mac where Pulse is installed as the server | what runs there right now: builds running or waiting, its runners, its background jobs | no AI: the page runs `live.py` every 30 seconds (see "Pulse on a Mac") |

The refresh is one scheduled task, "Mise à jour de Pulse", three times a day.
It always wakes the same thread of the Mac Setup project, which stays
resolved, so no thread is opened per run. The thread was opened by hand on
purpose: a thread started by a scheduled task is deleted with that task. A
run is a short Claude session on Florion's subscription (about three
minutes), which is why it does not run every hour. When no run has passed for
more than thirteen hours, the page says so on its first line.

Rules the page relies on: at most three cards wait for Florion at a time, one
line is one sentence, nothing runs without leaving a line, and a number shown
is a number measured.

## Documents

Every document carries its own `id` (the last part of its path).

- `projects/{pid}`: `name`, `order`, `about`, and `checks`: what each
  automatic check verifies, as `{name, what}` with the workflow's name and one
  French sentence. A refresh adds the sentence of a check that has none and
  never rewrites one. Project ids: the `id` of `projects.json`.
- `items/{id}`: one line of the journal. `project`, `kind`, `title` (one
  French sentence), `at` (ISO time), `state`, and optionally `detail` (one or
  two sentences), `why`, `source`, `link`.
  - `kind: "todo"`: a card for Florion. `ask` is `décider`, `faire`, `tester`
    or `répondre`; `options` are the buttons (three at most). The page sets
    `state: "answered"`, `answer`, `answeredAt`; the agent that acts on the
    answer sets `ackAt`.
  - `news`, `deploy`: what changed for a user of the project.
  - `decision`: what was settled (`why` says why).
  - `later`, `idea`: put off, or thought of (`remind` says when to bring it
    back).
  - `incident`: something broke; `state` is `open` until it is fixed.
    `explains: "checks"` when it is the reason the project's checks are red:
    the health page then links to it as the known cause.
  - `doc`: a document or a mock-up an agent made; `link`, `docType`, `unread`.
- `jobs/{id}`: something that runs by itself. `project`, `source` (`cloud`,
  `github` or `mac`), `name`, `what`, `where`, `schedule` (French words),
  `nextAt`, `last` (`at`, `ok`, `min`, `text`, `url`), `history`, `onFail`.
  A GitHub schedule also keeps its `cron` lines: once `nextAt` is behind us,
  the page works the next hour out from them. `lateMin` is how many minutes
  GitHub usually waits before it starts the schedule (median of the last five
  runs, absent under 30): `nextAt` then counts it in and `nextIsEstimate` is
  true, so the page says "vers 9 h 30" instead of an hour nothing runs at.
- `health/{pid}`: `level` (`alert`, `watch`, `ok`, `none`), `headline`,
  `failing`, `workflows` (success rate, median duration, daily series),
  `days`, `deploys`.
- `machines/usage`, `machines/macs`: self-hosted runner load over seven days,
  and which Mac holds which post (`posts.txt`).
- `processes/{id}`: how something works, as numbered steps; a step may carry
  a `weak` remark.
- `work/{id}`: what an agent is doing now. `project`, `title`, `by`,
  `startedAt`, `state`, `updatedAt` (the agent's last sign of life: the page
  cannot see when a document was written, so the agent writes the time it
  read from the clock), `endedAt`, `result`.
  - `steps` is the agent's list of steps, plain sentences, seven at most, and
    `step` the number of the one in progress, counted from 1. A step change
    is one small write (`step`, `updatedAt`).
  - `state: "running"` means the agent is working right now. The page greys
    the line after thirty minutes without a write and drops it after six
    hours.
  - `state: "waiting"` means the agent stopped to ask Florion something;
    `waiting` says what he must do, in one sentence. The page shows it on top
    of "À toi", without buttons: the answer goes in the agent's conversation
    (`thread` is its title, `link` its address when the agent knows it).
  - `state: "done"` as soon as the agent's own work stops, before its last
    message.
  - `dismissedAt` is written by the page when Florion removes a line; a newer
    `updatedAt` brings it back.
- `seen/*`: written by the page (what Florion has opened).
- `live/{mac}`: what runs now, written by Pulse installed on that Mac and by
  nobody else (`gloss`, `retro`, `mat`). `at` is when the Mac last wrote;
  `sig` changes when anything else in the document does.
  - `builds`: the runs GitHub has not finished in the repos of
    `projects.json`: `project`, `workflow`, `state` (`running`, `waiting`),
    `since`, `macs` (the Macs its jobs run on, `github` for GitHub's own
    machines), `running` and `waiting` (jobs), `waitsFor: "mac"` when a
    waiting job asks for one of the Macs. `others` counts the builds this
    Mac runs for any other repository: counted, never named.
  - `runners`: `total`, `busy`, `state` (`running`, `paused`, `degraded`,
    `stopped`) and `mode` of runner-pool on that Mac.
  - `jobs`: the LaunchAgents of that Mac as its automations page last saw
    them: `count`, `bad` (name and state of the failing ones), `at`.
  - `github`: `ok` and `at` of that Mac's last reading of GitHub; `errors`:
    what the script could not read (`name`, `runners`, `jobs`, `github`).
  - `app`: the pace of the window that writes, to check that the feed holds
    while it is hidden: `since` (when the window loaded), `reads` (readings
    since then), `hidden` (those made while the window was hidden).
  - Instead of all that, `asks` (`allow`, `denied`, `off`) when the app of a
    Mac meant to speak may not read it, or `down` (a code) when its reading
    fails twice in a row. A failed reading says what helps to mend it and nothing else:
    `exit` (the script's exit code), `errno` (the system error's number when
    Python could not open the script: 2, no such file, the Mac's checkout
    predates `live.py`; 1 or 13, the app may not read the folder), `kind`
    (the name of the Python error, never its text), or `why` (the app's own
    words for a refusal, paths removed).
  - Before the script has answered once, the app takes the Mac's name from
    its host name (`mac-<name>`, set by `make name`), which it may read once
    allowed. `live/app` carries `asks` and `down` for a server whose name is
    not known yet: before its first permission, or under another host name.
  - The page calls a feed silent after seven minutes without a write. It
    says so for a Mac that holds a post in `posts.txt` (`machines/macs`); a
    Mac that holds none, a laptop, may sleep without a word.

## Running it by hand

```sh
python3 pulse/collect.py --out ~/pulse-out          # about two minutes
python3 pulse/plan.py --out ~/pulse-out --listing health=… --listing jobs=… --listing machines=…
```

`collect.py` needs `gh` signed in with read access to the repos of
`projects.json`. `plan.py` pairs each document with the version the database
holds (a write to an existing document is refused without it) and writes the
`files` argument of each write call.

## The page

`page/src/` is the page itself: `body.html`, `style.css` and `app.js`, with
no framework and no build tool. `page/build.py` joins them into
`page/app/index.html`, the one file the artifact serves. To change the page,
edit `src/`, run `python3 pulse/page/build.py`, then publish that file as a
new version of the Pulse artifact (the `pulse` skill has its address). The
page reads the database and writes only what the person does in it: an
answer to a card, an idea, what was seen, a line removed. What is on screen
is painted again only when its text changes; ages ("actif il y a 3 min") move
once a minute.

## What the page reads live

Once Florion has allowed it (the question comes with his first tap on "Mettre
à jour maintenant", never when the page opens), the page asks Claude itself
for the cloud scheduled tasks, every two minutes while it is on screen, and
lays what it gets over the `jobs` documents that carry the same `triggerId`:
the next run, a pause, a run started since the last refresh. It keeps hours
and states only, never a task's instructions, and writes none of it to the
database. The button fires the "Mise à jour de Pulse" task, found through its
`jobs` document, and writes `seen/refresh-asked` so that a second tap within
ten minutes does nothing. The artifact declares the `mcp` capability for the
`Claude Code Remote` connector with two tools, `list_triggers` and
`fire_trigger`: add a tool there before the page calls it.

## Pulse on a Mac

The same page, installed as an app from the Claude desktop app ("Install as
app" in the artifact's menu, or the button at the bottom of "Macs et builds"),
gets a window of its own and a Dock tile that counts what waits for Florion.
It is one app with two roles, and a new install asks which in its window:

- **Reader**, on any Mac: it shows Pulse, like the phone. It runs nothing,
  asks for no permission and writes nothing about the Mac.
- **Server**, on the one Mac that stays on (Gloss): once Florion allows it,
  it also says what runs on that Mac, for every reader.

The answer is kept in the app (`pulse-role` in its storage: `reader` or
`feeder`; a Mac that spoke before counts as `feeder`), and both ways back are
at the bottom of "Macs et builds" in the app's window. "Ce Mac lit seulement"
stops the readings and deletes what that Mac wrote in `live/`.

The server runs one command, always the same, every 30 seconds:

```sh
/usr/bin/python3 ~/code/mac-setup/pulse/live.py
```

`live.py` (no AI, standard library, system Python) prints one line of JSON:
the builds GitHub has not finished and the Mac each runs on, this Mac's
runners, its background jobs. It reads runner-pool's own state files, the
last snapshot of the automations page and GitHub, once a minute, with the
mark GitHub gave each page last time: while nothing moved, GitHub answers
"not modified" and counts nothing against the hourly limit. Those marks are
the one file it writes, `~/.local/state/pulse-live/github.json`. It never
lists processes, and prints no path, token, log or error text. `--pretty` shows the
same answer readably; `--no-github` skips GitHub.

The page rebuilds that answer field by field, then writes it to
`live/<mac>` when its `sig` changed, and every five minutes otherwise. Every
other Pulse, the phone first, reads it: "En ce moment" on the Macs page, the
Macs row of the home page, the builds of a project under its "En cours", the
failing background jobs. No word read from the database, from a connector or
from Claude ever reaches a command: the page has no other command than the
one above.

What to know before relying on it:

- The permission is Claude's own ("full access": run programs, change
  files), asked in the server's window, and it is asked again for every new
  published version of the page. Until Florion allows it again on that Mac,
  the feed stops; the app writes `asks: "allow"` so that the phone says which
  Mac waits. So: change the page rarely, and put what can live in `live.py`
  there (a `git pull` updates it, no permission asked). A reader is never
  asked anything, at any version.
- The feed lives as long as the server's app runs. With its menu bar item
  (the count of what waits, asked with the same permission), closing the
  window only hides it; after a restart of the Mac, the app has to be opened
  again.
- Only a Mac that holds a post in `posts.txt` is missed: the phone says when
  its feed stops, fails or waits for the permission. What the app of a Mac
  without a post says about itself stays in its own window.
- The artifact declares the `desktop` capability, and the page lists the two
  permissions it uses (`full-access`, `menu-bar`) in its
  `claude-artifacts-manifest` tag, written by `page/build.py`.
- A Mac without the app says nothing itself: its builds are seen through
  GitHub by a Mac that has it, its background jobs are not.

## Load per Mac

A runner-pool runner is named `<role>-<group>-<slot>-<time>-<mac>`, so every
job says which Mac ran it and `machines/usage` can split the load. Jobs run
before that suffix existed count as `inconnu`.

## Not there yet

- The background jobs of a Mac where Pulse is not installed (the list comes
  from this repo; their state only from a Mac that runs the app).
- Starting the Pulse app by itself after a restart of the Mac.
- Tests shown by domain.
- Agents that are not Claude sessions writing to Pulse.
