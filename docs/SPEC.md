# Marge product spec

Status: decisions recorded 2026-09-24 after the first review round. M1 (live data) is implemented.

## 1. Summary

Marge is a macOS menu bar app that monitors the owner's open GitHub pull requests.
It shows, per pull request, whether it is a draft, the state of the Copilot code
review, reviewer approval, CI, auto-merge, and stack membership. It rolls that state
up into the menu bar icon. It polls GitHub at a configurable, rate-limit-aware
interval and can later accept a webhook trigger through a relay.

The driving scenario: an agent opens a pull request, watches CI, and answers review
feedback. The owner wants one signal that says "every other gate has passed, look at
it now" and nothing before that.

## 2. Goals

- Show the status of every open pull request the owner authored in one glance.
- Tell the owner when a pull request needs their own review, and only then.
- Stay within GitHub rate limits with a polling interval the owner controls.
- React quickly to changes when a cheap trigger or a webhook relay is available.
- Later: post macOS notifications for merge success, merge failure, mergeability, and
  needs-your-review.

## 3. Non-goals

- Marge does not review code, comment, or merge. It is read-only in v1.
- Marge is not a general GitHub notifications client.
- Marge does not manage stacks. It detects and displays them.

## 4. Pull requests in scope

Decision: all open pull requests authored by the token owner, in every repository the
token can see, excluding archived repositories.

```
is:pr is:open author:@me archived:false
```

The query is editable in Settings. A later feature adds favorite repositories as an
opt-in filter.

## 5. Per-pull-request state

Every field below has a source in the GitHub GraphQL API (v4) or the REST timeline.
Field names refer to the `PullRequest` object unless noted. The samples come from
real replies captured on 2026-09-24.

### 5.1 Draft

`isDraft`. Drafts stay out of the self-review flow unless the owner enables "Include
drafts". Draft rows sit in the WIP section and show no phase glyph unless drafts are
included in the flow. The merge-status indicator before the Copilot icon shows a
grey pencil for a draft. See 5.5.

### 5.2 Copilot review

Copilot code review appears as a `Bot` reviewer with login
`copilot-pull-request-reviewer` in GraphQL and `Copilot` in REST. It appears in
`reviewRequests` while a review is pending. It submits a `COMMENTED` review whose
body carries the verdict:

```
<!-- ccr-overview-v2 -->

## Copilot review overview

### 🟡 Changes recommended

The updated guidance contains inaccurate claims ...

**Review effort:** Balanced
**Findings:** 2
```

The older body format starts at the `### 🟡 ...` heading with no marker. Legacy
bodies say "Copilot reviewed N files and generated no comments".

| State | Rule |
| --- | --- |
| none | Copilot is not in `reviewRequests` and has no review. |
| requested | Copilot is in `reviewRequests` and no `copilot_work_started` event follows the latest request. |
| in progress | Copilot is in `reviewRequests` and the REST timeline has a `copilot_work_started` event after the latest `review_requested` for Copilot and after its latest review. |
| red | Latest Copilot review heading has 🔴. Not yet seen in practice. |
| yellow | `🟡 Changes recommended`. |
| blue | `🔵 Needs a closer look`. |
| green | `🟢 Approval recommended`. |

`isStale` is true when the latest Copilot review's `commit.oid` is not the head.
`findings` comes from the `**Findings:**` line, `None` maps to 0.
`unresolvedThreads` counts Copilot's threads whose first comment belongs to the
latest review (`comments.pullRequestReview.id`) and that are not resolved. The row
tooltip shows all three.

Observed headings across 131 Copilot reviews: 52 yellow, 52 green, 27 blue, 0 red.

### 5.3 Reviewer approval

- Aggregate: `reviewDecision` (`APPROVED`, `CHANGES_REQUESTED`, `REVIEW_REQUIRED`,
  or null when the repository requires no reviews). Null maps to `none`.
- Per reviewer: `latestReviews` gives each reviewer's latest state. `reviewRequests`
  gives pending requests. Copilot and the pull request author are excluded. A review
  whose `commit.oid` is not the head is marked stale.

The row shows the aggregate glyph. The tooltip lists each reviewer and state.

### 5.4 CI

Source: `commits(last: 1).nodes.commit.statusCheckRollup`. `state` gives the
aggregate. `contexts` gives each `CheckRun` (`status` + `conclusion`) and
`StatusContext` (`state`). `isRequired(pullRequestNumber:)` tells required from
optional checks.

| Marge state | Rule |
| --- | --- |
| none | No contexts. |
| queued | At least one check is `QUEUED`, `WAITING`, `PENDING`, or `REQUESTED`, and none is `IN_PROGRESS`. |
| in progress | At least one check is `IN_PROGRESS`. |
| failed | Any conclusion other than `SUCCESS`, `NEUTRAL`, `SKIPPED`, or status context `ERROR` / `FAILURE`. |
| passed | Every check completed with `SUCCESS`, `NEUTRAL`, or `SKIPPED`. |

Decision: a failed optional check does not block self-review. `blocksMerge` is true
when a required check failed. When the repository marks no check as required, any
failure blocks. The row shows an optional failure in orange and a blocking one in red.

### 5.5 Merge status: auto-merge and the merge queue

`autoMergeRequest` is non-null when auto-merge is enabled. `mergeQueueEntry` is
non-null while the pull request sits in a merge queue, with a 1-based `position`
and a `state` of `QUEUED`, `AWAITING_CHECKS`, `MERGEABLE`, `UNMERGEABLE`, or
`LOCKED`. Both come with the list query at no extra cost.

The row shows one merge-status indicator, `MergeIndicator`, in the slot before the
Copilot icon. The cases exclude each other, in this order:

| Indicator | When | Glyph |
| --- | --- | --- |
| queued | In the merge queue. The tooltip gives the position and state. | `git-merge-queue`, purple; red when the queue cannot merge it |
| auto-merge | Auto-merge is on. | `git-merge`, purple |
| draft | A draft. | `git-pull-request-draft`, grey |
| ready | Open for review with no merge scheduled. | `git-pull-request`, green |

