# UPM Guide: Interactive Components in Agentforce Employee Agents

A conceptual guide to building **interactive UI inside agent chat** — where a user clicks, selects,
or fills something in a custom component and that input drives the agent — on an Agent Script
Employee Agent (Atlas planner). It covers what's possible, what the platform constrains, the
workarounds that make it work, the artifacts you'll need, and the decisions to make up front.

This is deliberately **meta-level**. For copy-paste syntax and the exact files in our working build,
see the reference implementation in this repo and `docs/FINDINGS-interactive-clt-journey.md`.

---

## 1. The mental model: two very different jobs

"Custom UI in chat" is actually two separate capabilities. Decide which you need — they have
different artifacts, rules, and limitations.

| | **Output (renderer)** | **Input (editor)** |
|---|---|---|
| Purpose | *Display* structured data as a rich card/list | *Collect* a choice/value from the user |
| User interacts? | No (read-only display) | **Yes** (clicks, ticks, types → flows back to the agent) |
| Triggered by | An action's **output** marked displayable | An action's **input** the planner needs to fill |
| The artifact | `renderer.json` + output LWC | `editor.json` + input LWC |
| Our use | "show the search results" | **"let the user pick which accounts"** ← the hard one |

The headline lesson from our build: **a display renderer cannot capture interaction.** Checkboxes in
an *output* component look clickable but go nowhere — the agent never hears the clicks. Capturing a
selection requires the **input/editor** path. Most of the difficulty lives there.

---

## 2. The single most important constraint (everything follows from this)

> **An interactive editor renders *and waits for the user* only when its action input is left
> UNBOUND. The moment you give that input a value, the planner considers it satisfied and runs the
> action immediately — no component, no waiting.**

This creates a trap: the natural instinct is to *pre-fill the component with data* (e.g. seed it
with search results). But pre-filling = binding the input = the wait disappears. You cannot
pre-seed an editor's value **and** have it wait for the user. Pick a side, and the only side that
works is "don't pre-seed."

**The workaround that resolves it:** make the component **self-contained** — it fetches its own data
(via Apex it calls directly), so it needs nothing pre-fed. The action input stays empty, the planner
waits, the user interacts, and the component hands the result back. Any *context* you still want to
pass it (a default search term, a filter) travels through a **separate server-side channel**, never
the action input (see §5).

---

## 3. Platform limitations to design around

These are real boundaries we hit and verified. Plan for them rather than fight them.

- **You can't both seed and wait** (the §2 rule). Design the component to be self-sufficient.
- **No DOM event bridge from a display renderer.** An output component's events (`valuechange`,
  custom events) have no path back into the conversation. Interaction capture is exclusively the
  input/editor path.
- **The planner decides whether to render, probabilistically.** Rendering and waiting depend on the
  LLM choosing the right tool. You bias it with explicit instructions (a required magic phrase — §6),
  but it's guidance, not a guarantee. Keep instructions tight and the turn uncluttered.
- **One interactive surface per turn.** If the same turn also renders a competing output card, the
  planner can consider the turn "done" and never reach your editor. Don't make it compete.
- **CLI preview can't render components.** `sf agent preview` is text-only. The Agent Builder
  Preview / Lightning panel is the *only* real test. Budget for browser testing every iteration.
- **Surface matters.** Our build targets an **Employee Agent on Lightning Desktop**, which supports
  interactive editors. The same input components are known to fall back to plain text on **script
  agents over Enhanced Web Chat (ECv2)** (platform limitation). Confirm your channel supports input
  CLTs before committing.
- **Type binding is exact and unforgiving.** The token that links an action's output to a custom
  renderer must be the **Custom Lightning Type's developer name** — not the underlying Apex class
  name, and not a `lightning__`-prefixed form. The wrong token silently falls back to the ugly
  default renderer with no error.

---

## 4. The artifacts you need (and why each exists)

A working interactive selector is a **chain** — every link must agree or the component silently
won't render/bind. Budget for all of these:

1. **A typed DTO (Apex class)** — defines the shape the component exchanges with the agent. Must be
   a real, deployable class with the right annotations so both the UI layer and the action layer can
   read it.
2. **A Custom Lightning Type bundle** — the glue. A schema file (binds the type to the DTO) plus an
   **editor** config file (binds the type to your input component). *Input* bundles use the editor
   config; *output* bundles use a renderer config — they are not interchangeable.
