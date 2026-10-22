# Decision

## Title

Keep task movement outside handwriting canvases

## Date

2026-10-22

## Status

accepted

## Decision

Attach task dragging only to a visible 44-point handle outside the canvas. The handle is a Menu so a tap also permits explicit tab assignment. Remove row-wide dragging and assignment context menus. Dismiss the active per-window PencilKit picker with a non-cancelling tap recognizer, excluding mounted canvases and the picker frame.

## Context

The user reported accidental task movement while pressing the drawing area and requested outside-tap palette dismissal.

## Alternatives

Whole-card dragging overlaps PencilKit. A root SwiftUI tap gesture cannot reliably distinguish canvas and palette hits or preserve controls.

## Reason

A separate drag source removes gesture competition from handwriting. Per-window picker ownership already supplies the active canvas and prevents dismissal in other windows.

## Consequences

Task movement starts at the handle; tap assignment remains available. Outside button taps still activate their controls. Palette tools and canvas switching remain interactive. Touch gesture checks do not establish Apple Pencil hardware behavior; diagonal hold-and-drop delivery remains unverified with available automation.

## Revisit Conditions

Hardware tests reveal PencilKit tool popover, floating palette, multiwindow or drag gesture regressions.

## Related

- ../.plans/canvas-gesture-boundaries.md
- ../docs/custom-task-tabs-v1.1.md
