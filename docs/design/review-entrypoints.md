# Review entry points and short client paths

Status: design draft, 2026-12-09. Separate from Last Turn correctness and
delivery work.

## Current paths

### Comment on code (desktop)

1. Open the file and save it.
2. Select a line or range.
3. Press Note (`Space n c`, `:ReviewNote`, or the winbar control).
4. Write the comment.
5. Save the form.
6. Open Notes (`Space n n`, `:ReviewNotes`, winbar, or More).
7. Choose or exclude drafts.
8. Press Send N.
9. Confirm the recipient/transport result.

The first five steps are necessary; the Notes round trip is the main avoidable
friction for a person who already knows what to send.

### Review changes (desktop)

1. Open Changes.
2. Open Mode.
3. Choose Working / Staged / Branch / Commits.
4. Select a file.
5. Press Review.
6. On first use, choose an agent.
7. Use the browser review and Send Feedback.

The default case (review current working changes) should not require the Mode
and Commits detour.

### Phone

The same paths additionally compete with tabs, Files, Terminal and the fixed
navigation bars. Notes and Last Turn are available, but the primary action is
often in More rather than on the first toolbar row.

## Short target paths

### Quick comment

- Select code and press **Note**; write and **Save**.
- A visible **Notes N** badge remains the draft inbox.
- `ReviewSend` / `Space n S` (and a large **Send notes** action) sends the
  currently selected drafts after showing the recipient and count.
- Saving still never sends. This is an explicit second action, not a hidden
  auto-send.

### Fast review entry

- A **Review** action on an ordinary file opens the last used comparison
  directly (default: working changes). Changes remains the place to choose a
  different comparison.
- The last explicit comparison is remembered per worktree/session; it is never
  inferred from terminal focus.
- **Last Turn** stays a direct action beside Review.

### Phone

- First row: Review, Notes N, Last Turn, More.
- Selecting code shows Note as a direct toolbar target where space permits.
- Notes opens with **Send N** at the top, then drafts; pending delivery is a
  separate prominent block.
- No Mode/Commits detour for the default review path.

## Non-goals

- Do not auto-send on Save.
- Do not introduce a new task database, controller, delivery queue or browser
  UI.
- Do not modify Plannotator.
- Do not infer a recipient from focus or recency.
- Do not replace Changes; it remains the comparison picker.

## Accepted decisions (2026-12-09, three UX reviews)

- **Review from an ordinary file always opens working changes** (unstaged plus untracked), in stock Plannotator. It does not default to Last Turn and does not reuse a remembered comparison for the file entry. Last Turn is a separate control with its own status. An empty working comparison offers explicit choices instead of hiding Review or silently substituting another range.
- **No Save & Send in the form.** The form has `Save draft` and `Cancel`; Save never sends. Sending is a separate `Send N…` action with a confirmation showing recipient, selected/total count, exclusions and `Code changed` / `Code unavailable` warnings. Send is not the initially selected confirmation action; no send is offered without an assigned agent. Pending delivery shows Retry/Discard, not a new Send.

## Open product choices

1. Phone toolbar packing: `Files` / `Review` / `Notes N` / `More`, with Inbox
   and Last Turn secondary. Designers recommend moving Inbox off the narrow
   first row; this is not yet changed.
2. Whether to add a one-tap per-draft Send later. Current decision keeps the
   batch confirmation.
3. Real-device tap-count and software-keyboard checks remain.

## Implementation slices

1. Notes: Send/Retry at the top, `ReviewSend`, large phone Send notes action.
2. Review: direct Review from the file winbar/mobile toolbar, remembered last
   comparison, no default Mode detour.
3. Last Turn: direct Note already implemented; add the same quick-send path and
   keep patch-file/history actions secondary.
4. Measure/tests: desktop and 24/32/40-column phone checks for tap count and
   target sizes.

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
- Still to validate next: real-device tap-count and software-keyboard checks,
  plus phone toolbar packing for Notes/Last Turn/Inbox.