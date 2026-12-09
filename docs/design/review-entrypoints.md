# Review entry points and short client paths

Status: design draft, 2026-12-09. Separate from Last Turn correctness and
delivery work.

## Current paths

### Comment on code (desktop)

1. Open the file and save it.
2. Select a line or range.
3. Press Note (`Space n c`, `:ReviewNote`, or the winbar control).
4. Write the comment.
5. Save draft.
6. Open Notes (`Space n n`, `:ReviewNotes`, winbar, or More).
7. Choose or exclude drafts.
8. Press Send N.
9. Confirm the recipient, count and changed-code warnings.

The first five steps are necessary; the Notes round trip is the main avoidable
friction for a person who already knows what to send.

### Review changes (desktop)

1. Open Changes.
2. Open Scope.
3. Choose Working / Staged / Branch / Commits.
4. Select a file.
5. Press Review.
6. On first use, choose an agent.
7. Use the browser review and Send Feedback.

The default case (review current working changes) should not require the Scope
and Commits detour.

### Phone

The same paths additionally compete with tabs, Files, Terminal and the fixed
navigation bars. Notes and Last Turn are available, but the primary action is
often in More rather than on the first toolbar row.

## Short target paths

### Quick comment

- Select code and press **Note**; write and **Save draft**.
- A visible **Notes N** badge remains the draft inbox.
- **Send N** (or `ReviewSend` / `Space n S`, or More → **Send notes**) opens one
  confirmation showing the exact recipient, selected/total count and any
  `Code changed` / `Code unavailable` warnings.
- Saving never sends. Without an assigned agent the send confirmation offers
  **Choose an agent…** instead of Send. Pending delivery offers Retry/Discard.

### Fast review entry

- A **Review** action on an ordinary file prefers the current or latest captured
  **Last Turn** for this worktree. The view names it `Last Turn` and exposes a
  direct **Scope** action.
- If no turn has been captured, Review opens **Unpushed**: local commits plus
  staged, unstaged and untracked changes that are not on the branch upstream.
  The base is `merge-base HEAD @{upstream}` (or `@{push}`), so upstream-only
  changes are not included.
- If there is no upstream, automatic Review falls back to **all uncommitted
  changes** with a visible message. Choosing **Unpushed** manually shows
  a `cannot compare` sheet explaining that no upstream exists and offering
  `Uncommitted` or Close.
- Explicit `Working` remains the narrower unstaged-only comparison inside
  Changes. A comparison selected there is never overridden.
- Nothing is substituted silently: the visible title always names the scope. Scope entries carry an explicit **· nvim** or **· Plannotator** suffix, and the browser action is named **Review in Plannotator**, so the surface is visible before selection.
- If the chosen comparison has no changes, Review opens the **Review Welcome**
  sheet with a scope-specific reason instead of disappearing. The same
  explanation sheet appears for an unavailable `Last Turn` and any other empty
  or unusable range.

### Phone

- 24 columns: **Review**, **Notes N**, **More**.
- 32/40 columns: **Files**, **Review**, **Notes N**, **More**.
- Inbox stays in More. Last Turn keeps its name and shows its running state as a
  badge; its toolbar exposes **Scope**, which opens the same Changes list with
  Last Turn, Unpushed, Uncommitted, Working, Staged, Branch and Commits.
- Notes opens with **Send N** at the top, then drafts; pending delivery is a
  separate prominent block.
- No Scope/Commits detour for the default review path; those actions live in
  More.

## Non-goals

- Do not auto-send on Save.
- Do not introduce a new task database, controller, delivery queue or browser
  UI.
- Do not modify Plannotator.
- Do not infer a recipient from focus or recency.
- Do not replace Changes; it remains the comparison picker.

## Accepted decisions (2026-12-09, three UX reviews)

- **Review from an ordinary file prefers Last Turn, then Unpushed, then Uncommitted.** If a current or latest captured turn exists for this worktree, Review opens that Last Turn view with its status and a direct **Scope** action. Otherwise it compares against the merge-base with the branch upstream, including local commits and pending changes. Without an upstream it falls back to all uncommitted changes and says so. An explicit comparison selected in Changes is never overridden. **Unpushed** is a peer of **Last Turn** in the Changes scope picker; it is not duplicated in More or the desktop Git menu. `:ReviewUnpushed` remains a command shortcut. The title always names the scope, so this is a visible default rather than a silent substitution or recency guess.
- **An unusable scope explains itself.** If the user chooses Unpushed without an upstream, Last Turn without a captured turn, Staged with nothing staged, or another empty range, Review opens a sheet that states why nothing can be compared and offers one relevant next action plus Close. It does not show a misleading empty diff or silently swap ranges.
- **No Save & Send in the form.** The form has `Save draft` and `Cancel`; Save never sends. Cancelling with text asks before discarding it. Sending is a separate `Send N…` action with a confirmation showing recipient, selected/total count, exclusions and `Code changed` / `Code unavailable` warnings. Send is not the initially selected confirmation action; no send is offered without an assigned agent. Pending delivery shows Retry/Discard, not a new Send.
- **Phone toolbar packing.** At 24 columns the first row is `Review Notes N More`; at 32/40 columns it is `Files Review Notes N More`. Inbox moves to More, and Scope/Branch/Staged stay in More rather than consuming the default review path.

## Open product choices

1. Whether to add a one-tap per-draft Send later. Current decision keeps the
   batch confirmation.
2. Real-device tap-count and software-keyboard checks remain.

## Implementation slices

1. Notes: Send/Retry at the top, `ReviewSend`, large phone Send notes action. Done.
2. Review: direct Review from the file winbar/mobile toolbar, Last Turn first
   with an explicit Scope action, then Unpushed, then all uncommitted changes.
   Unusable scopes explain themselves. Done.
3. Last Turn: direct Note and the same guarded send path; patch-file/history
   actions stay secondary. Done.
4. Measure/tests: desktop and 24/32/40-column phone checks for tap count and
   target sizes. Done locally; real-device checks remain.

## First slice implemented (2026-12-09)

- `ReviewSend` / `Space n S` / More → **Send notes** sends the selected drafts
  after a recipient/count confirmation; Save still never sends.
- Notes puts **Send N** at the top, before the drafts.
- The ordinary-file winbar exposes **Review** directly when a provider is
  available and the window is wide; the phone toolbar/More already exposes it.
- An empty Review now opens a **Review Welcome** sheet explaining the saved-
  change/draft/send flow, with large `Choose comparison` and `Close` actions;
  it no longer hides Review or silently substitutes another comparison.
- Notes and `ReviewSend` both use the same recipient/count/changed-code
  confirmation; no Send appears without an assigned agent. The form uses
  `Save draft`/`Cancel`, with a discard confirmation when text exists.
- Review from an ordinary file now prefers the captured Last Turn, then Unpushed,
  then all uncommitted changes. Explicit comparisons in Changes keep their exact
  range. Last Turn and Review scopes expose direct actions, and unusable scopes
  open an explanation sheet instead of a misleading empty diff.
- Still to validate next: real-device tap-count and software-keyboard checks.