3. **The component (LWC)** — the actual UI. For an input component it must: declare itself as an
   **input** target, expose a `value`, fetch its own data, and emit the documented change event when
   the user interacts.
4. **A `user_input` action** — the agent action whose input is typed as the CLT. This is what causes
   the editor to render. Its input is deliberately **left unbound**.
5. **A downstream action** — consumes the captured selection and does the real work, **gated** so it
   only runs once a valid selection exists.
6. **The side-channel (optional but recommended)** — to pass context (e.g. a search term) to the
   component without binding the action input: a small store + a cache action + a getter the
   component reads on load (see §5).
7. **A permission set** — every action class and controller the agent or component touches must be
   granted to the running user, or the agent fails at startup.

Plus the agent definition wiring it all together, and tests.

---

## 5. The side-channel pattern (passing context without breaking the wait)

If you want the component to open *already filtered* (e.g. pre-filled with the name the user typed
in chat), you can't pass that through the action input — that would bind it and kill the wait. The
workaround:

```
User types a name in chat
   → a SILENT action stores the term server-side (a per-user store)
   → the component, when it loads, reads that term back (its own data call)
   → it runs its own search and shows pre-filtered results — and still waits
```

The term reaches the component **out-of-band**, so the action input stays empty and the wait holds.
This degrades gracefully: if the term isn't there, the component just opens blank and the user
searches manually. Use this pattern for any "carry context into the interactive component" need.

---

## 6. Key considerations before you build

- **Do you actually need interaction, or just display?** If you only need a nice card, the output
  renderer path is far simpler and lower-risk. Only take on the input/editor path if the user must
  *act* inside the component.
- **The instruction "magic phrase."** The agent instructions must explicitly tell the planner to use
  the action's user-input tool, in the platform's expected wording. Without it, the platform quietly
  collects the input as plain text and your component never shows. Treat this as a hard requirement,
  not prose.
- **Keep the capture turn clean.** One interactive component, no competing renders, clear "show this
  and wait" instructions. Ambiguity is where the probabilistic planner drifts.
- **Self-contained beats pre-fed, always.** Build components that fetch their own data. It sidesteps
  the §2 trap entirely and is more reusable.
- **Field-name contracts are literal.** The names the component emits must match the DTO field names
  exactly; the agent output names must match the action's returned field names exactly. Most "it
  renders but the data is empty" issues are a name mismatch.
- **Have a non-interactive fallback.** Because rendering is probabilistic and channel-dependent, keep
  a text-based path (user types the selection) working too. It's your safety net and your
  degraded-mode UX.
- **Plan the test loop around the browser.** Each change = deploy → publish → activate → click
  through in Agent Builder. It's slower than CLI; design fewer, higher-confidence iterations.
- **Versioning is your rollback.** Every publish creates an immutable agent version. Keep the last
  known-good one; reactivating it is a one-command revert.

---

## 7. Decision checklist

Before building, answer these:

1. **Display or capture?** (Output renderer vs input editor — §1.)
2. **What channel/surface?** (Confirm it supports input CLTs — §3.)
3. **What does the component need to function?** Design it to fetch that itself (self-contained — §2).
4. **Is there context to carry in?** If yes, plan the side-channel (§5) — never the action input.
5. **What's the downstream action, and what gates it?** (A valid-selection flag — §4.)
6. **Who runs the agent, and do they have access to every class?** (Permission set — §4.)
7. **What's the fallback when the component doesn't render?** (Text path — §6.)

---

## 8. What "good" looks like (acceptance)

- The user expresses intent in chat → the interactive component **appears and waits**.
- The user interacts (selects/fills) and submits → the agent **receives the result** (verify the
  captured values land in agent variables, not an empty payload).
- The downstream action runs only after a valid selection, and the agent confirms what it captured.
- It behaves the same in the real surface (Lightning panel), not just in a happy-path demo.

---

## 9. Where the detail lives

- **Reference implementation** — the working files in this repo (`classes/`, `lwc/`,
  `lightningTypes/`, `aiAuthoringBundles/`, `objects/`, `permissionsets/`).
- **`docs/FINDINGS-interactive-clt-journey.md`** — the full build journey, every failed approach and
  its root cause, and the exact file inventory. Read this if you want the "why" behind each rule
  above, or if something breaks and you need the symptom→cause map.
