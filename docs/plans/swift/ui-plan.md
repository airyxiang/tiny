# DevBox Native UI Plan

## Goals

- Preserve the existing information architecture and keyboard-first workflow.
- Use macOS-native visual language without making the panel feel like a generic settings app.
- Keep the floating panel fast to summon, readable at high information density, and usable without a mouse.

## Shell and layout

The main surface is an `NSPanel` with a material background, 12 pt corner radius,
and a compact title/utility bar. The content is split into two columns:

1. **History column (65%)**: search, type filters, list/cards toggle, clipboard history.
2. **Context column (35%)**: selected item detail, conversions, favorites, and 2FA.

The column split becomes a single-column history view in minimal mode. Detail content
is presented in a sheet or popover when it cannot fit below the history list.

## Visual tokens

| Token | Direction |
|---|---|
| Font | SF Pro for labels, SF Mono for clipboard/code values |
| Color | System semantic colors; blue accent for active actions |
| Surface | `.underPageBackground` plus translucent material for floating overlays |
| Radius | 8 pt controls, 12 pt cards, 14 pt panel |
| Spacing | 8 pt base grid; 12/16 pt section padding |
| Icons | SF Symbols, 16 pt normal and 18 pt title-bar actions |
| Motion | 150–220 ms fades/slides; no motion required for keyboard actions |

## Component boundaries

- `PanelChrome`: title bar, pin, minimal mode, close/utility actions.
- `HistoryBrowser`: search, filter, list/card rendering, selection and keyboard focus.
- `ClipboardRow`: type icon, preview, timestamp, tags, pin state and context menu.
- `DetailInspector`: text/image/file preview and conversion tools.
- `FavoritesSection`: compact list with tag editing and drag destination.
- `MFASection`: expandable codes, countdown, add/edit/delete sheet.
- `SensitiveIndicator`: non-blocking corner alert with clear-clipboard action.
- `DiffSheet`: two-column comparison with line and character-level highlights.
- `ToolStatus`: shared loading, cancellation, empty and error presentation.

## Interaction states

Every asynchronous tool uses four explicit states: idle, running, completed and
failed. Escape cancels a running task when possible. Clipboard rows expose the same
actions through click, keyboard and context menu so no capability is mouse-only.

## Responsive behavior

- 900–1199 pt: fixed 65/35 split, compact row previews.
- 1200 pt and above: wider detail inspector and expanded conversion results.
- Minimal mode: one-column list, search always visible, detail shown only on demand.
- Dynamic Type and larger accessibility text must not clip clipboard content.

## Accessibility and permissions

- All icon-only buttons have accessibility labels and keyboard equivalents.
- Sensitive indicators use both icon and text, not color alone.
- First-run permission messaging explains Accessibility/Input Monitoring and why paste needs it.
- Focus restoration is tested after paste, cancel, dialog dismissal and panel hide.

## Delivery order

1. Stabilize `PanelChrome` and `HistoryBrowser` states.
2. Move detail tools into `DetailInspector` cards.
3. Refine favorites, MFA and settings sheets.
4. Add visual regression snapshots for normal/minimal/dark/high-contrast modes.
5. Tune spacing, typography and animation after interaction parity is locked.