A queued pull request is GitHub's to merge, and its checks run in the queue, so
its phase is "merging" without passing through the other gates. An `UNMERGEABLE`
entry is "blocked".

### 5.6 Mergeability

`mergeable` (`MERGEABLE`, `CONFLICTING`, `UNKNOWN`) and `mergeStateStatus`
(`BEHIND`, `BLOCKED`, `CLEAN`, `DIRTY`, `DRAFT`, `HAS_HOOKS`, `UNKNOWN`,
`UNSTABLE`). `CONFLICTING` blocks and shows a branch glyph. GitHub runs no
`pull_request` workflows on a conflicting branch, so this is the first thing to fix.

### 5.7 Unresolved threads

`reviewThreads` filtered by `isResolved == false` and `isOutdated == false`. The
count shows when non-zero and feeds the "resolved threads" gate.

### 5.8 Stacks

A pull request is in a stack when its `baseRefName` equals the `headRefName` of
another open pull request in the same repository. `StackDetector` links them and
computes a 1-based position from the bottom, the stack size, parent, and children.

Decision:

- **Official**: `gh stack` or Graphite. `gh stack submit` appends this footer to the
  body, and Marge matches `github.com/github/gh-stack` or `GitHub Stacks CLI`:

  ```html
  <sub>Stack created with <a href="https://github.com/github/gh-stack">GitHub Stacks CLI</a> • <a href="https://gh.io/stacks-feedback">Give Feedback 💬</a></sub>
  ```

  Graphite footers link to `graphite.dev`. One marker on any member marks the whole
  stack as official.
- **Unofficial**: any chain found by base branch matching with no marker.

Rows in a stack are indented by position and carry a stack glyph. The tooltip gives
the kind, `position of size`, and how many members are ready. The glyph turns green
when every member of the stack is ready: not a draft, and in the Ready for you
section. `StackInfo.members` lists the whole stack so the rule can check each one.

A pull request above an unready one cannot merge before it, so its row is muted
at 40 percent opacity. `StackDetector.lowestUnreadyAncestor` walks the parent
chain and returns the lowest member that is not ready; every row above it is
muted, and the stack tooltip names it. Sections and counts do not change.

### 5.9 Agent-authored pull requests

Decision: a pull request is agent-authored when any commit's author email contains
the marker `+claude` (for example `bp+claude@example.com`). Source:
`commits(first: 100).nodes.commit.author.email`. The marker is editable in
Settings. The `owner/repo#number` tooltip says when a pull request is agent-authored.

### 5.10 Claude session link

The Claude desktop app keeps one JSON file per session under
`~/Library/Application Support/Claude/claude-code-sessions/`. Each file has the
desktop session id, title, branch, and a `prs` list with the repository, number, and
branch of every pull request the session worked on. The app opens a session from
outside through `claude://claude.ai/epitaxy/<sessionId>`.

`ClaudeSessionIndex` reads every `local_*.json` file on each refresh, off the main
actor, and matches sessions to a pull request:

1. A session whose `prs` list names the repository and number.
2. Otherwise a session on the head branch, unless that session has pull requests
   in another repository.

Open sessions sort before archived ones, then by last activity. When at least one
session matches, the row gets a third line: the session title with an arrow glyph.
It is grey, turns to the primary color with an underline on hover, and opens the
most recent session on click. "+N" after it counts further matches. The context
menu lists every match as "Open in Claude: <title>".

The file format is internal to the desktop app. Parsing is lenient and a file that
does not fit is skipped, so a format change turns the feature off instead of
breaking the menu. The files exist only on the Mac where the session ran.

### 5.11 Tickets and issues in the title

`IssueReferences` finds ticket keys such as `ENG-1707` and issue numbers such as
`#42` in the title. A ticket key links to Linear: the exact link from the body when
it names the key, else the workspace of any Linear link in the body, else the
workspace from Settings. A key with no way to build a link is dropped. An issue
number links to the repository's issue page, and only counts at the start of the
title or after a space or bracket, so `v1.2#3` and `owner/repo#12` do not match.
The links show on the row's third line next to the Claude session, in the same
grey arrow style.

### 5.12 Merge queues

For every repository among the listed pull requests, one GraphQL query with an
alias per repository reads `repository.mergeQueue` for the default branch: each
entry's position, state, `enqueuedAt`, `estimatedTimeToMerge`, and pull request
(number, title, author). The whole query costs one point and joins every list
poll. Entries by the viewer are marked as own. Repositories without a queue, and a
failed query, show nothing.

The list starts with a "Merge queues" block above the sections, one group per
queue: the repository and branch, GitHub's estimate for the queue to clear, then
one line per entry in queue order with its position, a state glyph, number, title,
author, time in the queue, and the merge estimate. Own entries are bold and say
"you"; the number keeps the standard text color. The group title opens the queue
page; an entry opens its pull request. Every line has a tooltip with the full state.

### 5.13 CI fleet

The owner's self-hosted runners are Tart VMs that Tartelet manages, on this Mac
and possibly on other hosts. Marge reads three things (`GitHubActionsFleet`,
`TartClient`):

- Jobs: for each listed repository, `GET /repos/{r}/actions/runs?status=queued`
  and `status=in_progress`, then `GET /repos/{r}/actions/runs/{id}/jobs`. Jobs
  whose labels include the fleet label (default `tartelet`) are kept, queued or in
  progress. A running job's `runner_name` is the runner that runs it. Every GET is
  conditional, so unchanged replies cost no REST budget. The REST budget is
  tracked apart from the GraphQL budget, and the poll pauses under 100 requests.
