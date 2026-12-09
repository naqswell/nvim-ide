# Follow-up: Neovim UI/UX polish — 2026-12-09

This is a planned separate stage requested by the user after functional
acceptance. It is not part of the editor-note or Last Turn correctness work and
must not modify or inject anything into stock Plannotator.

Scope:

- visual hierarchy, spacing and typography for Notes, Last Turn, the comment
  form and review controls;
- consistent button/state styling and clearer Running / Completed / New changes
  / pending-delivery states;
- phone-first review of touch target sizes, full-width forms, shortened labels,
  scrolling and layout switching;
- preserve the selected file, cursor, scroll and draft/form state across
  resize, tab and desktop/mobile transitions;
- make Notes and Last Turn discoverable without relying on keyboard shortcuts;
- verify mouse and touch behavior at the tested narrow terminal widths.

Constraints:

- keep the existing renderer and pinned plugin APIs unless a supported gap is
  demonstrated;
- retain large three-row touch targets and text labels;
- no CSS/JS injection into Plannotator; no new agent controller or delivery
  queue;
- run the affected Neovim checks and the separate review again before
  publishing this polish.