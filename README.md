# Agentforce Interactive Component (Custom Lightning Type) — Account Selector

A working reference implementation of an **interactive component inside Agentforce chat**: the user
asks for Accounts, an interactive **checkbox selector renders in the conversation**, they tick the
ones they want and submit, and the agent receives those exact Account IDs and runs a downstream
action on them — with the selector's search box pre-filled from the term the user typed in chat.

Built on an **Agentforce Employee Agent** (Agent Script) using an **input/editor Custom Lightning
Type**. The patterns generalize to any "pick from a list inside chat" use case (cases, products,
contacts, approvals, …).

> Built as a forward-deployed engineering exercise. The hard-won lessons — and there were many — are
> written up in `docs/` so the next build is far faster.

## What's here

| Area | Path |
|------|------|
| Apex (DTOs, actions, controller, tests) | `force-app/main/default/classes/` |
| Interactive editor LWC | `force-app/main/default/lwc/upmAccountSelectInput/` |
| Output renderer LWC (display variant) | `force-app/main/default/lwc/upmAccountMultiSelect/` |
| Custom Lightning Types (input + output) | `force-app/main/default/lightningTypes/` |
| Per-user search-term store (Custom Setting) | `force-app/main/default/objects/UPM_Search_Context__c/` |
| Permission set | `force-app/main/default/permissionsets/` |
| Agent (Agent Script bundle) | `force-app/main/default/aiAuthoringBundles/UPM_AccountAgent/` |

## How it works (the short version)

1. The agent action that collects the selection has its **input left unbound** — this is what makes
   the planner render the interactive editor **and wait** for the user. (Bind the input and the
   planner runs the action immediately, with no UI.)
2. Because the input is empty, the editor LWC is **self-contained**: it calls its own `@AuraEnabled`
   Apex to search Accounts and render checkboxes.
3. The chat search term is passed in via a **side-channel** (a cache action → Custom Setting → an
   Apex getter the LWC reads on load), never through the action input — so pre-fill works *and* the
   wait is preserved.
4. On submit, the editor emits `valuechange`; the platform delivers the selected IDs to the action,
   the agent stores them, and a **gated** downstream action processes them.

Full write-ups in **`docs/`**:

- **`EXPLAINER-how-it-works-plain-english.md`** — no-jargon explainer (the "waiter + smart form" analogy).
- **`UPM-GUIDE-interactive-selector-in-agentforce.md`** — conceptual guide: limitations, workarounds, artifacts, decisions.
- **`FINDINGS-interactive-clt-journey.md`** — the full iteration log (every approach tried + root cause) and file inventory.
- **`agentforce-custom-renderers-guide-v5.md`** — comprehensive technical reference for custom renderers/editors.
- **`presentation/`** — two slide decks (plain-English + architectural) with PDF exports.

## Deploy

```bash
# Authenticate your org
sf org login web --alias myorg

# Deploy everything
sf project deploy start --target-org myorg

# Assign the permission set to the user who will use the agent
sf org assign permset --name UPM_AccountAgent_Access --target-org myorg

# Publish & activate the agent
sf agent publish authoring-bundle --api-name UPM_AccountAgent --target-org myorg
sf agent activate --api-name UPM_AccountAgent --target-org myorg
```

Test in **Agent Builder Preview / the Lightning panel** (the CLI can't render chat UI). Try:
*"Find accounts named Acme and process them."*

## Key constraints (read before adapting)

- Interactive editors render **only when the action input is unbound**. Don't pre-seed via the input.
- Instructions must contain the platform's `user_input tool` phrasing or it silently falls back to text.
- Rendering is **probabilistic** and **browser-only testable**. Keep a text fallback.
- The running user needs Apex class access to **every** action + controller, or the agent fails at startup.

## License

MIT — see `LICENSE`.