- Runners: for each repository owner, `GET /orgs/{owner}/actions/runners`. It
  needs a token that may read the organization's self-hosted runners. The `gh`
  token is a classic token, which needs `admin:org` from an org admin, so Settings
  takes an optional runners token: a fine-grained token with read access to the
  organization's self-hosted runners, which an org member can hold. Marge uses it
  for the runner lists only, through a second `GitHubAPI`, and seals it with a
  key in the Secure Enclave (`SecretVault` in `MargeCore`, `RunnersTokenStore` in
  the app; `MARGE_RUNNERS_TOKEN` overrides it, and sample runs never touch the
  vault). The key needs the user's presence: Touch ID, or the login password as a
  fallback. Opening the vault shows the system prompt "read the GitHub runners
  token"; Marge opens it once per launch, on the first fleet poll, and keeps the
  token in memory. A canceled prompt is not repeated until the next launch or a
  Settings change. The sealed token lives in
  `~/Library/Application Support/Marge/runners-token.vault`, readable by the user
  only, as JSON with the enclave's key blob, an ephemeral public key, and AES-GCM
  ciphertext (HKDF over the P-256 agreement). The file holds no secret in the
  clear and needs no keychain, so a new code signature never asks for a password.
  Settings never shows the token; it shows that one is saved, with a Remove button.
  A token that an earlier build kept in the login keychain as "Marge GitHub runners
  token" (`KeychainItem`) moves into the vault on first use and the keychain item
  is removed. The data protection keychain with its own Touch ID access control
  was not an option: it needs entitlements that a self-signed or unprovisioned
  app may not carry, and macOS kills the app. `make signing-cert`
  (`Scripts/make-signing-cert.sh`) still creates the self-signed identity "Marge
  Dev", recorded in `.codesign-identity`, so builds keep one signature. A scripted
  `--dump` without a terminal disallows the prompt and reports the error instead.
  When GitHub refuses
  the organization list (403, or 404 for a user account),
  `GET /repos/{r}/actions/runners` for each of the owner's repositories, which
  needs repo admin. A refusal is remembered for 15 minutes and named in the status
  text with a hint on the token. Runners are kept to the fleet label. Each one has
  a name, `online` or `offline`, and a `busy` flag. Tartelet names runners after
  their VMs, and removes an ephemeral runner once its job ends.
- VMs: `tart list --format json`, filtered to Tartelet's clones. Tartelet stores
  its template name and VM count in its defaults domain `dk.shape.Tartelet`, and
  names clones `<template>-1` … `<template>-N`. A clone that Tart does not list is
  a VM that is not running. Without those settings every local VM with a numeric
  suffix counts.

Spare host (`FleetHost`): a Mac can keep Tartelet's settings without serving the
fleet, so that it can take over later. This Mac is a spare when all three are
true: Tartelet's settings exist, Tartelet does not run, and
`startVirtualMachinesOnLaunch` in `dk.shape.Tartelet` is off or not set. A host
that serves has the setting on. A spare gives no local lanes and Marge does not
run `tart list` for it: no stopped lanes, no local lanes in the lane count, and
no Tartelet check. GitHub keeps the runner of a stopped clone in its list, offline,
until it removes the registration. A spare also leaves out each offline runner with
the name of one of its clones (`FleetHost.fleetRunners`). There is no switch: Marge reads the role at each poll. Settings
shows it in a "This Mac" row, `Spare host` or `Fleet host`, with one sentence on
the reason, and the footer tooltip has a line for a spare host. The rule changes
nothing else:

- Tartelet runs: this Mac serves, whatever the setting is. A spare that takes
  over can run Tartelet with the setting off.
- Tartelet does not run and the setting is on: this Mac serves and its Tartelet
  quit. The lanes show `stopped` and the Tartelet check counts.
- A runner that GitHub lists as online always shows, also with the name of a
  local clone. So does each runner with another name, online or offline.

The rule has two limits. A Tartelet that quits on a host with the setting off
reads as a spare, not as a fault. And if another host registers runners with the
names of this Mac's clones, a spare does not show them while they are offline.

`FleetVM.merge` makes the lanes: the local VMs first, each joined with its GitHub
runner by name, then the runners on other hosts by name. `FleetSnapshot.state`
gives each lane one `LaneState`: `running` a watched job, `busy` (GitHub's flag,
with a job outside the watched repositories), `idle`, `starting` (a local VM is
booted but GitHub lists no runner for it yet, only when GitHub listed at least
one fleet runner, since an empty list may mean an unreadable scope), `stopped`
(a local VM is down), or `offline` (a runner on another host). The
backlog is the queued jobs oldest first, and jobs on runners outside the lanes
are listed apart. The footer shows `2/3 busy · 4 queued`, orange with a backlog
and red when a lane is stopped or offline. Its tooltip lists each lane with its
job and run time or its state, the queued jobs with their wait, and the last
poll's status, which names the runner list's source or GitHub's refusal. The
fleet polls on its own cadence: 30 seconds while the list is on screen and you
are active, 2 minutes otherwise. Settings has a toggle, the label, the `tart`
path, the runners token, the "This Mac" row, and the last poll's status. It keeps
its text short: the details of the sources are in the README.

A click on the footer line opens a "CI fleet" block under the pull requests,
and a second click closes it. The choice persists. The block shows one lane per
runner or VM with its job, a progress bar against the job's typical run time, and
"6 min of ~12 min", or its state word. Then "Waiting for a runner" lists the
queued jobs in order with their wait and "starts in ~4 min". Each line opens
its job on GitHub.

Estimates (`FleetForecast`): `JobDurations` keeps the last 10 run times of each
successful fleet job, keyed by repository, workflow, and job name, with the
median of every job as the fallback for a job without history. The history
comes from the last 10 completed runs of each workflow seen with fleet jobs,
read every 20 minutes through `GET /repos/{r}/actions/workflows/{id}/runs`. The
forecast simulates the fleet: a running job frees its lane after its typical
time minus the elapsed time, at least 30 seconds, an idle lane is free now, a
starting or busy lane frees in 30 seconds, and each queued job, oldest first,
takes the first free lane. Without any history there are no estimates and the
lines show the wait alone.

