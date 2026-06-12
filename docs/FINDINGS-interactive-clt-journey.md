# Interactive Custom Lightning Type in Agentforce — Findings & Iteration Log

**Project:** UPM Account Selector — Agentforce Employee Agent (Agent Script / Atlas planner)
**Org:** a Salesforce dev org, API 67.0. Agent `UPM_AccountAgent`.
**Outcome:** ✅ Working as of **v11** — an interactive checkbox selector renders in chat, the user's
clicks are captured into agent variables, the search box pre-fills from the chat term, and the
agent echoes + processes the selection.

This log records what we tried, what failed, and why — so the customer-facing guide that follows
rests on evidence, not guesswork.

---

## Goal

An Employee Agent that lets a user search Accounts by name, **select** matches via an interactive
multi-select component inside the chat, and feed the **selected Account IDs** to a downstream Apex
action — with the agent echoing the captured selection back.

## The two hard problems (and where each was solved)

1. **Rendering** a custom component in chat (an *output* Custom Lightning Type) — solved at v3.
2. **Capturing** the user's interactive selection back into the agent (an *input/editor* CLT) —
   solved at v10, with search-term pre-fill added at v11.

---

## Iteration log

| Ver | Change | Result | Root cause / learning |
|-----|--------|--------|------------------------|
| v1 | Output CLT: action emitted 3 primitive lists (`accountIds`, `accountNames`, `searchString`) | ❌ Two stacked "Entry 1–5" default-renderer lists | Planner rendered each primitive list with the default renderer; no single object for our renderer to bind to. |
| v2 | Reshaped to ONE object output typed `@apexClassType/c__UpmAccountSearchResult` | ❌ Still default lists | The **apex-class type** isn't what the renderer is registered against. |
| **v3** | Output type token → **`c__UpmAccountSelector`** (the CLT developer name) | ✅ **Custom component renders** | **Proven via `/connect/lightning-types`:** the renderer is registered against the **CLT type id**, not the wrapped apex class. The action output's `complex_data_type_name` must be the **CLT developer name** (`c__<Bundle>`) — NOT `@apexClassType/...` and NOT `lightning__c__...` (that last form errors "Type not found"). |
| v4 | Echo captured selection (typed-names path) | ✅ Works via typed names | Established the deterministic name→ID capture as a reliable baseline. |
| v5 | First input-editor spike (CLT input, seeded value) | ❌ Action ran instantly, empty | Binding the input's value satisfies the planner → it runs immediately, no wait. |
| v6 | Unbound the input to force a wait | ❌ Editor empty / text fallback | Unbinding removes the candidates to display; and instructions lacked the `user_input tool` phrase. |
| v7 | Applied v5-guide fixes: `<targetType>` in meta + `action's user_input tool` phrase; re-bound seed | ❌ Capture not invoked; search output won | A **competing output renderer** (search) satisfied the planner; it never reached the editor. |
| v8 | Made search silent (`is_displayable: False`); editor sole UI | ❌ `REQUIRED_FIELD_MISSING: selection` | Planner called capture **before** search seeded it → input was null. |
| v9 | Gated capture behind a `candidates_ready` flag (correct ordering) | ❌ Capture ran in 194ms, empty | **Definitive:** a **bound** input makes the planner run immediately (no human wait). Pre-seed + wait are irreconcilable for one input. |
| **v10** | **Self-contained editor**: input UNBOUND (empty `value` → planner waits); LWC does its OWN Apex search inside the widget | ✅ **Selection captured from checkboxes** | The bind-vs-wait tension dissolves when the editor needs no pre-seed. This is the unlock. |
| **v11** | Pre-fill the search box from the chat term via a **server-side side-channel** (cache action → custom setting → editor reads at mount) | ✅ **Term pre-fills AND wait holds** | The term reaches the editor via Apex-at-mount, never via the gated input → the wait is preserved. |

---

## Root-cause learnings (the durable takeaways)

1. **Output CLT binding key.** For an Agent Script action output to render via a `LightningTypeBundle`,
   the output's `complex_data_type_name` must be the **CLT developer name** (`c__<BundleName>`).
   The apex-class ref (`@apexClassType/...`) renders through the *default* renderer; `lightning__c__...`
   fails to compile. Verify what's registered with
   `sf api request rest '/services/data/vXX.0/connect/lightning-types'`.

