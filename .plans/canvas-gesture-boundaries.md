# Plan

## Status

in-progress

## Date

2026-10-22

## Issues

None

## Goal

Prevent task moves from handwriting touches and dismiss the PencilKit palette on outside taps.

## Success Criteria

- [ ] Drag and assignment context-menu sources exist only on a visible handle outside the drawing area; existing tab drops and accessible assignment remain usable.
- [x] Outside taps dismiss the active window's palette without swallowing the tapped control; canvas/palette taps and switching canvases preserve drawing/tool interaction.
- [ ] Configured verification, focused simulator interaction checks and source review pass; existing user data preserved.

## Scope

Task row gesture boundaries, per-window picker dismissal, relevant interaction documentation and preview refresh.

## Non-goals

Sync behavior, unrelated redesign, distribution or provisioning.

## Assumptions

A dedicated visible handle outside the canvas is the least ambiguous implementation of the requested long-press source.

## Stop Conditions

- Success: all criteria evidenced on integrated build.
- No progress: two consecutive cycles without evidence.
- Limits: maximum six cycles for this chunk.
- Other: unavailable runtime interaction prevents establishing required behavior; report exact gap.

## Approval Boundaries

- Already-authorized actions: local implementation, build and simulator checks with isolated synthetic data; update normal preview while preserving data.
- Confirmation required: external writes, data deletion, purchases, distribution and scope/limit expansion.

## Steps

Move drag/context source to handle; add window tap filtering; verify controls/drawing/picker/drag; refresh preview.

## Progress

- [x] Inspect drag attachment and window picker ownership.
- [x] Implement bounded gesture sources and outside tap handling.
- [~] Verify and refresh preview.

## Loop State

- Current cycle: 6 / 6
- Last material observation: row-level draggable and context menu include PKCanvasView; picker registry already owns one active canvas per window.
- Next action: verify final accessibility handle; isolated runtime passed canvas long press without task menu, palette blue selection retained palette, outside sidebar tap both opened sidebar and hid palette. Context-menu wrapper hid handle accessibility label, moved semantics to outer wrapper.
- Consecutive cycles without material progress: 0
- Stop or escalation reason: six-cycle limit reached; implementation/build and picker/menu paths verified. Exact long-press diagonal drop and Apple Pencil hardware acceptance remain open; do not mark task done.

## Verification

- [x] `python3 scripts/verify.py`, diff check and Japanese copy review.
- [ ] Isolated simulator: hold/draw canvas, move from handle to tab, palette tool selection, outside background/control tap, reopen and switch canvas.
- [x] Main iPad preview reflects update with existing tasks retained.

## Open Issues

Apple Pencil hardware behavior cannot be established by simulator finger events alone.

Cycle 3 observation: applying accessibility to context-menu image still produced an anonymous runtime anchor. Replaced image/context-menu wrapper with a proper Menu control; tapping provides explicit accessible assignment, while dragging remains restricted to that handle.

Cycle 4: final Menu handle has runtime accessibility identifier and label; configured build/unit phases passed. Straight runtime drag and browser drag did not reach a tab (no assignment observed); tools lack a documented hold-then-diagonal-drop primitive. Do not claim end-to-end drag verified. Continue menu assignment and final picker regression checks, then refresh preview.

Cycle 5: final accessible handle tap opened assignment menu; selecting GestureReview changed sidebar count0→1 and added badge. Final build confirmed palette reopened, switched between two canvases, and outside add/sidebar controls worked while dismissing it. Runtime canvas long press did not expose assignment menu. Final copy lint/hash and diff check passed. Next: refresh normal iPad without changing stored tasks; save proof and stop with drag completion gap explicit.

Final verification: `/private/tmp/canvas-gestures-verify-menu.log` passed build and all38 safety checks. Source review confirms only dragHandle owns TaskDragSourceModifier, taskContent has no drag/context source, window tap recognizer is non-cancelling and excludes canvases/picker. Picker tool selection, canvas switch/reopen, sidebar/add button dismissal and explicit menu assignment verified in isolated app. Normal app reinstalled without data replacement; preview refreshed. No change to storage, undo or CloudKit. The docs wording edit initially hit a shell Python encoding error; rerunning with the bundled Python succeeded.

Main preview runtime confirms original task DB3BF261-B259-4C96-B6C5-66F8BE285745 with new task.drag identifier. Screenshot saved as canvas-gesture-handles.png in task artifact directory. No drawing or assignment events sent to normal app.