Health (`FleetHealthTracker`, `FleetHealth`): a lane that stays `stopped` or
`offline` for 5 minutes counts as down. A shorter gap is normal: Tartelet recycles a
lane in a few seconds, and a poll can catch it stopped. When Tartelet is set up on
this Mac and this Mac is not a spare host, Marge also checks that the app with the
bundle identifier `dk.shape.Tartelet` runs, with the same 5 minutes. The first time down of each lane
lives in memory, so a relaunch starts the clocks again, and so does a gap between
polls longer than 5 minutes, such as a sleep; the lane names stay, so a lane the next
poll does not see stays pending. A poll that could not read `tart list` or a runner
list, including one refused repository list in the fallback, keeps each down lane it
did not see as down, but only when the list that had the lane is one it could not
read (`FleetInventory`). A lane from a list that was read and no longer has it is
gone. A runner that GitHub listed stays until a complete runner list. A host that
becomes a spare drops the lanes of its clones at once, also while a runner list is
unread: that list cannot make a lane of them. When no lane is left, Marge posts no
recovery. A Mac without `tart` and a spare host have no local list to miss. A failed job list
does not stop the health check, because the lanes' health does not need the jobs.
While the fleet is degraded:

- The menu bar label ends with a red server glyph and the lanes up of all lanes,
  such as `1/2`. A healthy fleet adds nothing to the label.
- The footer line turns red and ends with `· 1 down 23 h`, timed from the earliest
  down lane, or `· Tartelet down 2 h` when no lane is down.
  Its tooltip lists each fault with its time down.
- The lane line of a down lane shows its time down, such as `stopped 23 h`, also
  before the 5 minutes pass.
- A notification posts (section 8).

`MARGE_SAMPLE_FLEET_DOWN=1` with sample data shows a fleet with one VM stopped for
23 hours. `MARGE_SAMPLE_FLEET_SPARE=1` shows this Mac as a spare host. A failed job list still shows the lanes, without jobs, and the error in the
status text.

Known gaps:

- An incomplete read keeps the down lanes only, so a lane that was up and is not seen
  drops out of the count: `1/2` can show as `0/1` until a complete read.
- While any fault is still inside its 5 minutes, the notification baseline does not
  change. A lane that recovers and goes down again in that time posts no second
  notification. The badge and the footer still show it.

### 5.14 Phase and self-review

`Phase` is Marge's summary of one pull request. In increasing urgency:

| Phase | Rule |
| --- | --- |
| draft | `isDraft` and drafts are not included. |
| working | Checks queued or running, or Copilot requested, reviewing, or stale. |
| waiting for review | Every gate passes and a reviewer has not approved. See below. |
| merging | Every gate passes, the owner has reviewed the head, and auto-merge is on. |
| ready to merge | Every gate passes and the owner has reviewed the head (or self-review does not apply). |
| blocked | A required check failed, changes requested, conflicts, open Copilot comments on its latest verdict, or unresolved threads. |
| needs your review | Every gate passes and the owner has not reviewed the head commit. |

A pull request waits for review when branch protection still requires a review
(`reviewDecision == REVIEW_REQUIRED`), when any review request is open, or when it
has reviewers and none has approved. With no reviewers, nothing is pending.

Self-review gates, each a toggle in Settings:

- Only agent-authored pull requests need my review (default on). Human-authored
  pull requests go straight to "ready to merge" once the gates pass.
- Wait for Copilot review and its comments (default on). Once Copilot has rendered a
  verdict of any color, the gate passes as soon as every comment thread from that
  verdict's review is resolved. Outdated threads count until someone resolves them.
  Threads from older Copilot reviews do not count here. A requested or running
  review waits. "none" passes, because the repository does not use Copilot. The
  color is shown but no longer decides readiness.
- Wait for all threads to be resolved (default on).
- Include drafts (default off).

#### Sections

The list groups pull requests by `ListSection`. Merge intent comes first, then the
phase:

| Section | Phases | Meaning |
| --- | --- | --- |
| Merging | any, when in the merge queue or auto-merge is on | GitHub merges it as soon as its gates pass. The phase glyph still shows whether it waits, is blocked, or merges now. |
| Ready for you | needs your review, ready to merge, merging | Copilot, CI, and merge checks pass, and any reviewer has approved. The owner acts next. |
| Waiting for others | waiting for review | Same gates pass. A reviewer has not approved yet. |
| WIP | draft, working, blocked | Copilot, CI, or the agent are still iterating. Drafts sit here. |

The owner marks a pull request as self-reviewed from the row's context menu. Marge
stores `owner/repo#number -> head SHA` in
`~/Library/Application Support/Marge/reviewed-heads.json`. A new push produces a
new head SHA, so the mark no longer applies. Marks for closed pull requests are
pruned on refresh.

### 5.15 CI quotas

A CI quota is a metered allowance: the minutes one account used of the minutes its
plan includes in one billing period. Every provider maps its data to one shape in
`MargeCore` (`Quota.swift`), so the rules and the UI are the same for all of them:

- `QuotaUsage`: the provider, the account that pays, the minutes used, the minutes
  included (nil when unknown), the minutes billed past the allowance, the period
  start, and the reset time.
- `QuotaReading`: one account's usage, or the problem that stopped the read, with a
  hint to fix it.
- `QuotaBoard`: every provider's readings. Each provider polls on its own and
  replaces only its own readings, so one failed provider keeps the others.

`QuotaUsage.level` is the headroom rule:

| Level | Rule |
| --- | --- |
| critical | Minutes are billed past the allowance, or 90% or more of it is used. |
| watch | 75% or more is used, or the pace so far uses it all before the reset. The pace counts only after the first 3 days of the period. |
| ok | Anything else, including an unknown allowance with nothing billed. |

The footer shows a gauge and the usage nearest its end, by level and then by
fraction, such as `Actions 62%`: secondary at ok, orange at watch, red at critical.
With no usage and a failed read it shows an alert glyph. The tooltip lists every
account, such as `GitHub Actions · acme: 1,240 of 2,000 min (62%), on pace for
2,300, resets Jan 1`, then the last poll's status. At critical the menu bar label
also ends with a red gauge and the percentage. Quotas poll every 15 minutes, and
every 30 seconds until the first pull request list names the accounts. A change
in the accounts starts the next poll within 5 seconds. The poll
skips its turn while the Mac is locked or asleep. `MARGE_SAMPLE=1` shows one account
on pace to run out, one refused, and an Xcode Cloud plan. `--dump` prints each
reading with its level.

