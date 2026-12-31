# NotchNotes

Reading this as: a native macOS scratchpad for quick thoughts while working, with a pure black surface extending from the display edge. ENERGY 1 / RHYTHM 1 / MOTION 2.

## Direction

The owner's reference is the black edge deformation shown when pressing an iPhone side button. The panel grows from a small black tab into a writing surface attached to the display edge. The owner asked for a very minimal interface, pure black background, a permanent scratchpad and additional notes.

## Decisions

| Element | Direction | Reason |
| --- | --- | --- |
| Background | #000000, opaque | The panel should read as a continuation of the black display frame. |
| Text | #EBEBEB; secondary #949494 | Comfortable reading on black, with sufficient contrast for secondary controls. |
| Accent | White insertion point and a short grey grip | The writing position and the point where the panel opens deserve attention. |
| Typography | macOS system font, 16 pt document by default, adjustable from 12 to 32 pt; 13 pt controls | Familiar text editing and legibility in a compact panel. Scale headings, code, spacing and task targets together, preserving the Markdown source, selection and undo. |
| Composition | One content region switches between editor and note tiles; title and actions stay on one top row | Selecting another note uses the same edge surface without covering the desktop. |
| Spacing | 28 pt editor inset; compact top row | Give text breathing room without adding separate containers. |
| Shape | Rounded inner corners with small shoulders joining the screen edge; surface sized by the actual window, editor mounted in an overlay | The edge extrusion is the product's identity motif. The fixed editor must not enlarge the collapsed root or crop its curves into a rectangle. |
| Collapsed tab | Native button with a 2 × 22 pt grip: 0.58 gray normally, 0.94 on hover and white on press; 100 ms ease-out hover fade | Show the available action without shifting the narrow target, detaching the black surface or adding decorative motion. Hover and click follow the same curved silhouette, even while the app is inactive. Reduce Motion makes feedback immediate. |
| Motion | Up to 240 ms ease-out opening and 200 ms ease-in/out closing; text opacity follows the actual frame; immediate pointer-driven resize | Respond promptly to opening, then decelerate into the writing surface. Reversals use the remaining distance, typing works during opening, and the grip returns only when fully collapsed. Resize completion preserves focus. Reduce Motion sets the final frame immediately. |
| Panel size | Default 380 × 520 pt, minimum 320 × 280 pt; upper/lower/inner border and corner dragging; double-click resets | Adapt the writing area to the task while retaining attachment to the display. Save width and height between launches; relax the minimum on small displays. |
| Display bounds | Physical outer display edge; opposite visible edge and 24 pt vertical margins where space allows | Keep the tab connected to the frame and content clear of the menu bar and bottom Dock. A Dock on the attachment side may be covered. |
| Size commands | Native menu actions and Option+Command+= / - / 0 | Make the same resize/reset operation available without pointer precision or extra permanent toolbar buttons. |
| Native menus | Shared commands in View and the status menu, checked side/pin state and action-specific mode titles; Command++ / - / 0 for text | Make toolbar actions discoverable from the keyboard, show current state, and disable panel commands while deletion awaits confirmation. |
| Controls | Quiet AppKit buttons and relevant SF Symbols; native menu bar and Settings | Preserve keyboard behavior; plus creates, pin keeps open, chevron toggles the collection or retracts the panel. |
| Markdown | Live formatting in the native editor; source markers appear on the active line | Keep writing central and retain the exact Markdown source, caret and native undo. Eye/pencil opens an optional reading view; source remains available by shortcut. |
| Tasks | Native checkbox behavior with a white and gray face, 22 pt row | The square communicates the task state. Click and Command+Return update the original task marker. No extra toolbar or accent color. |
| Active task | Reveal the literal prefix and remove the checkbox on the selected line | Tasks follow the same editing gesture as headings and inline formatting. The source remains directly editable. |
| Slash menu | Eight named block commands next to the caret, with a quiet selected row | Offer Markdown discovery where writing happens. Filtering and keyboard selection avoid a permanent formatting bar. No separate window or focus transfer. |
| Toolbar options | Reading and collapse buttons hidden initially; independent switches in native Settings | Keep writing, note switching and pinning close at hand. Optional controls remain available without adding a permanent settings button. |
| Settings window | Native window, semantic colors and checkboxes; follows macOS light/dark appearance; Escape closes | Keep the utility window familiar and legible in the system appearance while retaining the owner's black writing surface. |
| Note picker | Title button with a 34 pt trailing chevron slot toggles the in-panel collection; same rectangular feedback as action buttons | Match neighboring hit areas and spacing. Plain-text title identifies the note; “Заметки” identifies collection mode. No system popup. |
| Note tiles | Two equal columns, 10 pt gap, 144 pt height; one column below 280 pt | The user requested tiles to scan note titles and excerpts. Equal sizes keep the compact collection predictable at RHYTHM 1. Scroll long collections vertically. |
| Tile hierarchy | 13 pt semibold title, 12 pt grey excerpt, near-black fill and 8 pt corners | The title identifies the note; the excerpt distinguishes similar titles. A single container defines the selectable area without a second panel frame. |
| Tile states | Light outline on the current note, separate bright keyboard focus, quiet hover/press fill; small sibling pin action with outline/filled SF Symbol | Keep current selection distinct from keyboard navigation; pinning should not open the note. A filled pin marks its real saved state. Scratchpad has no pin action. |
| Tile actions | Native context menu with pin/unpin and confirmed deletion; right-click or Shift+F10 | Keep destructive deletion away from the direct tile action while preserving native mouse and keyboard access. Scratchpad has no context menu. |
| Pinned order | Permanent scratchpad first, then pinned notes, then other notes; stable order within groups | Keep frequently used notes near the top. Persist pins without changing note text, dates or selection; retain controls and focus while reordering. |
| Browsing | Keep editor mounted during browsing and collapse; 120 ms opacity on entering collection or reading, immediate removal | Preserve caret and native undo when returning to the same note. Brief feedback identifies a mode change without moving text. Hidden controls cannot edit, select, activate tasks or request focus. Reduce Motion also disables these fades. |
| Control states | Selected fill for collection/reading/pinning, 100 ms toolbar hover, key-window focus outline; brighter boundaries with Increase Contrast | Distinguish state, hover and keyboard focus. Keep press feedback immediate and suppress the focus outline when the window is inactive. Disabled native controls follow the SwiftUI enabled state. |
| Preview typography | System headings, body at 16 pt, monospaced code, underlined links | Express the document hierarchy and distinguish code and destinations without extra color or containers. |
| Theme | Fixed black | Explicit user direction and the display frame metaphor. |

## First prototype

Default edge: right; left available from the menu bar. Click the edge tab or press Control+Option+Space to toggle. Escape retracts. Clicking another application retracts unless pinned. The permanent scratchpad cannot be deleted. Additional notes use their first nonempty line as the title. Notes save locally to Application Support.

No app artwork has been designed. The menu bar uses the app name until an icon direction is chosen.

## Apple guidance

Reviewed Apple's [Motion](https://developer.apple.com/design/human-interface-guidelines/motion), [Pointing devices](https://developer.apple.com/design/human-interface-guidelines/pointing-devices), [Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons), [Typography](https://developer.apple.com/design/human-interface-guidelines/typography), [Menus](https://developer.apple.com/design/human-interface-guidelines/menus) and [Settings](https://developer.apple.com/design/human-interface-guidelines/settings) guidance. Motion and pointing-device guidance was re-read for the tab correction: feedback is brief, useful and restrained, keeps the standard macOS pointer, and does not scale or add shadows in the narrow edge area. The changes also apply interaction during motion, bounded resizing, remembered size, native keyboard menu actions and states, text enlargement to 200%, press feedback, visible focus and system accessibility preferences. The custom black edge surface remains the owner's explicit direction; this is not a claim of a complete platform accessibility audit.
