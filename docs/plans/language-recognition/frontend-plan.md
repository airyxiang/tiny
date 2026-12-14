# Language and Recognition Frontend Plan

## 1. Document Information

- Requirement: Lazy Chinese/English translation and screenshot text extraction
- Related issue: None
- Author: Codex
- Status: Approved
- Last updated: 2026-07-31

## 2. Requirement Summary

- Goal: Add translation and OCR to the lower-left tool area without doing expensive work while the result area is hidden.
- User: The single local user of this macOS utility.
- Acceptance criteria:
  - Translate selected textual clipboard records between Simplified Chinese and English.
  - Extract text from the currently selected stored image record.
  - Run each operation only while its own section and the tool area are visible.
  - Persist OCR results so repeated selections reuse stored text.
  - Keep OCR and translation as separate, non-chained actions.
- Excluded:
  - Screen capture.
  - Automatic translation of OCR output.
  - Online translation fallback.
  - Additional language pairs.

## 3. Consistency Anchors

- Scope: One new language-and-recognition group with independently collapsible translation and OCR sections.
- Entry point: The existing lower-left conversion area for the selected clipboard detail item.
- Core flow: Select item -> expand eligible section -> load cached result or start local task -> display/copy result.
- Contracts: Local SQLite OCR-result repository, Apple Vision OCR adapter, Apple Translation helper JSON protocol.
- Permission and state: Existing sensitive-content display protection remains authoritative. Hidden, collapsed, stale, or ineligible work must not run or update the UI.
- Errors: Show inline unavailable, download-required, empty-result, and failure states without switching to a remote provider.

## 4. Current State and Change Scope

- Reuse `CalculatorWidget`, the current collapsible conversion style, lazy image payload loading, clipboard content hashes, and sensitive-detail gating.
- Add OCR persistence below the repository/service boundary.
- Add a local Vision OCR adapter and a bundled Swift translation helper.
- Extend detail updates with item identity and content hash.
- Do not change clipboard capture, search, favorites, MFA, or existing conversion semantics.

## 5. Detailed Design

- The group is collapsed by default. Its translation and OCR sections are independently expandable.
- Translation accepts `text` and `url` sources. A Han-character check chooses Chinese-to-English; otherwise English-to-Chinese. A swap control overrides the direction.
- OCR accepts `image` sources. It checks SQLite by content hash before starting Vision recognition and persists both text and empty successful results.
- A generation token guards all completions. Collapsing a section, hiding the widget, or changing source cancels the active process/request where possible and invalidates all late results.
- Result copy is explicit and does not automatically feed translation.

## 6. Contracts and Data Rules

- OCR cache key: image SHA-256 content hash.
- OCR cache fields: extracted text, engine name, engine version, update timestamp.
- Translation helper input/output: one JSON request and one JSON response over stdin/stdout, containing request id, operation, source language, target language, text, status, translated text, and error message.
- Supported translation pair: `zh-Hans` and `en` only.
- No translation result persistence.

## 7. Boundaries, Compatibility, and Errors

- Minimum supported macOS becomes 15 because Apple Translation is required.
- Missing Vision or Translation support produces an inline unavailable state.
- A supported but uninstalled language pair produces a download-required state and uses Apple preparation APIs; it never calls an online service.
- Empty text, unsupported content type, and OCR no-text results are distinct states.
- Existing databases migrate idempotently without rewriting image payloads.

## 8. Acceptance Mapping and Verification

- Visibility gating: unit tests assert hidden/collapsed sections do not call adapters.
- OCR reuse: database and UI tests assert repeated image selection reads the cached result.
- Stale safety: tests switch items before completion and assert the old result is ignored.
- Translation direction: tests cover Chinese, English, manual swap, unavailable, and error states.
- Packaging: compile and exercise the Swift helper, import Vision, and run focused plus full pytest suites.

## 9. Risks and Confirmed Decisions

- Confirmed: The screenshot is an existing, selected database image record.
- Confirmed: Apple local services are preferred on the user's M4 macOS 26 machine.
- Confirmed: Raising the minimum macOS version is acceptable.
- Confirmed: OCR and translation do not chain.
- Risk: Apple language assets may not be installed. Runtime availability and preparation must remain visible to the user.
- Risk: Relevant UI files already contain local uncommitted changes. Implementation must preserve them.

## 10. Review Decision

- Decision: Approved
- Summary: User approved implementation after confirming input scope, local Apple services, personal macOS 26 deployment, OCR persistence, and no OCR-to-translation chaining.
- Conditions: No online translation fallback; do not overwrite unrelated working-tree changes.
- Decision owner: User
- Next action: Implement and verify.