GitHub Actions (`GitHubActionsQuota`): the accounts are the owners of the pull
requests' repositories. The enhanced billing platform reports this month's usage
through `GET /users/{user}/settings/billing/usage/summary?product=actions&year=Y&month=M`,
with the UTC year and month, for the
token's own account and `GET /organizations/{org}/settings/billing/usage/summary`
for the others. Marge sums the `minutes` SKUs: `grossQuantity` is used and
`netQuantity` is billed. The month is the calendar month in UTC. The user report
needs the classic `user` scope, which the `gh` token lacks by default: run `gh auth
refresh -s user`, or give the runners token the Plan permission. The runners token
is tried first, only once the fleet poll has opened it, so the quota poll never
prompts. An organization's report needs an owner or a billing manager. No billing
endpoint gives the included minutes, so Marge takes the first of: the Settings
override for the account (`acme=50000`), the plan's minutes from `GET /orgs/{org}`
or `GET /user` (Free 2,000, Pro and Team 3,000, Enterprise 50,000), the minutes
GitHub covered once it bills more (the whole allowance is spent then), the Settings
default, and 2,000. `0` means no allowance. Settings has a toggle and the field.

Xcode Cloud (`AscClient`): Marge runs `asc web xcode-cloud usage summary --output
json` from the `asc` CLI (default `/opt/homebrew/bin/asc`), off the main thread, with
no terminal and a 60 second limit. The reply's `plan` gives `used`, `total` (or
`available` plus `used`), and `reset_date_time` (or `reset_date` as a UTC day). The
period is the month before the reset, and the account is the plan's name. `asc`
reads App Store Connect through an Apple web session, which `asc web auth login
--apple-id EMAIL` creates in a terminal with the password and a two-factor code.
Marge never signs in. A missing or expired session shows as a problem with that
command. Settings has a toggle, off by default, the `asc` path, and the Apple
Account that picks the cached session, blank for the last one.

Known gaps:

- GitHub counts the minutes of public repositories, which are free, in the gross
  quantity, so an account with busy public repositories shows more use than its
  allowance pays for.
- macOS minutes count as reported, without a multiplier against the allowance.

## 6. User interface

### 6.1 Menu bar icon

- The Marge merge glyph, then a glyph and count for each non-empty section: eye for
  Ready for you, two people for Waiting for others, tools for WIP.
- With no open pull requests only the merge glyph shows.
- The glyphs render as template images, so they follow the menu bar's own color.

### 6.2 Pop-down menu

`MenuBarExtra` with `.window` style, 460 points wide by default.

The pop-down window takes the content's ideal size. When the content shrinks, or
after a drag of its edge past the content, AppKit can keep the taller frame and
center the content in it. `MenuView` snaps the window to the measured content
height whenever that height changes, anchored at the top edge, so only the bottom
edge moves. The floating panel does the same through its controller.

Both the pop-down and the panel are resizable by dragging their edges. The width
becomes the list width. The height becomes the maximum list height before it
scrolls, so a taller window shows more rows and a shorter one scrolls sooner. The
window still fits its content when the list is shorter than that maximum. Both
values persist in `UserDefaults`. Minimums: 360 points wide, 120 points of list.
Resizes Marge makes itself, such as fitting to content, never change these values.

- Header: app name, a Status / Repository segmented control, and the same section counts
  as the menu bar item. The control sets how the list groups its rows. Marge stores the choice.
- Empty state: a checkmark, "No open pull requests", and the polling interval.
  While the first fetch runs, a spinner and "Loading pull requests…".
- A "Merge queues" block first, when a listed repository has a queue (5.12).
- Rows grouped under section headers in this order: Merging, Ready for you,
  Waiting for others, WIP. Each header shows its count. Empty sections are hidden. Inside a
  section rows sort by phase (most urgent first), then repository, then number.
- Grouped by repository, each repository is one group, in name order without regard to
  case. The header shows the repository name and its count. Inside a group rows sort by
  section, then phase (most urgent first), then number.
- A click on a header collapses or opens its group. This applies to the status groups, the
  repository groups, the "Merge queues" block, and the "CI fleet" block. A collapsed group
  shows only its header and count. Marge stores the collapsed groups. The menu bar counts
  do not change.
- Row anatomy: stack indent and glyph, the title, then one line per item, each
  with a leading glyph:
  1. The head branch, with a copy button.
  2. `owner/repo#number` with an up-right arrow, then the merge-status indicator,
     Copilot glyph, review glyph, CI glyph, conflict glyph, and unresolved thread
     count.
  3. The Claude session title with an up-right arrow, when a session matches.
  4. One line per ticket or issue named in the title, with a copy button and an
     up-right arrow.
  The phase glyph sits at the trailing edge, and under it the diff stat: lines added
  in green, lines deleted in red, and five boxes split in the same ratio, as GitHub
  draws them. A change under five lines fills one box per line. Every glyph has a
  tooltip with the full state. The branch tooltip names both branches and says when
  the commits are agent-authored.
- Icon rule: a copy button copies the identifier. An up-right arrow marks a line
  that opens something. A line with an action highlights while the pointer is over
  it. A click on it opens its URL, or copies the branch name on the branch line.
- Click opens the pull request in the browser. Click the session line to open the
  Claude session, or a ticket line to open the ticket. Context menu: Open on GitHub, Copy URL, Open in Claude for each
  matching session, Mark as Self-Reviewed or Clear Self-Review Mark.
- Footer: the refresh glyph, the CI fleet line (5.13), error indicator, Settings…,
  Quit. The refresh glyph spins during a refresh and its tooltip holds the last
  refresh time, the API budget with its reset time, and the backoff state. It is
  gray with a healthy budget, orange under 500 points, red under 100.