2. **Input/editor CLT requires three things together** (per the Salesforce custom-renderers guide):
   - LWC meta: `<target>lightning__AgentforceInput</target>` **plus**
     `<targetConfigs><targetConfig…><targetType name="c__<Bundle>"/></targetConfig></targetConfigs>`
     (renderers use `sourceType`; editors use `targetType` — mixing them up silently fails).
   - `editor.json` (not `renderer.json`), top-level key **`editor`**.
   - Reasoning instructions must contain the literal phrase **`action's user_input tool`** — without
     it, the platform silently falls back to text collection.

3. **The bind/wait law (the crux).** An interactive input editor renders **and waits** ONLY when its
   action input is **unbound** (`with x = ...`). The moment you bind a value, the planner treats the
   input as satisfied and executes the action immediately (no human pause). Therefore you **cannot**
   pre-seed an editor's value *and* have it wait. The way around it: make the editor **self-contained**
   (it fetches its own data via Apex) so it needs no seed, and pass any context (like a search term)
   through a **separate server-side channel** the editor reads at mount — never through the input value.

4. **One interactive surface per turn.** A competing *output* renderer (e.g. a search result card)
   can satisfy the planner so it never reaches the input editor. Keep the editor the sole UI for the
   capture turn.

5. **Browser is the only real test.** CLI `sf agent preview` is text-only and cannot render or
   exercise a CLT. Agent Builder Preview / the Lightning panel is the source of truth. (Also: known
   limitation W-22250928 — input form fields render as plain text on **script agents over ECv2**;
   does not affect Employee Agents on Lightning Desktop, which is this build.)

---

## Final architecture (v11) — file inventory

**Apex (`force-app/main/default/classes/`)**
- `UpmAccountSearchResult.cls` — output-renderer DTO (parallel id/name lists). *(legacy, still deployed)*
- `SearchAccountsAction.cls` — chat-driven search (legacy output path; not in the v11 topic).
- `ConfirmAccountSelectionAction.cls` — typed-names resolver (legacy/fallback; not in v11 topic).
- `ProcessSelectedAccountsAction.cls` — downstream stub (`Result.confirmationMessage`).
- `UpmAccountSelection.cls` — **input/editor DTO** (`selectedAccountIds`, `selectedAccountNames`,
  + unused candidate fields), `global` + `@AuraEnabled` + `@InvocableVariable`.
- `CaptureAccountSelectionAction.cls` — **the user_input action** (input typed as the input CLT;
  passes the submitted picks through to outputs).
- `UpmAccountSelectorController.cls` — `@AuraEnabled searchAccounts()` (editor's own search) +
  `getRecentSearchTerm()` (reads the cached term at mount).
- `CacheSearchTermAction.cls` — **side-channel**: stores the chat term in the custom setting.
- Tests: `UpmAccountActionsTest`, `CaptureAccountSelectionActionTest`, `UpmAccountSelectorControllerTest`
  (15 tests passing).

**Custom setting (`objects/`)** — `UPM_Search_Context__c` (Hierarchy) + `Search_Term__c` (Text 255).

**LWC (`lwc/`)**
- `upmAccountSelectInput` — **the interactive editor** (target `lightning__AgentforceInput`): own
  search box → Apex search → checkboxes → `valuechange`; pre-fills from `getRecentSearchTerm()` at mount.
- `upmAccountMultiSelect` — original output renderer (display-only; legacy).

**Custom Lightning Types (`lightningTypes/`)**
- `UpmAccountSelectorInput/` — `schema.json` (`@apexClassType/c__UpmAccountSelection`) +
  `lightningDesktopGenAi/editor.json` (→ `c/upmAccountSelectInput`). **The active input CLT.**
- `UpmAccountSelector/` — `schema.json` + `lightningDesktopGenAi/renderer.json` (output; legacy).

**Agent (`aiAuthoringBundles/UPM_AccountAgent/`)** — topic with 3 actions:
`cache_search_term` (side-channel) → `capture_account_selection` (**unbound** user_input editor) →
`process_selected_accounts` (gated on `selection_made`). Active version: **v11**.

**Permission set** — `UPM_AccountAgent_Access` (class access to all action + controller classes).

## Rollback
v10 (editor-only, manual search, no pre-fill) is a saved, inactive `BotVersion`. Restore with
`sf agent activate --api-name UPM_AccountAgent` after selecting v10, if v11 ever needs reverting.

## Related
- `docs/CLT-input-capture-escalation.md` — the escalation doc written before the v10 unlock
  (now resolved; retained for the question history).
