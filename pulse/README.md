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

## Load per Mac

A runner-pool runner is named `<role>-<group>-<slot>-<time>-<mac>`, so every
job says which Mac ran it and `machines/usage` can split the load. Jobs run
before that suffix existed count as `inconnu`.

## Not there yet

- The live state of the Macs' background jobs (the list comes from this repo).
- Tests shown by domain.
- Agents that are not Claude sessions writing to Pulse.