- Showing the list refreshes at once and switches polling to the active interval.
  See 7.2.

#### Glyphs

Status glyphs are GitHub's [Octicons](https://github.com/primer/octicons) where one
fits, so a state looks the same in Marge and on github.com. SF Symbols fill the gaps.
`Glyph` in the app target names one or the other, and both render as tinted
template images.

| Place | Octicon |
| --- | --- |
| Merge status | `git-merge-queue`, `git-merge`, `git-pull-request-draft`, `git-pull-request` |
| Copilot | `copilot`; `copilot-warning` for yellow; `copilot-error` for red |
| CI | `check-circle-fill`, `x-circle-fill`, `dot-fill` in progress, `clock` queued, `circle` none |
| Conflicts, threads | `git-branch`, `comment` |
| Phase | `eye`, `people`, `clock`, `git-merge`, `check-circle-fill`, `alert-fill` |
| Section counts, menu bar | `eye`, `people`, `tools`; `git-merge` is the Marge glyph |
| Links, refresh, error, empty state | `arrow-up-right`, `sync`, `alert-fill`, `check-circle` |

SF Symbols stay for the review decision, because Octicons has no person glyph that
carries a state, for the stack glyph, because only SF Symbols has the filled and
outline pair that tells official from unofficial, and for the window controls in the
footer and the Settings sidebar.

The SVG files live in `Sources/Marge/Octicons`, pinned to one Octicons release by
`Scripts/fetch-octicons.sh`. AppKit draws them as vectors. SwiftPM copies the folder
into its resource bundle for bare builds, and `make app` copies it into the app's
`Contents/Resources`.

### 6.3 Floating panel

The footer's Detach button opens the same content in a floating panel and closes
the pop-down. The panel:

- looks exactly like the pop-down, because `MenuView` draws the chrome itself in
  both windows: an opaque window background with 10 point rounded corners and a
  hairline border (`PanelChrome`). The pop-down window carries its own dark backdrop
  under the view, so a translucent material looked darker there than in the clear
  panel window; the chrome is therefore an opaque `windowBackgroundColor`;
- floats above other windows (`NSPanel`, level `.floating`) and joins every Space;
- never takes focus from the app in front (`.nonactivatingPanel`). Its hosting view
  accepts the first click, so a click never only wakes the panel;
- moves by dragging anywhere on it, and has no title bar or buttons. Only `MenuView`'s
  drag gesture moves it. AppKit's background drag (`isMovableByWindowBackground`) is
  off: AppKit took the press wherever SwiftUI reported no control under the pointer,
  and a click on a row's badges or empty space could end as a zero-length window move
  instead of opening the pull request;
- follows its content height, like the pop-down, with the top edge fixed;
- remembers its position between launches, and reopens on launch if it was open.
  The frame is saved by hand in `UserDefaults` on every move and resize. AppKit's
  frame autosave is not used: it restores the saved frame lazily on the first show
  of a process, which put the panel at the old position instead of the drop point.
- never sizes itself. Its hosting view reports no intrinsic size, because the
  window otherwise shrank to the unmeasured content at first show, keeping the
  bottom edge and dropping the top. `MenuView` measures its ideal size and fits
  the panel anchored at the top, and the panel stays inside its screen after any
  resize. Fits are instant and guarded against re-entry, and a resize that Marge
  makes itself never asks for another fit; only a user resize does, once it ends.
  An animated fit used to feed its own resize notifications back into a new fit.

The footer inside the panel has an Attach button that closes it. There is never
more than one list window: a click on the menu bar item while the panel is out
docks the panel (`StatusItemClickMonitor`, a local event monitor that swallows the
click, because `MenuBarExtra` would open its pop-down on top). The panel slides
under the status item and the pop-down replaces it, as after a drag to the menu
bar. Both views read the same model.

Dragging also switches between the two:

- Dragging anywhere in the list moves the window. Clicks still reach rows and
  buttons. Releasing the pop-down more than 40 points from where it started opens
  the panel at that spot and closes the pop-down. Releasing closer snaps it back.
- Dropping the panel with its top edge within 16 points of the menu bar docks it: the
  panel slides over 0.25 seconds to the spot where the pop-down last appeared, then
  closes, and the pop-down opens in its place. A watcher on the panel's mouse events
  checks the frame on every drop. A click without movement never docks.
- A whole row opens its pull request: title, badges, empty space, and the phase glyph.
  The links on the third line open their own targets instead.
- Marge records the pop-down's frame each time it shows and keeps it in
  `UserDefaults`, so the slide lands in the right place even after a relaunch. With
  no record at all it aims under the status item, left edges aligned, which is how
  the system places the pop-down.

### 6.4 Presence: menu bar, Dock, or both

A setting decides where Marge shows itself:

- **Menu bar** (default): an accessory app with the menu bar item and no Dock icon.
- **Dock**: a regular app with a Dock icon and no menu bar item. The floating panel
  is the app's window. It opens at launch and whenever the Dock icon is clicked.
- **Both**: the menu bar item and the Dock icon. The Dock icon opens the panel.

Switching applies at once through `NSApplication.setActivationPolicy` and the
`isInserted` binding of `MenuBarExtra`. Dragging the item out of the menu bar in
menu-bar mode moves Marge to Dock mode, so it stays reachable. In Dock mode the
panel has no Attach button and dropping it against the menu bar does nothing.

### 6.5 Settings

Marge is an accessory app and never activates on its own, so a Settings window
opened from the menu would open behind other apps. The Settings button activates
Marge, opens the window through SwiftUI's `openSettings` action, and then makes the
window key, whether it already existed or not.


The window is a sidebar of panes with a detail form, like System Settings. The last
pane stays selected between openings. The title bar is transparent with no title.
Only the sidebar's material extends under it. The sidebar rows and the detail form
respect its safe area, so the window buttons never cover a control. The detail has
no heading, because the selected sidebar row names the pane.

- **General**: start at login (through `SMAppService`, so it also appears under
  System Settings › General › Login Items; needs the bundled app), where Marge
  shows itself, the polling interval, the early-refresh trigger and its last result.
- **GitHub**: the search query, the agent commit email marker, the Linear workspace
  (each applies one second after typing stops, or on Return, by rebuilding the source),
  for ticket links, the CI fleet (toggle, runner label, `tart` path, and the
  read-only runners token, which restarts the fleet poll instead), the Actions quota
  (toggle and included minutes) and the Xcode Cloud quota (toggle, `asc` path, and
  Apple Account), which restart the quota poll, the path to `gh`.
- **Review Gates**: who needs the owner's review, and the gates before a pull request
  is ready for them.
- **Notifications**: one toggle per event and a test button.

## 7. Data acquisition

### 7.1 Authentication

Decision: reuse the GitHub CLI token. Marge runs `gh auth token`. A bundled app has
a minimal `PATH`, so Marge looks in `/opt/homebrew/bin`, `/usr/local/bin`,
`/opt/local/bin`, `~/.local/share/mise/shims`, `~/.nix-profile/bin`, then asks the
login shell with `zsh -lc "command -v gh"`. Settings accept an explicit path. The
token stays in memory and is re-read after a 401. The token needs the `repo` scope
(and `read:org` for organization repositories), which `gh auth login` grants.

### 7.2 Polling design

GraphQL is the primary API. Cost is the number of nodes requested divided by 100,
so nested connections are expensive. Marge uses three tiers. Measured costs come
from real replies.

| Tier | When | Query | Measured cost |
| --- | --- | --- | --- |
| List | Every interval | `search` for up to 100 pull requests with scalar fields: number, title, `updatedAt`, `headRefOid`, `isDraft`, `reviewDecision`, `mergeable`, `mergeStateStatus`, `autoMergeRequest`, `statusCheckRollup.state`. | 1 point |
| Detail | When a pull request's list fingerprint changed, or its cached detail is older than 5 minutes | One query with an alias per pull request (batches of 10): `reviewRequests`, `latestReviews`, `reviews`, `reviewThreads`, `statusCheckRollup.contexts` with `isRequired`, commit author emails, body. | 1 point per pull request |
| Timeline | While Copilot is a requested reviewer | REST `issues/{n}/timeline` with `If-None-Match`. | 1 request, free on 304 |

The fingerprint is `headRefOid | updatedAt | reviewDecision | mergeable |
mergeStateStatus | autoMerge | rollupState | draft`. Check completion does not bump
`updatedAt`, so `rollupState` is part of it. Thread resolution bumps nothing Marge
sees, so the 5 minute detail age covers it.

At 60 seconds with 5 open pull requests the steady state is about 1 point per
minute plus about 5 points every 5 minutes. The refresh glyph's tooltip shows
`remaining of limit`.

Adaptive interval: polling runs at the active interval, default 10 seconds, while
the pop-down or the floating panel is on screen, and at the hidden interval,
default 60 seconds, otherwise. `WindowReader` watches each list window's
occlusion state and reports it to `AppModel.setListPresented`. The first window
on screen restarts the poll loop with a refresh at once. The last window leaving
restarts it without one, so the next refresh waits a full hidden interval. Both
intervals come from one list of choices, 5 seconds to 15 minutes, in Settings.

Idle: after 5 minutes without keyboard or mouse input (`CGEventSource`, no
permission needed), the hidden interval applies even with the list on screen. The
loop sleeps in naps of at most 5 seconds and re-reads the interval each time, so
the first input after idle brings a refresh within 5 seconds, and an interval
change in Settings applies without a restart.

Backoff (`PollingBackoff`): under 500 points left, polls wait at least 5 minutes,
the refresh glyph turns orange, and its tooltip names the current interval. Under
100 points, polls wait for the limit to reset, the glyph turns red, and the feed
trigger skips its extra refresh. `PollingBackoff.level` gives the three levels.

Pause: while the screen is locked or the Mac sleeps (`ScreenLockObserver` on the
`com.apple.screenIsLocked` and sleep notifications), the poll and feed loops skip
their turns. Unlock or wake refreshes at once.

Change trigger (implemented): `GitHubNotificationsFeed` polls `GET /notifications`
with `If-Modified-Since` at the interval GitHub asks for in `X-Poll-Interval`,
normally 60 seconds. A 304 costs no rate limit. Entries of type `PullRequest` that
are newer than the last poll trigger a refresh right away, which costs the usual
one list point plus detail points for the changed pull requests. Observed reasons
on this account are `author` (activity on a pull request you opened, such as a
Copilot review) and `review_requested`. `ci_activity` only appears when GitHub's
Actions notifications are on, so CI completion otherwise waits for the regular
poll. The first poll after launch never replays old activity. Settings has a toggle
and shows the last poll's result.

### 7.3 Webhook

A laptop cannot receive GitHub webhooks directly. GitHub must reach a public HTTPS
URL, so Marge needs a relay. Options, with what to look into:

1. **smee.io** (recommended first). A free relay run by GitHub for local
   development. You create a channel URL at https://smee.io, set it as the webhook
   URL on the repository or organization, and Marge subscribes to the channel with
   Server-Sent Events. No extra process, no account. Trade-off: anyone with the
   channel URL can read the payloads, so Marge uses events only as a refresh trigger
   and never trusts the payload. Look into: whether your organization allows
   webhooks to third-party hosts.
2. **Cloudflare Tunnel** (`cloudflared`). A free tunnel from a public hostname you
   own to a local port. Marge runs a small HTTP listener and verifies
   `X-Hub-Signature-256` with the webhook secret. Trade-off: needs a Cloudflare
   account, a domain, and a `cloudflared` process running. Payloads stay private.
3. **Tailscale Funnel**. Same shape as Cloudflare Tunnel with a Tailscale account.
   Trade-off: needs Tailscale on the Mac and Funnel enabled on the tailnet.
4. **ngrok**. Same shape, free tier gives a random hostname that changes on restart,
   so the webhook URL needs updating.

For all options you need admin rights on the repository or organization to add a
webhook. Events of interest: `pull_request`, `pull_request_review`,
`pull_request_review_thread`, `check_run`, `check_suite`, `status`, `workflow_run`.

The notifications trigger in 7.2 gives most of the benefit without any of this
setup, so Marge implements it first.

## 8. Notifications

macOS notifications through `UNUserNotificationCenter`. They need the bundled app
from `make app`, which has a bundle identifier. The bare executable from `swift run`
logs what it would post under `MARGE_DEBUG=1` instead.

`NotificationPlanner` in `MargeCore` compares the row states of two refreshes and
returns events. `RowStateStore` keeps the last states in
`~/Library/Application Support/Marge/row-states.json`, so a change that happens
while Marge is closed still posts once at the next launch. The very first refresh
ever posts nothing.

| Event | Rule | Default |
| --- | --- | --- |
| Ready for you | A pull request enters the Ready for you section. Leaving and re-entering posts again. | on |
| Stack ready | Every member of a stack became ready. One event per stack. | on |
| Merged / Closed without merging | A pull request left the open list and someone other than the token owner merged or closed it. Marge asks GitHub for the outcome, `mergedBy`, the closing actor from the timeline, and the viewer login, one point per batch of ten. | on |
| Auto-merge stopped / blocked | Auto-merge was on and is now off, or a merging pull request became blocked. | on |
| Blocked | A pull request became blocked. | off |
| CI fleet | The fleet became degraded (section 5.13), another lane went down or Tartelet stopped while degraded, or the fleet recovered. A fault that only lasts longer posts nothing. A fault still inside its 5 minutes, such as a lane still down after a sleep, posts no recovery. It opens the Actions page of the first watched repository. | on |

Each pull request notification carries the pull request URL. Clicking it opens the pull request.
A repeat for the same pull request and kind replaces the earlier banner. Settings has
a toggle per event and a "Send Test Notification" button, which also triggers the
permission prompt.

### 8.1 One instance

A new launch of the bundled app terminates any older running instance with the same
bundle identifier, so `make run`, `make install`, or a double-click in Finder never
leaves two menu bar items. The bare executable has no bundle identifier and is not
affected.

## 9. Architecture

- `MargeCore` (library, no UI): models, `Phase`, `Rollup`, `StackDetector`,
  `StackMarkers`, `SelfReviewPolicy`, `ReviewedHeadsStore`, `ClaudeSessionIndex`,
  `NotificationPlanner`, `RowStateStore`, and the `GitHub` folder:
  `TokenProvider`, `GitHubAPI` (GraphQL + REST with ETag cache), `GraphQL` (queries
  and reply structs), `CopilotOverview` (verdict parser), `Timeline`
  (`copilot_work_started`), `PullRequestAssembler` (replies to model), and
  `GitHubPullRequestSource` (the tiers). All types are `Sendable`. Every rule has a
  unit test, with fixtures captured from real replies.
- `Marge` (executable): SwiftUI `MenuBarExtra`, `AppModel` (`@Observable`,
  `@MainActor`), settings, styles, and `Dump` for `Marge --dump`.
- Persistence: `UserDefaults` for settings, a JSON file for self-review marks.
- Build: SwiftPM plus a Makefile that assembles the `.app` bundle. Xcode can open
  the package directly. No code signing for now; `make app` ad-hoc signs.
- CI: the GitHub Actions workflow is manual-only (`workflow_dispatch`) until further
  notice, to avoid macOS runner charges on the private repository.
- Platform: macOS 15 or later, Swift 6 language mode.

## 10. Milestones

1. **M0 Skeleton** (done): package, models, rules, tests, sample-data UI, docs.
2. **M1 Live data** (done): `gh` token, list, detail, and timeline tiers, rate-limit
   display, `--dump`, refresh on menu open, persisted self-review marks.
3. **M2 Polish** (done): rate-limit backoff, pause on screen lock, drag anywhere.
4. **M3 Fast triggers** (done): notifications endpoint polling. A webhook relay is deferred.
5. **M4 Notifications** (done): macOS notifications for the events in section 8.
6. **M5 Favorites**: opt-in repository filter.
7. **M6 Row actions** (if wanted): context-menu actions that write to GitHub, such as
   enable auto-merge, mark ready for review, or re-request a Copilot review.

## 11. Decisions from the first review

| # | Question | Decision |
| --- | --- | --- |
| 1 | Copilot colors | The emoji in Copilot's `###` heading. See 5.2. |
| 2 | Copilot in progress | The `copilot_work_started` timeline event. See 5.2. |
| 3 | Scope | All open pull requests authored by me. Favorites later. |
| 4 | Auth | `gh auth token`. |
| 5 | Webhook relay | Skipped for now. The notifications trigger in 7.2 comes first. 7.3 stays as reference. |
| 6 | Official stacks | `gh stack` or Graphite footer. Unofficial = base-branch chain. |
| 7 | Agent detection | Commit author email contains `+claude`. |
| 8 | Project format | SwiftPM plus Makefile. |
| 9 | Optional checks | A failed optional check does not block. |
| 10 | Polling | 10 seconds while the list shows, 60 while hidden, both pickers from 5 seconds to 15 minutes. Showing the list refreshes at once. |
| 11 | Row actions | Read-only for now. Write actions are M6 if wanted. |
| 12 | Badge | Needs-your-review plus blocked. |
| 13 | Platform | macOS 15, `com.brianpartridge.MargeApp`, no signing. The identifier was `com.brianpartridge.Marge` until 2026-09-28; Notification Center kept an icon-less record for it, so a new identifier was the fix. `SettingsMigration` copies the old defaults once. |

## 12. Open questions

1. Copilot 🔴: none of the 131 captured reviews has a red heading. The parser
   matches any `###` heading with 🔴. Confirm the heading text if you see one.

Decided 2026-09-24: yellow blocks self-review. The webhook relay is skipped for now.
