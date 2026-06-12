# Custom Renderers for Agentforce: How-to and Troubleshooting Guide

This guide walks you through building, deploying, and debugging custom Lightning Web Component (LWC) renderers that display structured action output inside Agentforce chat. The wiring is the same regardless of agent type (Service Agent or Employee Agent) and surface (Enhanced Web Chat v2 or the in-org Lightning Agentforce panel) — those are independent dimensions discussed below.

It assumes you're comfortable with LWC, Apex, Flow, and the `sf` CLI. The work spans the LWC plus several pieces of metadata that need to agree, and an LLM planner that decides at runtime whether to render your widget. This guide explains how the pieces connect and how to verify each one.

## Table of contents

1. [How the renderer chain works](#how-the-renderer-chain-works)
2. [The mental model: the binding chain](#the-mental-model-the-binding-chain)
3. [Legacy Agent vs Agent Script Agent: which one are you on?](#legacy-agent-vs-agent-script-agent-which-one-are-you-on) — and the [independent dimensions](#independent-dimensions-agent-type-and-surface) of agent type and surface
4. [The five-file contract](#the-five-file-contract)
5. [Before you start: gather context](#before-you-start-gather-context)
6. [End-to-end order of operations](#end-to-end-order-of-operations)
7. [Steps 1–3: Common to both paths](#steps-13-common-to-both-paths)
8. [Legacy Agent wiring: Steps 4–6](#legacy-agent-wiring-steps-46)
9. [Agent Script Agent wiring: Step 5-DSL](#agent-script-agent-wiring-step-5-dsl)
10. [Step 7: Preview before deploy](#step-7-preview-before-deploy)
11. [Step 8: Deploy](#step-8-deploy)
12. [Step 9: Permission sets and the run-as-user model](#step-9-permission-sets-and-the-run-as-user-model)
13. [Troubleshooting](#troubleshooting)
14. [Pre-deploy sanity check](#pre-deploy-sanity-check)
15. [Appendix A: Legacy Agent deploy checklist](#appendix-a-legacy-agent-deploy-checklist)
16. [Appendix B: Agent Script Agent deploy checklist](#appendix-b-agent-script-agent-deploy-checklist)
17. [Appendix C: Reference templates](#appendix-c-reference-templates)
18. [Appendix D: Context variables and follow-on actions (ESW v2)](#appendix-d-context-variables-and-follow-on-actions-esw-v2)
19. [Appendix E: JSON-blob pattern (alternative)](#appendix-e-json-blob-pattern-alternative)

---

## How the renderer chain works

An Agentforce agent answers in plain text by default. To display a card, a list, a form, or any structured UI, wire up a custom renderer. The wiring spans five metadata files plus the agent's topic configuration, and all of them have to agree for the LWC to render.

The final decision about whether to render the widget happens in the LLM planner at runtime. The planner emits a `show_command` directive — which causes the chat client to mount the LWC — only when its instructions explicitly tell it to present the structured action output. When the instructions are missing or vague, the planner summarizes the data into prose and the LWC does not render. The `show_command` directive is driven by two pieces of authored content: the topic **action description** and the topic / subagent **reasoning instructions**. See the per-path examples in Step 6 (Legacy Agent) and Step 5-DSL (Agent Script Agent).

---

## The mental model: the binding chain

A custom renderer is the end of a chain that starts at the agent's topic instructions and ends at your LWC's `@api value`:

```
Topic / subagent instructions
    ↓ (planner picks an action and emits show_command for its output)
GenAi action runs
    ↓
Flow or Apex Invocable returns an Apex renderer DTO
    ↓
GenAi output schema declares the field as displayable + maps to a Lightning Type
    ↓
Client resolves c__<lightningType> → LightningTypeBundle → renderer.json
    ↓
LWC mounts with @api value set to the renderer DTO
```

There is no shortcut around any link in this chain. The topic doesn't reference the LWC by name; it references an action. The action doesn't reference the LWC; it produces a DTO of a specific Apex type. The LightningTypeBundle binds that Apex type to a renderer config, and only the renderer config names the LWC. Each link knows about the next one and nothing else.

---

## Legacy Agent vs Agent Script Agent: which one are you on?

There are two ways to wire a custom renderer, and they behave differently enough that you need to know which one you're working with before you start. The path is a *separate* decision from agent type and chat surface — see [Independent dimensions](#independent-dimensions-agent-type-and-surface) below.

| | **Legacy Agent — Builder + GenAiFunction XML** | **Agent Script Agent — Agent Script DSL** |
|---|---|---|
| How the action is declared | `.genAiFunction-meta.xml` + `output/schema.json` | `.agent` file `actions:` block |
| How it's wired into a topic | `GenAiPlannerBundle` XML (`localTopics`, `localActionLinks`, `localActions`) | `subagent` block in the same `.agent` file |
| Where the agent is defined | Bot metadata + `GenAiPlannerBundle` XML | `aiAuthoringBundles/<Bundle>/<Bundle>.agent` file |
| Deploy command | `sf project deploy start` (with agent deactivated for planner changes) | `sf agent validate` → `sf agent publish` → `sf agent activate` |

**How to tell which one you have, in 30 seconds:** look for `aiAuthoringBundles/<Bundle>/<Bundle>.agent`. If it exists for the agent in question and the bot has `<agentDSLEnabled>true</agentDSLEnabled>`, it's an Agent Script Agent. Otherwise — actions wired through `genAiFunctions/` and a `GenAiPlannerBundle` — it's a Legacy Agent.

The first three artifacts (Apex renderer DTO, LightningTypeBundle, LWC) are the same in both. Only the action declaration, the topic wiring, and the deploy workflow differ.

### Independent dimensions: agent type and surface

Two things are commonly conflated with the Legacy Agent / Agent Script Agent decision but are actually orthogonal to it:

**Agent type** — `EinsteinServiceAgent` vs `AgentforceEmployeeAgent`, declared in `<BotName>.bot-meta.xml`. Both agent types are supported by both paths. The only thing the agent type changes for renderer work is the **run-as user**, which determines who you assign the permission set to:

| Agent type | Run-as user | Permset assignment target |
|---|---|---|
| `EinsteinServiceAgent` | The `<botUser>` element in the bot metadata (a dedicated SF user) | Assign to `<botUser>` via `sf org assign permset --on-behalf-of <botUser>` |
| `AgentforceEmployeeAgent` | The logged-in Salesforce user who opens the panel | Assign to actual end users (sales reps, etc.), typically via a Permission Set Group |

Run-as user follows agent type, not authoring style. An Agent Script Service Agent still runs its actions as `<botUser>`; a Legacy Employee Agent still runs as the logged-in user.

**Surface** — where the chat is rendered. Enhanced Web Chat v2 (customer-facing site) and the in-org Lightning Agentforce panel are the two main surfaces. Both surfaces work with both paths and both agent types. Surface mostly affects what you do *after* deploy:

- **Enhanced Web Chat v2:** republish the Embedded Service Deployment and test via "Test Enhanced Web Chat" in incognito.
- **Lightning Agentforce panel:** open the panel on a relevant Lightning page in your org.

The five-file renderer contract, the LWC code, the LightningTypeBundle, and the planner-instruction mechanics are identical across all combinations.

### Service Agent prerequisites

Service Agents have three platform requirements Employee Agents do not. When any of these is misconfigured, CLT rendering falls back to plain text or "Entry 1/2" raw structured headers without an error message:

1. **Enhanced Chat v2 (ECv2).** CLTs render only in v2. The default for older Embedded Service Deployments is v1. Setup → Embedded Service Deployments → open the deployment. **Verify the `Client Version` field reads `WebV2`** (not `Web` or `WebV1`). If you see "Switch to V2," you're on v1 — switch and republish. If you see "Switch to V1," you're already on v2.
2. **`AiCopilot__ReAct` planner type.** The `Atlas__VoiceAgent` planner flattens structured data to text and breaks CLT rendering. For **legacy Builder agents** that need both voice and rich web chat, the working pattern is **two separate agents** sharing the same GenAiPlugin and GenAiFunctions but with different planner types. **Agent Script (Agentforce Studio) script agents** can carry ECv2 and Telephony connections on the same agent — the script-agent runtime handles the planner-type difference internally, so a single script agent works for both channels.
3. **Adaptive Response Formats disabled.** Enabled by default; incompatible with v2. Disable in Agent Builder → Connections menu.
4. **Known limitation (W-22250928): input form fields render as plain text** on script agents over the ECv2 connection. This affects **input** CLTs (editor LWC) only — output renderers are unaffected. Until the platform fix lands, plan around input CLTs for script agents on ECv2 (e.g., collect inputs as separate text turns, then call the action; or use an Employee Agent for input-heavy flows).

Employee Agents inherit reasonable defaults via `agent_type: "AgentforceEmployeeAgent"` and don't need any of the above.

### CustomerWebClient surface for the Agentforce header panel (Agent Script only)

`sf agent publish` from a `.agent` file generates a `Messaging` `plannerSurface` only. The **Agentforce header panel** (the in-org Lightning header bar runtime) requires a `CustomerWebClient` surface; without it, the header panel shows "Something went wrong." Builder Preview is unaffected — only the header panel runtime is. The fix is a post-publish patch to the compiled `GenAiPlannerBundle`, applied after every `sf agent publish`. See [Step 8.4](#step-84-agent-script-patch-customerwebclient-surface-for-header-panel).

---

## The five-file contract

Every custom renderer requires five interconnected artifacts. All five have to align for the widget to render. The diagram below repeats the binding chain with file names so you have something to grep for:

```
Topic / subagent instructions
   invokes →  GenAiFunction (Legacy Agent) or .agent action (Agent Script Agent)
       runs →  Flow (Legacy Agent) or Apex Invocable (Agent Script Agent)
           returns →  Apex renderer DTO instance
               described by →  GenAi output schema (Legacy Agent)
                                or .agent outputs block (Agent Script Agent)
               resolves Lightning Type →  LightningTypeBundle/schema.json
               renderer.json names the LWC →  c/<lwcName>
               LWC mounts with @api value
```

The five files (plus the topic configuration that lives elsewhere):

1. **Apex renderer DTO class** — the backing type for the structured output. A small, dedicated `public` class (or inner class on the service) with one `@InvocableVariable` field per piece of data the LWC will render. Distinct from any *domain* DTOs already in your codebase — see [Renderer DTO vs domain DTO](#renderer-dto-vs-domain-dto) in Step 1.
2. **LightningTypeBundle** — `schema.json` plus `lightningDesktopGenAi/renderer.json`, which binds the Apex type to the LWC
3. **LWC bundle** — the component that actually renders
4. **Action declaration** — `GenAiFunction` XML (Legacy Agent) or `.agent` action block (Agent Script Agent)
5. **Action body** — Flow (Legacy Agent) or Apex Invocable (Agent Script Agent) that produces the renderer DTO instance

### Naming alignment: three pivots, two string-match pairings

A common misconception is that "the same name flows through every file." It doesn't. The five files use **three independent naming conventions** — Apex class style, LightningType folder style, and LWC lower-camelCase style — and the chain works because the joins between them are explicit cross-references, not string matches.

There are two kinds of joins to keep straight:

**Three explicit reference points** — these are the *only* connections between the LightningType, the Apex renderer DTO, and the LWC. Each is a single typed line of metadata.

| Reference | Lives in | Points at |
|---|---|---|
| `@apexClassType/c__<RendererDtoClassName>` | LightningType `schema.json` | The Apex renderer DTO class. **The `c__` namespace prefix is required** in any org without an installed managed-package namespace (the standard case). See [Step 2 hard rules](#step-2-create-the-lightningtypebundle) and the [HTTP 400 troubleshooting symptom](#symptom-sf-agent-preview---use-live-actions---authoring-bundle-fails-with-http-400-validation-failed--complex_data_type_name). |
| `definition: "c/<lwcBundleName>"` | LightningType `renderer.json` | The LWC bundle |
| `complex_data_type_name: "c__<lightningTypeFolderName>"` (Agent Script Agent) or `lightning:type: "c__<lightningTypeFolderName>"` (Legacy Agent schema) | `.agent` outputs block / GenAi `output/schema.json` | The LightningType bundle |

The renderer DTO class name, the LWC bundle name, and the LightningType folder name are **independent identifiers**. They do not have to follow the same case or prefix style — they just have to be referenced correctly.

**Two pairings that *do* require exact string match** — these are positional bindings, not references.

| Pairing | Match requirement |
|---|---|
| Renderer DTO's `@InvocableVariable` field name (e.g. `caseNumber`) ↔ LWC's `this.value?.<fieldName>` | Match exactly. The runtime ships the renderer DTO instance to `@api value`; the LWC reads each field by literal name. One pairing per field rendered. |
| Apex wrapper field name (e.g. `SubmitCaseResponse.case_result`, Agent Script Agent) or Flow output variable `<name>` (Legacy Agent) ↔ `.agent` `outputs.<key>` (Agent Script Agent) or GenAi `properties.<key>` (Legacy Agent) | Match exactly. The action runtime binds output values to displayable slots by key. |

Most renderer wiring issues are in this second group — a typo in either side of a pairing makes the LWC mount with `value: undefined`, or the LWC doesn't mount at all because the planner discards the slot.

**The renderer DTO is load-bearing despite its size, and it is *not* the same kind of class as a domain DTO.** It's the typed bridge that the LightningType resolves through `@apexClassType` *and* the Apex type that the action's wrapper field (Agent Script Agent) or Flow output variable (Legacy Agent) must declare. Without a dedicated Apex class (top-level or inner) with `@InvocableVariable`-projected fields, the chain has nothing to anchor to — you cannot replace it with a domain DTO already in your codebase, with an inline JSON string on the wrapper, or with a shared "all renderers" DTO. See [Renderer DTO vs domain DTO](#renderer-dto-vs-domain-dto) in Step 1.

### A real example: the Case Submission renderer

Here are the names from the canonical `agent-script-recipes` sample. Notice that the LightningType folder, the LWC bundle, and the Apex DTO class each use a different style — they're connected by explicit references, not by string match.

| Layer | Name | Where it lives |
|---|---|---|
| LightningType folder | `caseResult` | `lightningTypes/caseResult/` |
| LightningType API reference | `c__caseResult` | `complex_data_type_name` in `.agent` (Agent Script Agent); `lightning:type` in GenAi schema (Legacy Agent); `sourceType name` in LWC meta |
| LWC bundle | `caseResultRenderer` | `lwc/caseResultRenderer/` |
| LWC reference inside LightningType | `c/caseResultRenderer` | `renderer.json` `definition` |
| Apex renderer DTO (inner) class | `CaseSubmissionService.CaseResult` | `classes/CaseSubmissionService.cls`; `@apexClassType/c__CaseSubmissionService$CaseResult` in `schema.json` (note the **required** `c__` namespace prefix on the class reference, and the `$` separator for inner-class addressing) |
| Renderer DTO fields | `caseNumber`, `subject`, `priority`, `description`, `status`, `createdDate`, `estimatedResponse` | `@InvocableVariable` fields on `CaseResult`; LWC reads each via `this.value?.<fieldName>` |
| Apex service class | `CaseSubmissionService` | `classes/CaseSubmissionService.cls`; `target: "apex://CaseSubmissionService"` in `.agent` (Agent Script Agent) |
| Apex response wrapper | `CaseSubmissionService.SubmitCaseResponse` | Inner class; `@InvocableMethod` returns `List<SubmitCaseResponse>` |
| Action displayable output key | `case_result` | `SubmitCaseResponse.case_result` field on the wrapper (typed `CaseResult`); `outputs.case_result` in `.agent` (Agent Script Agent) |

Reading this top to bottom: the LightningType folder name (`caseResult`) is lower-camelCase, matching the canonical recipe's naming style. The LWC bundle name (`caseResultRenderer`) appends `Renderer` to keep editor and renderer LWCs distinguishable when the same domain has both. The DTO class is an inner class on the service (`CaseSubmissionService.CaseResult`) — a few lines of `@InvocableVariable` fields with no separate `.cls` file. Renderer DTO field names (`caseNumber`, `subject`, etc.) are direct contracts between the DTO and the LWC: the LWC's `this.value?.caseNumber` getter reads exactly the field name declared on `CaseResult.caseNumber`. The action output key (`case_result`) is a contract between `SubmitCaseResponse.case_result` and the `.agent` `outputs.case_result` — name them the same.

When something doesn't render, identify which join is misaligned:

- **LWC never mounts even though the planner emitted `show_command`:** the LightningType ↔ LWC reference is misaligned (`renderer.json` `definition` doesn't resolve, or LightningType folder name doesn't match `complex_data_type_name`).
- **LWC mounts but `value` is `undefined`:** the action output key ↔ wrapper field name pairing is misaligned (`outputs.case_result` vs `SubmitCaseResponse.case_result`).
- **LWC mounts with `value` set, template renders blank fields:** DTO field name ↔ `this.value.<field>` pairing is misaligned on a per-field basis.
- **Deploy fails on the LightningType bundle:** `@apexClassType/c__<ClassName>` doesn't resolve to a deployed Apex class. Deploy the service first, and confirm the `c__` namespace prefix is present.

---

## Before you start: gather context

Before you write any code, confirm:

1. **Which agent.** Path to `force-app/main/default/bots/<BotName>/<BotName>.bot-meta.xml`. You'll need this to identify the agent type and find `<botUser>` if it's a Service Agent.
2. **Legacy Agent or Agent Script Agent.** Per the previous section. Remember this is independent of agent type.
3. **Which surface(s)** the chat will render in — Enhanced Web Chat v2, the Lightning Agentforce panel, or both. Affects post-deploy testing only.
4. **What the action does.** Is it a Flow that wraps Apex, a pure Flow with assignments, or an Apex Invocable returning a DTO? (Flow-based actions are typical for Legacy Agents; pure-Apex actions are typical for Agent Script Agents, but either model supports either.)
5. **DTO pattern: typed fields or JSON blob.** The two patterns produce identical user-visible cards but differ in trade-offs you can't easily reverse later — see the callout below. Sketch the data the LWC needs to render either way.
6. **Whether the LWC is read-only.** If users will click buttons that send messages back to the agent, you'll need `embeddedservice_bootstrap.utilAPI.sendTextMessage` (Enhanced Web Chat v2) or the equivalent panel API (Lightning Agentforce panel). See [Appendix D](#appendix-d-context-variables-and-follow-on-actions-esw-v2).
7. **What the displayable output is called.** Pick the output name early — it has to align in many places, and renaming later means touching every file in the chain.

### DTO shape: use typed fields

**Use typed fields.** The renderer DTO has one `@InvocableVariable` field per piece of data the LWC needs to render — `String`, `Integer`, `Boolean`, lists, nested classes. The LWC reads each field directly via `this.value?.<fieldName>`.

This is the canonical Salesforce pattern. The published `agent-script-recipes` sample uses it. The official blog examples use it. Every worked example in this guide uses it.

There is a single-`@AuraEnabled-String` JSON-blob alternative documented in [Appendix E](#appendix-e-json-blob-pattern-alternative) that you may encounter in older engagement code. Do not pick it for new work — it exists in the appendix as a reference for maintaining existing implementations and for the narrow cases where typed fields can't carry the payload (deeply nested polymorphic data; card shapes iterating faster than metadata can keep up). If you think you need it, read Appendix E first; the constraints it removes come with real costs (LWC has to `JSON.parse`, schema lives in code instead of metadata, no Apex test field assertions, and the planner can't reason about field-level output).

---

## End-to-end order of operations

The whole pipeline at a glance. Steps 1–3 are common to both authoring styles; Step 4 forks based on Legacy Agent vs Agent Script Agent; Steps 7–9 reconverge. Each step links to its full discussion below.

```
0. Decide path, agent type, surface, DTO pattern              → Before you start (above)
1. Apex renderer DTO class (typed @InvocableVariable fields)  → Step 1
2. LightningTypeBundle (schema.json + renderer.json)          → Step 2
3. LWC renderer bundle (+ optional editor bundle)             → Step 3 / Step 3B

   ── Legacy Agent — Builder + GenAiFunction ──────────────────────
   4a. GenAiFunction XML + output schema                      → Step 4 (Legacy Agent)
   5a. Flow with Apex-typed output variable                   → Step 5 (Legacy Agent)
   6a. Topic wiring + show_command instructions               → Step 6 (Legacy Agent)
   ── Agent Script Agent — Agent Script DSL ─────────────────────────────
   4b. .agent action block + Apex Invocable + wrapper class   → Step 5-DSL

7. Preview options before deploy                              → Step 7
8. Deploy in order: Apex → LT+LWC → action → permset → planner→ Step 8
   8.4 (Agent Script Agent) Patch CustomerWebClient surface for header panel
   8.5 Verify Output Rendering in Agent Builder UI
   8.6 (Service Agents) Republish ESD + Experience Cloud site
9. Permissions
   9A Bot user runtime permset                                → Service Agents
   9B End-user runtime permsets                               → Employee Agents
   9C ESW site membership + domain match                      → authenticated ECv2
   9D Guest User CLT class access                             → public ECv2
10. Verify in target surface; iterate from Step 7 as needed   → Troubleshooting
```

A few things to note about this pipeline that are easy to miss:

- **Steps 1–3 are common.** The Apex DTO, the LightningTypeBundle, and the LWC bundle are identical across both authoring styles and both agent types. Only the action wiring (Step 4 / Step 5-DSL) and the deploy/permset details (Steps 8–9) branch.
- **Legacy Agents use steps 4, 5, 6 in sequence.** Agent Script Agents collapse the action wiring into a single step labeled "5-DSL" because the `.agent` file replaces three Legacy Agent artifacts (GenAiFunction XML, Flow, GenAiPlannerBundle topic).
- **Step 8 is the deploy itself; Steps 8.4–8.6 are post-deploy work.** They look like deploy substeps because of the numbering, but they're closer to release work than to deploy. The deploy reports success with these skipped, but the agent will not render the card until they're complete.
- **Step 9 has four parts because the run-as-user is a four-axis decision** — agent type (Service vs Employee) crossed with site authentication context (authenticated Experience Cloud, public ECv2, neither). Most engagements need 9A + 9D (Service Agent on a public site) or 9B alone (Employee Agent in-org).
- **Iterate locally by going back to the cheapest step that owns the change.** LWC styling/layout: Step 3 + redeploy LWC bundle (no agent republish needed). Field-shape changes: Step 1 + Step 5-DSL + redeploy + agent action recreation (typed-fields path). Topic instruction tuning: Step 6 / Step 5-DSL `.reasoning.instructions` + republish. Permissions: Step 9.

Detailed deploy checklists are in [Appendix A (Legacy Agent)](#appendix-a-legacy-agent-deploy-checklist) and [Appendix B (Agent Script Agent)](#appendix-b-agent-script-agent-deploy-checklist) — those are the right thing to print and check off when you're actually deploying.

---

## Steps 1–3: Common to both paths

These three steps are identical regardless of which wiring path you use.

### Step 1: Create the Apex renderer DTO class

The DTO is an Apex class — top-level or inner — that declares one `@InvocableVariable` field per piece of data the LWC will render. The canonical pattern uses an inner class on the service:

```apex
public with sharing class CaseSubmissionService {
    // Data shape for CLT output — referenced by caseResult/schema.json
    public class CaseResult {
        @InvocableVariable(label='Case Number')        public String caseNumber;
        @InvocableVariable(label='Subject')            public String subject;
        @InvocableVariable(label='Priority')           public String priority;
        @InvocableVariable(label='Description')        public String description;
        @InvocableVariable(label='Status')             public String status;
        @InvocableVariable(label='Created Date')       public String createdDate;
        @InvocableVariable(label='Estimated Response') public String estimatedResponse;
    }

    // ... CaseInput, SubmitCaseRequest/Response, @InvocableMethod follow in Step 5 ...
}
```

What the LightningType binding requires of this class:

- **It must be a real, deployable Apex class** the LightningType can resolve via `@apexClassType`. Top-level (`c__CaseResult`) or inner (`c__CaseSubmissionService$CaseResult`) — both work.
- **Every field that should appear on the LWC's `@api value` needs `@InvocableVariable`.** That single annotation is what the platform projects into the wire schema. Field names on `this.value` in the LWC must match the Apex field names exactly.
- **Field types are real Apex types** — `String`, `Integer`, `Decimal`, `Boolean`, `Date`, `Datetime`, lists, sObjects, nested classes. Whatever the field is in Apex is what the LWC sees on `value`.

Hard rules:

- **`public` access is sufficient.** The canonical `agent-script-recipes` sample uses `public with sharing` throughout. `global` is required only when the class crosses a managed-package boundary (e.g., installed packaged code calling into your DTO).
- **`@AuraEnabled` is optional.** Add it when the same DTO is also returned from an `@AuraEnabled` controller method elsewhere, but the CLT runtime does not require it.
- **`@JsonAccess(serializable='always' deserializable='always')` is optional.** Recommended only if you've seen JSON-access exceptions during cross-namespace serialization. The canonical recipe omits it.
- **Parameterless constructor.** Inner classes get one for free; on top-level classes, make sure no other constructor crowds it out.
- **One DTO per renderer, by convention.** Don't share across cards.

#### Renderer DTO vs domain DTO

In most Apex codebases, "DTO" refers to a class the service layer uses to move data between methods — query results, computed views, request/response shapes. That's a **domain DTO** and it stays inside Apex. The **renderer DTO** is different: it's the typed shape the LightningType projects through to the LWC.

| | **Domain DTO** | **Renderer DTO** |
|---|---|---|
| Purpose | Service-layer working vocabulary | Wire bridge: LightningType binding target |
| Visibility | `public` | `public` (or `global` for managed-package crossings) |
| Annotations | Typically none | `@InvocableVariable` on every projected field |
| Lifecycle | Lives in service code, never leaves Apex | Constructed by the service, serialized to the chat client, deserialized into `@api value` on the LWC |
| Where it's named | Wherever service code references it; no metadata knows about it | LightningType `schema.json` (`@apexClassType/c__<class>`) + the action's `Response.<field>` type. Two places. |

You usually shouldn't point the LightningType at an existing domain DTO. The domain class lacks `@InvocableVariable` on the fields the card needs, and even if you add them, you couple the LightningType to your service-layer vocabulary — exactly the boundary you want to keep clean. A small dedicated renderer DTO (typically an inner class on the service, like `CaseSubmissionService.CaseResult` above) is a few lines and worth the duplication.

#### Service flow

In the typical service method, the renderer DTO is constructed at the end after the domain logic produces the values:

```apex
@InvocableMethod(label='Submit Case')
public static List<SubmitCaseResponse> submitCase(List<SubmitCaseRequest> requests) {
    List<SubmitCaseResponse> responses = new List<SubmitCaseResponse>();
    for (SubmitCaseRequest req : requests) {
        // 1. Domain logic — runs over plain Apex types and (optionally) domain DTOs.
        CaseInput input = req.case_data;
        String caseNumber = generateCaseNumber();

        // 2. Build the renderer DTO directly from the domain values.
        CaseResult result = new CaseResult();
        result.caseNumber = caseNumber;
        result.subject = input.subject;
        result.priority = String.isNotBlank(input.priority) ? input.priority : 'Medium';
        // ... etc

        // 3. Wrap and return.
        SubmitCaseResponse response = new SubmitCaseResponse();
        response.case_result = result;
        responses.add(response);
    }
    return responses;
}
```

There is no `JSON.serialize` step. The LWC will read `this.value.caseNumber`, `this.value.subject`, etc. directly. See [Step 5-DSL](#agent-script-agent-wiring-step-5-dsl) for the full wrapper / Request / Response classes that surround this method.

> **JSON-blob alternative.** If you've inherited an engagement that uses a single `@AuraEnabled String` field carrying `JSON.serialize(map)` and the LWC `JSON.parse`s it in `connectedCallback()`, see [Appendix E](#appendix-e-json-blob-pattern-alternative). It's documented as a reference for existing implementations and for narrow cases where typed fields can't carry the payload, but it is not the recommended pattern for new work.

The full `CaseSubmissionService` class (with the `CaseInput` editor type, `SubmitCaseRequest`/`SubmitCaseResponse` wrappers, and `@InvocableMethod`) is built up across Steps 1, 2, 3, and 5-DSL. Source: `trailheadapps/agent-script-recipes/force-app/main/02_actionConfiguration/customLightningTypes/`.

The pairings the running example will keep straight as you build it:

- `SubmitCaseResponse.case_result` (Apex field) ↔ `outputs.case_result` (`.agent` key) — string match.
- `SubmitCaseRequest.case_data` (Apex field) ↔ `inputs.case_data` (`.agent` key) — string match.
- `c__caseResult` (`.agent` `complex_data_type_name`) ↔ `lightningTypes/caseResult/` folder name — string match.
- `@apexClassType/c__CaseSubmissionService$CaseResult` (`schema.json` `lightning:type`) ↔ `CaseSubmissionService.CaseResult` Apex inner class.
- `c/caseResultRenderer` (`renderer.json` `definition`) ↔ `lwc/caseResultRenderer/` folder name.
- `c__caseResult` (LWC meta `sourceType` name) ↔ `lightningTypes/caseResult/` folder name.
- LWC `this.value?.<fieldName>` ↔ `CaseResult.<fieldName>` Apex field name (one pairing per field rendered).

### Step 2: Create the LightningTypeBundle

Folder: `lightningTypes/caseResult/`. The folder name becomes the LightningType's `c__` API reference (`c__caseResult`) — what `.agent` files, GenAi schemas, and the LWC `sourceType` will all reference. It's independent of the LWC bundle name (always lower-camelCase) and the DTO class name.

`caseResult.lightningTypeBundle-meta.xml`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<LightningTypeBundle xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <description>Custom Lightning Type for the case-result renderer.</description>
    <isExposed>true</isExposed>
    <masterLabel>Case Result</masterLabel>
</LightningTypeBundle>
```

`schema.json` — this is the only place the DTO class is named:

```json
{
  "title": "Case Result",
  "description": "Created case details rendered as a chat card.",
  "lightning:type": "@apexClassType/c__CaseSubmissionService$CaseResult"
}
```

The `$` syntax references the inner class (`CaseResult` inside `CaseSubmissionService`). Top-level classes use the bare form: `@apexClassType/c__MyTopLevelClass`. Either works.

`lightningDesktopGenAi/renderer.json` — this is the only place the LWC bundle is named:

```json
{
  "renderer": {
    "componentOverrides": {
      "$": {
        "definition": "c/caseResultRenderer"
      }
    }
  }
}
```

Hard rules — each one is required for rendering to work:

- **Pick channel folders by agent type.** `lightningDesktopGenAi/` is the channel for Employee Agents (Lightning Desktop). `enhancedWebChat/` is the channel for Service Agents (Enhanced Web Chat v2). To support both agent types from one LightningTypeBundle, include both folders with identical `renderer.json` contents. If you only need Employee Agent rendering, ship only `lightningDesktopGenAi/` — the canonical `agent-script-recipes` sample takes this approach because it targets Employee Agents.
- **Renderer must contain only `definition`.** Adding an `attributes` block fails deploy with `unevaluatedProperties` errors. The renderer schema is intentionally minimal — keep it to `definition` only.
- **The folder name becomes the API reference.** `lightningTypes/caseResult/` becomes `c__caseResult` everywhere the LightningType is referenced from outside (`.agent` files, GenAi schemas, LWC `sourceType`/`targetType`). It does *not* have to match the LWC name or the DTO class name.

### Step 3: Create the LWC bundle

`lwc/caseResultRenderer/caseResultRenderer.js-meta.xml` — a **renderer** bundle (output only):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<LightningComponentBundle xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <isExposed>true</isExposed>
    <masterLabel>Case Result Renderer</masterLabel>
    <description>Renders the case-submission confirmation card in Agentforce chat.</description>
    <targets>
        <target>lightning__AgentforceOutput</target>
    </targets>
    <targetConfigs>
        <targetConfig targets="lightning__AgentforceOutput">
            <sourceType name="c__caseResult"/>
        </targetConfig>
    </targetConfigs>
</LightningComponentBundle>
```

Hard rules on the LWC meta:

- **Renderer bundles use `lightning__AgentforceOutput` + `<sourceType name="c__<lightningType>"/>`.**
- **Editor bundles use `lightning__AgentforceInput` + `<targetType name="c__<lightningType>"/>`** — note `targetType`, not `sourceType`. Mixing these up is a frequent wiring issue worth double-checking.
- **Editor and renderer are separate LWC bundles**, not a combined Input+Output bundle. One bundle per role per LightningType.
- The `name` attribute inside `sourceType`/`targetType` is the **LightningType API reference** (`c__<folderName>`), not the LWC bundle name and not the Apex class name.
- `lightningSnapin__ChatMessage` is not the right target for Enhanced Web Chat v2 — omit it.
- Any other `lightning__*` target — irrelevant here and may cause platform-side validation issues.

`caseResultRenderer.js` — one getter per field, no parsing:

```javascript
import { LightningElement, api } from 'lwc';

export default class CaseResultRenderer extends LightningElement {
    @api value;

    connectedCallback() {
        console.log('#### CaseResultRenderer input:', this.value);
    }

    get caseNumber()        { return this.value?.caseNumber ?? ''; }
    get subject()           { return this.value?.subject ?? ''; }
    get priority()          { return this.value?.priority ?? ''; }
    get description()       { return this.value?.description ?? ''; }
    get status()            { return this.value?.status ?? ''; }
    get createdDate()       { return this.value?.createdDate ?? ''; }
    get estimatedResponse() { return this.value?.estimatedResponse ?? ''; }

    get priorityClass() {
        switch (this.priority) {
            case 'High':   return 'slds-theme_warning';
            case 'Medium': return 'slds-theme_info';
            case 'Low':    return 'slds-theme_success';
            default:       return '';
        }
    }
}
```

`caseResultRenderer.html` — declarative bindings, no `JSON.parse`:

```html
<template>
    <lightning-card title="Case Submitted Successfully" icon-name="standard:case">
        <div class="slds-var-p-horizontal_medium slds-var-p-bottom_medium">
            <div class="slds-box slds-theme_success slds-var-m-bottom_medium">
                <p class="slds-text-heading_small">
                    Your case has been created with number: <strong>{caseNumber}</strong>
                </p>
            </div>
            <p class="slds-text-title_caps">Subject</p>
            <p>{subject}</p>
            <lightning-badge label={priority} class={priorityClass}></lightning-badge>
            <p class="slds-text-title_caps">Status</p>
            <p>{status}</p>
            <p class="slds-text-title_caps">Description</p>
            <p>{description}</p>
            <p class="slds-text-title_caps">Created</p>
            <p>{createdDate}</p>
            <p class="slds-text-title_caps">Estimated Response</p>
            <p>{estimatedResponse}</p>
        </div>
    </lightning-card>
</template>
```

Things to keep:

- **Simple `@api value;`.** No getter/setter — the chat runtime sets `value` once before mount. A getter/setter pattern adds re-entrancy bugs without buying you anything for renderers (editors are different — see Step 3B).
- **One `get <fieldName>()` per Apex `@InvocableVariable`.** The getter returns `this.value?.<fieldName>` with a sensible default. The `?.` and `??` guards make the LWC robust to the runtime mounting it before `value` is fully populated.
- **Field names match exactly.** The DTO declares `public String caseNumber`; the LWC reads `this.value?.caseNumber`. Any drift between the two and the field renders blank.
- **`console.log('#### CaseResultRenderer input:', this.value);`** in `connectedCallback()`. The `####` prefix makes it findable in a noisy console — your single most useful debugging tool when figuring out whether the LWC mounted and what the platform handed it.
- **Defensive defaults, not `JSON.parse` plumbing.** Because the values arrive as typed fields, there's no parsing step and no error-state to handle in JS. If a field arrives `null`, your `?? ''` default keeps the template rendering cleanly. Service-side errors should be reflected in field values (e.g., `status: 'Error'`) rather than encoded as a sentinel JSON shape.

### Step 3B (Optional): Editor LWC for input collection

CLTs also support an **input** pattern. An editor LWC renders a custom form when the agent needs structured user input, in place of the default text-based prompt. Editors are a separate LWC bundle from the renderer — same LightningTypeBundle can have both.

**Editor `js-meta.xml`:**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<LightningComponentBundle xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <isExposed>true</isExposed>
    <masterLabel>Case Input Editor</masterLabel>
    <targets>
        <target>lightning__AgentforceInput</target>
    </targets>
    <targetConfigs>
        <targetConfig targets="lightning__AgentforceInput">
            <targetType name="c__caseInput"/>
        </targetConfig>
    </targetConfigs>
</LightningComponentBundle>
```

**Editor `editor.json`** (channel folder same as renderer's — `lightningDesktopGenAi/` for Employee, `enhancedWebChat/` for Service):

```json
{
  "editor": {
    "componentOverrides": {
      "$": {
        "definition": "c/caseInputEditor"
      }
    }
  }
}
```

**Editor JavaScript — getter/setter for `value`, dispatch `valuechange`:**

```javascript
import { api, LightningElement } from 'lwc';

export default class CaseInputEditor extends LightningElement {
    @api readOnly = false;

    _value = {};

    @api
    get value() {
        return this._value;
    }
    set value(val) {
        this._value = val;
        if (val) {
            this.subject = val.subject ?? '';
            this.priority = val.priority ?? '';
            this.description = val.description ?? '';
        }
    }

    subject = '';
    priority = '';
    description = '';

    handleInputChange(event) {
        event.stopPropagation();
        const { name, value } = event.target;
        this[name] = value;
        this.dispatchEvent(new CustomEvent('valuechange', {
            detail: {
                value: {
                    subject: this.subject,
                    priority: this.priority,
                    description: this.description
                }
            }
        }));
    }
}
```

Editor-specific rules — these differ from the renderer:

- **`@api value` is a getter/setter, not a plain `@api` slot.** The platform may rehydrate `value` mid-conversation (e.g., re-render after partial input or after `readOnly` flips on submission). The setter hydrates internal state on each set; renderers don't need this because they mount once and never receive a new `value`.
- **`@api readOnly` for the post-submission state.** Once the user submits, the platform sets `readOnly: true`; the editor should render its values without input controls.
- **`valuechange` event is required.** Detail shape is `{ detail: { value: {<fieldName>: <value>, ...} } }`. The platform listens for this event to collect the user's input. Without it, the platform never receives the data and the action input is empty.
- **Field names on the event payload must match Apex `@InvocableVariable` field names exactly.** This is the editor analog of the renderer's `this.value.<field>` ↔ DTO field pairing.

**Agent Script Agent input wiring** — in the `.agent` file, mark the input as `is_user_input: True` with `complex_data_type_name`:

```yaml
inputs:
    case_data: object
        description: "Case details including subject, priority, and description"
        label: "case_data"
        is_required: True
        is_user_input: True
        complex_data_type_name: "c__caseInput"
```

**The reasoning instructions must include the literal phrase `action's user_input tool`** — without it, the platform falls back to text-based input collection without an error:

```
Call {!@actions.submit_case} action's user_input tool to collect the case details from the user.
```

Editor wiring issues usually trace to one of three things: meta XML uses `sourceType` instead of `targetType`, `editor.json` uses the `renderer` top-level key instead of `editor`, or reasoning instructions omit the `user_input` keyword. Check those first.

---

## Legacy Agent wiring: Steps 4–6

For Agent Script Agents, skip ahead to [Agent Script Agent wiring](#agent-script-agent-wiring-step-5-dsl).

### Step 4 (Legacy Agent): Create the GenAiFunction

Continuing the case-submission example from Steps 1–3:

`genAiFunctions/Submit_Case/Submit_Case.genAiFunction-meta.xml`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<GenAiFunction xmlns="http://soap.sforce.com/2006/04/metadata">
    <description>Submit a support case via the case-submission flow.</description>
    <developerName>Submit_Case</developerName>
    <invocationTarget>Submit_Case_Flow</invocationTarget>
    <invocationTargetType>flow</invocationTargetType>
    <isConfirmationRequired>false</isConfirmationRequired>
    <isIncludeInProgressIndicator>true</isIncludeInProgressIndicator>
    <localDeveloperName>Submit_Case</localDeveloperName>
    <masterLabel>Submit Case</masterLabel>
</GenAiFunction>
```

`genAiFunctions/Submit_Case/output/schema.json` — note that the property key (`case_result`) is what the Flow's output variable must be named, and the `lightning:type` value points at the LightningType folder by its `c__` API name:

```json
{
  "unevaluatedProperties": false,
  "properties": {
    "case_result": {
      "title": "Case Result",
      "description": "Created case details rendered as a confirmation card.",
      "lightning:type": "c__caseResult",
      "lightning:isPII": false,
      "copilotAction:isDisplayable": true,
      "copilotAction:isUsedByPlanner": true,
      "copilotAction:useHydratedPrompt": false
    }
  },
  "lightning:type": "lightning__objectType"
}
```

The property name (`case_result` here) **must exactly match** the Flow output variable name — this is the Legacy Agent equivalent of the Agent Script Agent's wrapper `<field>` ↔ `outputs.<key>` pairing, and it's worth verifying carefully because it's a frequent source of naming-alignment issues. See [Naming alignment](#naming-alignment-three-pivots-two-string-match-pairings).

`copilotAction:isDisplayable: true` is what marks an output as eligible for `show_command` — without it, the planner has no reason to render the structured output. `copilotAction:useHydratedPrompt: false` prevents the planner from re-narrating the structured output as text alongside the card.

### Step 5 (Legacy Agent): Create the Flow

The Flow needs an output variable typed to your Apex DTO class. The variable name (`case_result`) matches the GenAi schema property name from Step 4, and the `apexClass` value names the DTO class. Legacy Agent Flow outputs cannot reference an inner class, so for a Legacy Agent use a top-level renderer DTO (e.g., `CaseResult` declared in its own file rather than as `CaseSubmissionService.CaseResult`):

```xml
<variables>
    <name>case_result</name>
    <apexClass>CaseResult</apexClass>
    <dataType>Apex</dataType>
    <isCollection>false</isCollection>
    <isInput>false</isInput>
    <isOutput>true</isOutput>
</variables>
```

Inside the Flow, assign each field on the DTO: `case_result.caseNumber = <value>`, `case_result.subject = <value>`, etc. The field names match exactly what the LWC reads as `this.value?.caseNumber`, `this.value?.subject`, etc.

There are two valid patterns for filling the output:

| Pattern | What runs | When to use |
|---|---|---|
| **Flow-only** | Assignments, formulas, and record lookups populate each `case_result.<field>`. | Demo data, simple formatting, no server logic. |
| **Flow + Invocable Apex** | Flow Action element calls `@InvocableMethod` Apex, which returns the populated DTO; the Flow assigns it into `case_result`. | Callouts, heavy logic, reuse of existing services. |

Either way, the GenAiFunction still targets the Flow (`invocationTarget` = Flow API name). The LWC and LightningType don't change.

`GenAiFunction` *can* alternatively use `invocationTargetType: apex` with an Invocable as the action target (no Flow at all). The Apex output then has to match what the GenAi output schema expects, including the displayable `lightning:type` property. Flow-based actions are the more common pattern for Legacy Agents because they're more flexible for chaining lookups.

### Step 6 (Legacy Agent): Wire the topic and write show_command instructions

This step is where most renderer behavior is determined. The topic doesn't reference the LWC — it references the GenAiFunction. The binding chain is:

`Topic` → invokes → `GenAiFunction` → runs → `Flow` → outputs typed variable → GenAi output schema's `copilotAction:isDisplayable` + `lightning:type` → client loads Lightning Type → LWC via `renderer.json`.

**In Agent Builder:**

1. Open the agent → Topics → open or create the topic.
2. Add action → select your deployed `GenAiFunction`.
3. If Builder exposes output rendering / custom Lightning Type / show in conversation options, align them with the displayable property name and `c__` Lightning Type from your `output/schema.json`.
4. Save the topic and activate the agent (or save a new version).

**In source (`GenAiPlannerBundle`):**

The topic lives under `<localTopics>`. `<localActionLinks>` must list `<functionName>` values that match `<localActions>` `<fullName>` entries on the same topic, and each `<localActions>` child must point at the Flow (`invocationTarget`), `invocationTargetType`, and labels consistent with the standalone `GenAiFunction`. Deploy planner changes only while the agent is **deactivated**.

**Where the `show_command` directive is authored.** Two places hold the language that drives the planner to emit `show_command` for the action's displayable output:

1. **The topic action's description** (`<masterLabel>` and `<description>` on the `GenAiFunction` and on the `<localActions>` entry inside `GenAiPlannerBundle`). Short, output-named, present-tense — e.g., "Submits a support case and **presents the case_result card** to the user."
2. **The topic instructions / `genAiPluginInstructions` for the topic.** Longer, imperative, names the displayable output by key.

Both reinforce the same intent. The pattern below goes in the topic instructions; mirror its phrasing in the action description:

```
When the user wants to submit a support case, invoke "Submit Case" once
with the case details.

CRITICAL: After the "Submit Case" action completes, you MUST present
the case_result output to the user. ALWAYS show the structured action
output. Do NOT rewrite or summarize the action results as plain text. The
interactive UI is contained in the case_result output and must be
displayed as-is.
```

The instructions name the displayable output by key (`case_result`), use directive language (`MUST present`, `ALWAYS show`, `Do NOT rewrite`), and explain *why* — "the interactive UI is contained in the output and must be displayed as-is." All three nudge the planner toward `show_command`. Soft phrasing produces inconsistent rendering.

---

## Agent Script Agent wiring: Step 5-DSL

For agents defined in `.agent` files (Agent Script DSL), the action that produces displayable output is declared inside the `.agent` file itself. This single step replaces the GenAiFunction XML, the Flow, and the GenAiPlannerBundle topic wiring used by Legacy Agents. Agent Script Agents work as both `EinsteinServiceAgent` and `AgentforceEmployeeAgent` — that choice only affects the run-as user and permset assignment ([Step 9](#step-9-permission-sets-and-the-run-as-user-model)).

### Step 5-DSL: Declare the action and bind the displayable output type

Inside a `subagent` block, declare both the reasoning and the action. The example below uses the canonical case-submission renderer from Steps 1–3 — pay attention to the names that travel together:

- `outputs.case_result` (the *key* of the displayable output) ↔ `SubmitCaseResponse.case_result` (the field name on the Apex wrapper). These are paired by string match.
- `complex_data_type_name: "c__caseResult"` is the *only* place the LightningType is referenced from the `.agent` file — it resolves to `lightningTypes/caseResult/`. This name has no relationship to the LWC bundle name (`caseResultRenderer`) or the DTO inner class name (`CaseResult`); those are reached via the LightningType's internal `schema.json` and `renderer.json`.
- `target: "apex://CaseSubmissionService"` names the service class. The DTO inner class (`CaseSubmissionService.CaseResult`) is *not* named here — it's named only inside the service class as the type of the `SubmitCaseResponse.case_result` field, and inside the LightningType `schema.json`.

```yaml
subagent CaseHandler:
    label: "Case Handler"
    description: "Submits support cases on behalf of the user."
    reasoning:
        instructions: ->
            | Use this capability when the user wants to submit a support case.

              Call {!@actions.submit_case} action's user_input tool to collect the
              case details (subject, priority, description) from the user.

              CRITICAL: After the submit_case action completes, you MUST present
              the case_result output to the user. ALWAYS show the structured action
              output (the Case Result card). Do NOT rewrite, restate, or summarize
              the case details as plain text — the interactive UI is contained in
              the case_result output and must be displayed as-is.
        actions:
            submit_case: @actions.submit_case
                with case_data = ...

    actions:
        submit_case:
            description: "Submits a support case with custom input form and confirmation card."
            label: "Submit Case"
            require_user_confirmation: False
            include_in_progress_indicator: True
            progress_indicator_message: "Submitting your case..."
            target: "apex://CaseSubmissionService"
            inputs:
                case_data: object
                    description: "Case details including subject, priority, and description."
                    label: "case_data"
                    is_required: True
                    is_user_input: True
                    complex_data_type_name: "c__caseInput"
            outputs:
                case_result: object
                    description: "The created case details, rendered as a confirmation card."
                    label: "case_result"
                    complex_data_type_name: "c__caseResult"
                    filter_from_agent: False
                    is_displayable: True
                case_number: string
                    description: "The case number assigned to the new case."
                    label: "case_number"
                    filter_from_agent: False
                    is_displayable: False
```

The displayable output field has three properties that have to be exactly right:

| Property | Value | Why |
|---|---|---|
| `complex_data_type_name` | `c__<lightningTypeFolderName>` | Resolves to your `LightningTypeBundle` → `renderer.json` → LWC. |
| `is_displayable` | `True` | Equivalent to the Legacy Agent's `copilotAction:isDisplayable: true` — marks the output as eligible for `show_command`. |
| `filter_from_agent` | `False` | Required pairing with `is_displayable: True`. Matches the canonical `agent-script-recipes` pattern. The displayable output is what the user sees rendered as a card; the planner uses the same payload to drive `show_command`. Setting this to `True` removes the output from the agent's context altogether and is not the documented pattern. |

Note the input declaration's `is_user_input: True` and the literal phrase `action's user_input tool` in the reasoning instructions. Together they tell the platform to render the editor LWC (Step 3B) instead of falling back to text-based input collection. Without the keyword in instructions, the editor does not render and no error surfaces.

### Step 5-DSL companion: the Apex Invocable

For `target: "apex://..."` actions, the targeted class is a standard `@InvocableMethod`. The `@InvocableMethod` return type is a wrapper class (top-level or inner) whose `@InvocableVariable` fields match the `outputs:` keys in the `.agent` action declaration.

There are two valid shapes for the wrapper:

**Shape 1 — Inner wrapper, co-located with the DTO and service** (canonical for compact services that own a single action):

```apex
public with sharing class CaseSubmissionService {

    // Editor input type — same class hosts both input and output DTOs.
    public class CaseInput {
        @InvocableVariable(label='Subject' description='Case subject' required=true)
        public String subject;
        @InvocableVariable(label='Priority' description='Case priority')
        public String priority;
        @InvocableVariable(label='Description' description='Case description')
        public String description;
    }

    // Renderer output type from Step 1.
    public class CaseResult {
        @InvocableVariable(label='Case Number')        public String caseNumber;
        @InvocableVariable(label='Subject')            public String subject;
        @InvocableVariable(label='Priority')           public String priority;
        @InvocableVariable(label='Description')        public String description;
        @InvocableVariable(label='Status')             public String status;
        @InvocableVariable(label='Created Date')       public String createdDate;
        @InvocableVariable(label='Estimated Response') public String estimatedResponse;
    }

    // ↓ Invocable request wrapper. Field name MUST match the .agent inputs.<key>.
    public class SubmitCaseRequest {
        @InvocableVariable(required=true)
        public CaseInput case_data;
    }

    // ↓ Invocable response wrapper. Field names MUST match the .agent outputs.<key>.
    public class SubmitCaseResponse {
        @InvocableVariable
        public CaseResult case_result;       // displayable

        @InvocableVariable
        public String case_number;           // companion, not displayed
    }

    @InvocableMethod(label='Submit Case' description='Submits a support case')
    public static List<SubmitCaseResponse> submitCase(List<SubmitCaseRequest> requests) {
        List<SubmitCaseResponse> responses = new List<SubmitCaseResponse>();
        for (SubmitCaseRequest req : requests) {
            CaseInput input = req.case_data;
            String caseNumber = 'CS-' + String.valueOf(Math.round(Math.random() * 900000 + 100000));

            CaseResult result = new CaseResult();
            result.caseNumber = caseNumber;
            result.subject = input.subject;
            result.priority = String.isNotBlank(input.priority) ? input.priority : 'Medium';
            result.description = input.description;
            result.status = 'New';
            result.createdDate = Datetime.now().format('MMMM d, yyyy');
            result.estimatedResponse = getEstimatedResponse(result.priority);

            SubmitCaseResponse response = new SubmitCaseResponse();
            response.case_result = result;
            response.case_number = caseNumber;
            responses.add(response);
        }
        return responses;
    }

    private static String getEstimatedResponse(String priority) {
        switch on priority {
            when 'High'   { return 'Within 4 hours';  }
            when 'Medium' { return 'Within 24 hours'; }
            when 'Low'    { return 'Within 48 hours'; }
            when else     { return 'Within 24 hours'; }
        }
    }
}
```

**Shape 2 — Standalone top-level wrapper class**:

```apex
public with sharing class CaseSubmissionResponseWrapper {
    @InvocableVariable(description='The created case details for display')
    public CaseSubmissionService.CaseResult case_result;

    @InvocableVariable(description='The new case number')
    public String case_number;
}
```

The `@InvocableMethod` then returns `List<CaseSubmissionResponseWrapper>`. The wrapper field name (`case_result`) must still exactly match `outputs.case_result` in the `.agent` file. Mismatches surface as:

> *the property X was not found in the available list of properties: [...]*

Both shapes work. Shape 1 keeps everything in one file. Shape 2 isolates the wrapper so the same DTO can be reused across multiple actions or services.

Critical rules for the Agent Script Agent's Apex — note which join each rule protects:

- **`@InvocableVariable` on the wrapper's fields.** This is what the platform projects as the action's output schema. The wrapper class itself doesn't need any annotation — the `@InvocableMethod` return type is what the platform inspects.
- **`@InvocableVariable` on the DTO's fields too.** The DTO (`CaseResult`) declares its own `@InvocableVariable` fields so the platform can project them onto the LWC's `@api value`. The wrapper field's `@InvocableVariable` and the DTO field's `@InvocableVariable` serve different layers — wrapper for action output discovery, DTO for `value` projection — and both are required.
- **Wrapper field name ↔ `.agent outputs.<key>` pairing.** `SubmitCaseResponse.case_result` ↔ `outputs.case_result`. Match exactly.
- **DTO field name ↔ LWC `this.value?.<field>` pairing, per field.** `CaseResult.caseNumber` ↔ `this.value?.caseNumber`. One pairing per field rendered.
- **DTO class name appears in exactly two places.** Once as the type of the wrapper field (so the runtime can construct the right object — bare class name with `$` for inner, no `c__`), and once in `schema.json` as `@apexClassType/c__CaseSubmissionService$CaseResult` (so the LightningType binds to the right Apex type — the **`c__` namespace prefix is required here**). The `.agent` file does *not* know the DTO class name — it only knows the LightningType API name `c__caseResult`.
- **Populate the displayable field on every code path.** Don't let it be `null` — a null displayable output reduces the chance the planner emits `show_command`. On error paths, populate the fields with sentinel values (`status: 'Error'`, `description: e.getMessage()`) so the LWC still renders something coherent.

### What's not in Agent Script Agents

| Legacy Agent artifact | Agent Script Agent equivalent |
|---|---|
| `genAiFunctions/My_Action/My_Action.genAiFunction-meta.xml` | `actions: my_action:` block in `.agent` |
| `genAiFunctions/My_Action/output/schema.json` | `outputs:` block under the action |
| Flow with Apex-typed output variable | `target: "apex://..."` + Apex `Response` class with DTO `@InvocableVariable` |
| `GenAiPlannerBundle` `<localTopics>` + `<localActionLinks>` + `<localActions>` | `subagent` block with `reasoning.instructions` and `reasoning.actions` |
| Topic show_command instructions in Builder | Same instructions, written in `subagent.reasoning.instructions` |

After Step 5-DSL, skip directly to Local Preview, Deploy, and permset assignment.

---

## Step 7: Preview before deploy

There is no realistic local preview for a CLT renderer. `sf lightning lwc start` will run an LWC standalone but doesn't simulate the chat-iframe context, the `@api value` injection by the planner, or the `sourceType`/`targetType` binding that wires the component to a LightningType. The only environments that exercise the actual rendering pipeline are the ones the deploy targets:

- **Employee Agents:** Agent Builder Preview. Activate the agent first — CLTs do not render in Draft mode (known platform limitation).
- **Service Agents:** the ESD test page ("Test Enhanced Web Chat") in incognito, started as a new conversation. Reconnected sessions cache old planner state.

Test there. Iterate by redeploying the LWC bundle and refreshing — neither requires a republish of the agent or the ESD. (LightningType, action wiring, or Apex changes do.)

For pure styling work where you just want to see how the component looks at chat width, mount it on a Lightning page in your dev org with a static `value` injected by a sibling component. That's not a "preview harness" — it's just an LWC consumer page.

---

## Step 8: Deploy

**Order matters.** The GenAi output `lightning:type` is validated against an existing LightningTypeBundle and LWC at deploy time. If the LT/LWC aren't deployed first, the GenAiFunction deploy returns a generic "unexpected error." Deploy the LT/LWC before the GenAiFunction.

### Legacy Agent deploy order

```bash
# 1. Apex DTO class (top-level renderer DTO for Flow output type)
sf project deploy start -m "ApexClass:CaseResult"

# 2. Autolaunched Flow
sf project deploy start -m "Flow:Submit_Case_Flow"

# 3. LightningTypeBundle + LWC (deploy together, before GenAiFunction)
sf project deploy start \
  -m "LightningTypeBundle:caseResult" \
  -m "LightningComponentBundle:caseResultRenderer"

# 4. GenAiFunction
sf project deploy start -m "GenAiFunction:Submit_Case"

# 5. Permission set (classAccesses + flowAccesses for the run-as user)
sf project deploy start -m "PermissionSet:Case_Submission_Access"

# 6. Planner bundle — REQUIRES the agent to be deactivated
sf project deploy start -m "GenAiPlannerBundle:Your_Agent_Planner_Bundle"
```

After all deploys: assign the permission set to the right run-as user (next section — `<botUser>` for Service Agents, end users for Employee Agents). If you're testing in Enhanced Web Chat v2, republish the Embedded Service Deployment and test in incognito; if you're testing in the Lightning Agentforce panel, open it on a relevant page.

### Agent Script Agent deploy order

```bash
# 1. Service class containing the DTO inner class, wrapper, and @InvocableMethod
sf project deploy start -m "ApexClass:CaseSubmissionService"

# 2. LightningTypeBundle + LWC (deploy together)
sf project deploy start \
  -m "LightningTypeBundle:caseResult" \
  -m "LightningComponentBundle:caseResultRenderer"

# 3. Permission set (service class + any classes referenced via @apexClassType)
sf project deploy start -m "PermissionSet:Case_Submission_Access"

# 5. Validate the agent bundle compiles (catches DSL typos before publish)
sf agent validate authoring-bundle --api-name Your_Agent

# 6. Publish the agent (creates new BotVersion + AiAuthoringBundle metadata)
sf agent publish authoring-bundle --api-name Your_Agent

# 7. Activate the new BotVersion
sf agent activate --api-name Your_Agent --version <N>

# 8. Assign permset based on agent type (see next section):
#      Service Agent → assign to <botUser>
#      Employee Agent → assign to actual end users
sf org assign permset -n Account_Health_Access --on-behalf-of <user@example.com>
```

There is no `GenAiPlannerBundle` deploy for Agent Script Agents — `sf agent publish` generates the equivalent metadata (`Bot`, `BotVersion`, `GenAiX*`) automatically from the `.agent` file.

### Step 8.4 (Agent Script): Patch CustomerWebClient surface for header panel

`sf agent publish` only generates a `Messaging` `plannerSurface`. The Agentforce header panel runtime requires `CustomerWebClient`. Without this patch, the header panel returns "Something went wrong." Builder Preview behaves correctly regardless.

Apply after every `sf agent publish`:

```bash
# 1. Retrieve the compiled planner bundle (replace vNN with the active version)
sf project retrieve start --metadata "GenAiPlannerBundle:YourAgent_vNN" -o TARGET_ORG --json
```

Add the following block to `<GenAiPlannerBundle>` alongside the existing `<plannerSurfaces>` for `Messaging`:

```xml
<plannerSurfaces>
    <adaptiveResponseAllowed>false</adaptiveResponseAllowed>
    <callRecordingAllowed>false</callRecordingAllowed>
    <surface>SurfaceAction__CustomerWebClient</surface>
    <surfaceType>CustomerWebClient</surfaceType>
</plannerSurfaces>
```

```bash
# 2. Deactivate, redeploy the patched bundle, reactivate
sf agent deactivate --api-name YourAgent -o TARGET_ORG
sf project deploy start --metadata "GenAiPlannerBundle:YourAgent_vNN" -o TARGET_ORG --json
sf agent activate --api-name YourAgent --version <NN> -o TARGET_ORG
```

### Step 8.5: Verify Output Rendering in Agent Builder UI

> **Always verify this step after deploy.** When this binding isn't set, the agent runs the action successfully but chat shows raw structured data with "Entry 1/2" headers instead of the LWC card.

Even with `complex_data_type_name` correctly set in the `.agent` file (Agent Script Agent) or `lightning:type` set in `output/schema.json` (Legacy Agent), the Agent Builder UI sometimes does not auto-configure the per-action **Output Rendering** binding. Always verify in the UI after publish:

1. Setup → Agents → open the agent in **Agent Builder**.
2. Open the topic/subagent → click the action.
3. Expand **Advanced Settings** for the displayable output parameter.
4. **Output Rendering** must show your custom Lightning type name (`c__<lightningType>`).
5. **Show in conversation** must be checked (mirrors `is_displayable: True`).
6. **Filter from agent action** must be unchecked (mirrors `filter_from_agent: False`).

If `Output Rendering` is empty: deactivate the agent → click Edit on the action → select your Lightning type → Save → reactivate.

You may see "Unsupported Data Type" in the **Map to Variable** dropdown for displayable outputs. **This is harmless and expected** — you cannot map a complex CLT output to a Flow variable, but rendering still works.

### Step 8.6 (Service Agents): Republish ESD and Experience Cloud site

The ECv2 client bundles agent actions and their input/output renditions at ESD publish time. At runtime the client renders only what's in the bundle — if the LightningType definition isn't present, the card will not render. Republish the ESD whenever any of the following change:

- **Agentforce Builder:** new actions added; existing action inputs or outputs edited; an output's Input/Output Rendering type changed (this last one alone requires a republish even if nothing else changed).
- **Omni-Channel Routing** (Setup → Messaging Settings → your channel → Omni-Channel Routing):
  - Routing Type = `Agentforce Service Agent` and you swapped the service agent.
  - Routing Type = `Omni-Flow` and you added a new agent in the routing flow.
- **Any agent activate/deactivate cycle** that changed the active BotVersion.

Republish steps:

1. Setup → Embedded Service Deployments → your deployment → **Publish**. Wait 2–5 minutes for the snippet cache to update.
2. (First-time LWC only) Setup → Digital Experiences → All Sites → Builder → **Publish**.

Test in incognito on the live ESD page. Reconnected sessions cache the old planner state — always start a **new** conversation.

---

## Step 9: Permission sets and the run-as-user model

Runtime permission errors almost always trace to the permission set being assigned to the wrong user. The "run-as user" depends on **agent type**, not on whether the agent is a Legacy Agent or Agent Script Agent — confirm agent type first.

Read `force-app/main/default/bots/<BotApiName>/<BotApiName>.bot-meta.xml`:

- `<agentType>EinsteinServiceAgent</agentType>` → run-as is the `<botUser>` element (a dedicated Salesforce user).
- `<agentType>AgentforceEmployeeAgent</agentType>` → run-as is the logged-in user. There is no `<botUser>` element.

### Step 9A — Service Agent: assign to `<botUser>`

Applies to any `EinsteinServiceAgent`, regardless of authoring style (Legacy Agent or Agent Script Agent). The agent's actions run as the bot's Salesforce user — not as the customer chatting and not as the admin who deployed metadata.

The permission set must include:

1. **`classAccesses`** for **every** Apex class involved: the renderer DTO, the wrapper (if Shape 2), the service class, and any nested types referenced by `@apexClassType`. The CLT framework needs all of them to resolve the type chain at runtime — when any one is missing, the result is either a runtime "insufficient access" error or an empty card.
2. **`objectPermissions`** for every object the action's SOQL queries or DML touches. Read at minimum; add `allowEdit`/`allowCreate` only as the action requires.
3. **`fieldPermissions`** for every **non-system** field the action reads or writes. System fields are covered separately — see the license restrictions below.
4. **`flowAccesses`** for any Flow named in `invocationTarget` (Legacy Agent) or referenced by `target: "flow://..."` (Agent Script Agent).

#### Auto-generated permission set (Agent Script)

Publishing an Agent Script auto-generates a permission set named `NextGen_{ID}_Permissions` and assigns it to the agent's bot user. **This permission set starts empty** — it's a placeholder, not a complete grant. Author and deploy your own perm set in addition. You can either:

- Add your `classAccesses`/`objectPermissions`/`fieldPermissions` to the auto-generated `NextGen_{ID}_Permissions` (the `{ID}` changes per publish — fragile), or
- Author your own permset (e.g., `Account_Health_Access`) and assign it to the bot user alongside the auto-generated one. Recommended.

#### Einstein Agent User license restrictions

The bot user for Service Agents typically runs on the **Einstein Agent User** profile, which has license-level restrictions that surface at perm set deploy time. The deploy errors look like metadata issues but are license enforcement; treat them accordingly.

| Restriction | Symptom | Fix |
|---|---|---|
| `viewAllRecords` not supported on this license | Deploy error: *"The user license doesn't allow the permission: View All {Object}"* | Set `<viewAllRecords>false</viewAllRecords>` (and likewise `modifyAllRecords`). Use sharing rules if the bot user needs broader visibility. |
| `modifyAllRecords` not supported | Same shape of error | Same — set to `false`. |
| Auto-number fields (e.g., `CaseNumber`) | Deploy error: *"You cannot deploy to a required field: {Object.{Field}}"* | **Remove the `<fieldPermissions>` block entirely.** Auto-number fields are always readable on this license; you cannot grant FLS explicitly. |
| System date fields (`CreatedDate`, `ClosedDate`, `LastModifiedDate`, `SystemModstamp`) | Same shape of error | **Remove the `<fieldPermissions>` block entirely.** Same as above — always readable, no explicit grant possible. |
| System audit fields (`CreatedById`, `LastModifiedById`, `OwnerId`) | May fail with the same error | Remove the block; rely on baseline license access. |

**Key insight:** your Apex SOQL can still `SELECT` these system fields without explicit FLS grants. The Einstein Agent User license grants baseline read access; you just can't *declare* it in the permset XML. If your permset deploy fails on a system field, delete the block and redeploy.

#### Assigning the permset

```bash
# 1) Read <botUser> from the bot's .bot-meta.xml.
# 2) Confirm the user exists in the target org:
sf data query -o <target-org-alias> \
  -q "SELECT Id, Username, IsActive FROM User WHERE Username = '<botUser-username>'"

# 3) Assign the widget permission set to THAT user — not to your deploy user:
sf org assign permset -n Account_Health_Access -o <target-org-alias> \
  --on-behalf-of <botUser-username>
```

**Common pitfall:** running `sf org assign permset` without `--on-behalf-of` when your CLI user is not `<botUser>`. The assignment succeeds for your testing user, but the chat surface (Enhanced Web Chat or Lightning Agentforce panel) still returns runtime permission errors because the bot user doesn't have the permset.

If `<botUser>` in source doesn't match the org (recreated bot, refreshed sandbox), retrieve the bot from the org or check `Setup → Agentforce Agents → [agent]` for the live username.

### Step 9B — Employee Agent: assign to actual end users

Applies to any `AgentforceEmployeeAgent`, regardless of authoring style (Legacy Agent or Agent Script Agent). The action runs as the human user who clicked the Einstein/Agentforce icon. The permission set has to be assigned to **every end user** who'll use the agent — typically via a Permission Set Group rolled out alongside whatever role/profile changes the broader feature needs.

The permission set must include:

1. **`classAccesses`** for the DTO class **and** every Apex service class targeted by an action (Legacy Agent `invocationTargetType: apex` or Agent Script Agent `target: "apex://..."`).
2. **`flowAccesses`** for every Flow targeted by an action (Legacy Agent `invocationTargetType: flow` or Agent Script Agent `target: "flow://..."`).

```bash
# Assign to a specific user (test):
sf org assign permset -n Account_Health_Access -o <target-org-alias> \
  --on-behalf-of <enduser@example.com>

# Or to the running CLI user (your own admin/test user):
sf org assign permset -n Account_Health_Access -o <target-org-alias>
```

For rollout, fold the permset into a Permission Set Group and assign that to the role/profile that needs it.

### Step 9C (ECv2 in Experience Cloud Sites): Mirror site membership and share a domain

Applies when ECv2 is embedded in an Experience Cloud site (the customer-facing scenario for Service Agents). When this is misconfigured, the symptom is **HTTP 401 Unauthorized** in the browser Network tab — typically against Connect APIs (`/services/data/...`), UI APIs (`/ui-api/object-info/*`), or `@wire`/imperative Apex calls made from inside the rendered LWC. The CLT/LWC running in ECv2 cannot resolve the logged-in site user's session because the ECv2 iframe runs in the auto-generated **ESW site**, not the Experience Cloud site, and the two sites' member lists don't match.

**Mirror Experience Cloud site membership onto the ESW site:**

1. Setup → Feature Settings → Digital Experiences → All Sites.
2. Find your ESW site — its name is `ESW_<deploymentName>_<numbers>`. Click **Workspaces**.
3. Administration → **Members**.
4. Under **Select Profiles**, add every profile that has chat access on the parent Experience Cloud site.
5. Under **Select Permission Sets**, add every permission set that has chat access on the parent site.
6. Save.
7. Republish the Embedded Service Deployment (Step 8.6).
8. Have the affected user **log out and log back in** — a refresh is not enough; the ESW session needs to re-resolve.

**Important considerations:**

- **Membership must match exactly.** If a profile or permission set is used by customers on the Experience Cloud site but is missing from the ESW site's member list, those specific users still see 401s. Mirror, don't approximate.
- **Both sites must share a top-level domain.** The cross-site session resolution relies on shared cookies, which require shared domain. If your ESW site is served from a different top-level domain than the Experience Cloud site, the context share fails regardless of membership. Customize the ESW site domain (Setup → Embedded Service Deployments → your deployment → ESW site domain settings) to match the Experience Cloud site's domain.
- **Keep the Guest User scope narrow.** Granting object/field perms or business-logic Apex to the Guest User as a 401 workaround exposes a public endpoint to the internet. The correct fix for 401s is membership + domain. The narrowly-scoped Guest User Apex grants required for CLT *deserialization* are a separate concern — see [Step 9D](#step-9d-service-agent--ecv2-guest-user-clt-class-access).

### Step 9D — Service Agent + ECv2: Guest User CLT class access

Applies to Service Agents rendered in Enhanced Web Chat v2 on a **public, unauthenticated** Experience Cloud / ESW site (the most common Service Agent deployment shape). In this scenario there are **two distinct user contexts** that both need a slice of perm-set access — and they need different slices.

| Context | Who | Runs as | Needs |
|---|---|---|---|
| **Agent runtime** (Step 9A) | The bot user (`<botUser>`) | Server-side Apex execution | Apex class access + object/field perms for the action's SOQL/DML |
| **Browser render** (this step) | The **Guest User** of the ESW / Experience Cloud site | Client-side LWC mount | Apex class access **only** — no object/field perms |

The split exists because the action's data query already ran server-side as the bot user; the LWC just receives the pre-queried structured payload and renders it. The platform still needs to **resolve** the `@apexClassType` type chain in the guest's browser context to deserialize the payload onto `@api value`. Without Apex class access on the Guest User, the LWC mounts with `value` undefined and the card renders blank — even though the agent's `/sse` response shows `formatType: ExperienceType` and the structured data flowed through.

#### What to grant

Author a separate, narrowly-scoped permset for the Guest User. **Apex class access only** — exactly the same `classAccesses` blocks as the agent runtime perm set, no objects, no fields.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">
    <classAccesses>
        <apexClass>CaseSubmissionService</apexClass>   <!-- service + inner DTO/wrapper classes -->
        <enabled>true</enabled>
    </classAccesses>
    <!-- Plus any standalone wrapper class (Shape 2) or any other class referenced via @apexClassType -->

    <description>Guest User access for CLT deserialization in ECv2.</description>
    <hasActivationRequired>false</hasActivationRequired>
    <label>Case Submission Guest User Access</label>
</PermissionSet>
```

#### What NOT to grant

- **No object permissions.** The Guest User must not be able to query the underlying objects directly — the bot user already did that server-side, and broadening Guest User read on Case/Account/etc. exposes those objects to anyone who can reach the public site.
- **No field permissions.** Same reasoning.
- **No access to business-logic Apex.** Only the CLT type chain (DTO, service, wrapper, nested types). If the renderer LWC also calls a separate `@AuraEnabled` controller for additional client-side data, that's a different scenario — and a stronger reason to refactor the data flow so the bot user owns it.

#### Assigning to the right Guest User

Each Experience Cloud / ESW site has its own dedicated Guest User account. Assign the permset to **every** site's Guest User where the chat widget renders.

1. Setup → Digital Experiences → All Sites.
2. For each relevant site (the parent Experience Cloud site **and** the auto-generated `ESW_<deploymentName>_<numbers>` site), open the site and note the **Guest User** field. Each site has a distinct Guest User username.
3. Assign the Guest User permset to each:

```bash
sf org assign permset -n Account_Health_Guest_Access -o <target-org-alias> \
  --on-behalf-of <site-guest-user-username>
```

Or via UI: Setup → Permission Sets → your Guest permset → Manage Assignments → Add Assignments.

#### Authenticated ECv2 sites (Credential-Based User Verification)

If your Experience Cloud site uses Credential-Based User Verification, the runtime user inside the iframe is the authenticated site user, **not** the Guest User. In that case, the relevant grant is the authenticated user's profile/permset, and the Guest User permset becomes a fallback that should never actually be hit. The membership + domain requirements in [Step 9C](#step-9c-ecv2-in-experience-cloud-sites-mirror-site-membership-and-share-a-domain) are what gate the authenticated path; this step's Guest User grants are what gate the unauthenticated path.

A site that supports both authenticated and unauthenticated visitors needs both: the authenticated profile/permset (for logged-in users) and the Guest User permset (for anyone hitting the site without logging in). Both perm sets only need CLT class access — no business-data permissions.

---

## Troubleshooting

### Symptom: The action runs successfully but the chat shows only plain text

This is the most frequent issue, and it's a planner-instruction issue rather than a code one. The planner did not emit `show_command` for the displayable output, so the structured payload was never sent down to the chat client. Confirm by opening DevTools on the chat iframe (see [Console iframe context](#console-iframe-context) below), filtering Network for `messages/stream`, and looking at the response's `result` field. An empty array means the planner did not emit `show_command`.

The fix is in two places:

1. **The topic action's description** (Legacy Agent: `<masterLabel>` / `<description>` on the `GenAiFunction` and `<localActions>` entry; Agent Script Agent: the action's `description:` line in `.agent`). Restate it to mention the card by output key — e.g., "Submits a support case and presents the `case_result` card to the user."
2. **The topic / subagent reasoning instructions** (Legacy Agent: topic `genAiPluginInstructions`; Agent Script Agent: `subagent.reasoning.instructions`). Use the directive pattern shown in [Step 6](#step-6-legacy-agent-wire-the-topic-and-write-show_command-instructions) / [Step 5-DSL](#step-5-dsl-declare-the-action-and-bind-the-displayable-output-type) — name the output by key, use `MUST present` / `ALWAYS show` / `Do NOT rewrite`, and explain *why*.

### Symptom: The chat shows a paragraph of text, and you don't see `#### YourComponentName input:` anywhere in the iframe console

The LWC never mounted. Same root cause as the previous symptom from a different angle — the structured payload didn't reach the client. The LWC was never asked to render. Same fix: tighten the topic action description and the topic / subagent reasoning instructions to drive `show_command`.

If you do see `#### YourComponentName input: undefined` or a similarly empty value, that's a different scenario — the LWC mounted but the runtime didn't deliver `value` correctly. Check that the GenAi output schema (Legacy Agent) or `.agent` outputs (Agent Script Agent) names align with what your DTO is returning.

### Symptom: Deploy fails with `unevaluatedProperties` error

`renderer.json` contains a field beyond `definition`. The renderer schema is locked with `unevaluatedProperties: false`, so any extra field rejects the deploy. The most frequent cause is an `attributes` block, which appears in some older sample code. Remove it. The renderer should match the example in Step 2 exactly — `definition` only.

### Symptom: Deploy of the planner bundle fails with "Agent is Active"

Legacy Agent only. The planner bundle can't be updated while the agent is active because changes to local actions or topic instructions could affect in-flight conversations. Deactivate the agent in `Setup → Agentforce Agents → [agent]`, deploy, then reactivate. This is also scriptable via metadata API; the manual path is fine for one-off changes.

### Symptom: `#### YourComponent input:` shows up in the console with the right data, but the component renders blank

Two common causes:

1. **A getter is reading a field name that doesn't exist on `value`.** `this.value?.cseNumber` (typo) returns `undefined` without throwing, and the `?? ''` default leaves the rendered field empty. Inspect `this.value` directly in the console — confirm it has every property name the LWC's getters reference. Apex `@InvocableVariable` field name ↔ LWC `this.value?.<fieldName>` is a string-match pairing on every field; a typo on either side leaves only that field blank.
2. **The template is binding to a getter that returns the wrong shape.** `{caseNumber}` works for a string; if the underlying field is an Apex `List` or nested object, the template renders `[object Object]` or empty. Check that getter return types match what the template expects.

(JSON-blob renderers fail differently — see [Appendix E](#appendix-e-json-blob-pattern-alternative).)

### Symptom: The renderer works in incognito but not in your regular browser

The browser has a stale Embedded Service Deployment snippet cached. Republish the Embedded Service Deployment (`Setup → Embedded Service Deployments → [deployment] → Publish`) or do a hard refresh with cache clearing. The chat client snippet is cached aggressively, and the older cached snippet doesn't know about the new Lightning Type.

### Symptom: The LWC renders for some turns and the same input produces a plain-text reply on others

Planner non-determinism. The instructions are strong enough that the planner emits `show_command` most of the time but not consistently. Tighten the instructions — replace softer phrasing ("you should show", "consider showing") with absolute language ("you MUST present", "ALWAYS show", "Do NOT rewrite as plain text"). Also helpful: include a sentence explaining *why*, e.g. "the interactive UI is contained in the output and must be displayed as-is." That nudge biases the planner toward `show_command` more reliably than imperatives alone.

### Symptom: The component renders in Agent Builder's preview but not in actual chat

Agent Builder's preview path uses a different client renderer than the production surfaces. Builder preview is not a sufficient validation for production behavior. Test in the actual surface(s) you'll deploy to:

- **Enhanced Web Chat v2:** the Embedded Service Deployment via "Test Enhanced Web Chat" (incognito).
- **Lightning Agentforce panel:** open the panel on a Lightning page that gives the agent the page context it expects.

This is independent of authoring style — the surface mismatch with Builder preview is the same for both Legacy Agents and Agent Script Agents.

### Symptom: Action errors out with "insufficient access," or the Flow returns no data

The run-as user lacks Apex class access, Flow access, or both. Run-as user follows agent type, not path:

- **Service Agent (`EinsteinServiceAgent`):** the permission set is assigned to your CLI user instead of `<botUser>`. The Service Agent runs as `<botUser>`. Use `sf org assign permset --on-behalf-of <botUser>`.
- **Employee Agent (`AgentforceEmployeeAgent`):** the permset is on your admin user, but the test is running as a sales rep without it. The action runs as the logged-in user — either assign to that user, or switch to the admin user for testing.

The permission set must include `classAccesses` for the DTO class and every Apex service class targeted by an action, plus `flowAccesses` for every Flow targeted by an action.

### Symptom: Card renders for the Employee Agent but not the Service Agent (or: blank card on a public site)

Two-layer permission gap. The bot user has the permset (the action ran), but the Guest User of the ESW / Experience Cloud site lacks `classAccesses` for the CLT type chain. The LWC mounts but `value` deserializes as undefined because the type can't be resolved in the browser context.

Fix: author the Guest User permset per [Step 9D](#step-9d-service-agent--ecv2-guest-user-clt-class-access) — Apex class access only — and assign it to **every** site's Guest User where the widget renders. Keep the Guest User permset narrow; the only thing missing is the CLT class chain resolution.

If the card renders on one Experience Cloud site but not another, the permset is assigned to one site's Guest User and not the other. Each site has its own Guest User account.

### Symptom: Permset deploy fails with "The user license doesn't allow the permission: View All {Object}" (or "Modify All")

Einstein Agent User license restriction. Set `<viewAllRecords>false</viewAllRecords>` and `<modifyAllRecords>false</modifyAllRecords>` on every `<objectPermissions>` block. The Service Agent's bot user runs on a license that doesn't grant these regardless of permset declaration. When the bot user needs cross-record visibility, use sharing rules instead.

### Symptom: Permset deploy fails with "You cannot deploy to a required field: {Object.Field}"

The `<fieldPermissions>` block is targeting a field the Einstein Agent User license treats as always-readable — typically auto-number fields (`CaseNumber`), system date fields (`CreatedDate`, `ClosedDate`, `LastModifiedDate`, `SystemModstamp`), or system audit fields (`CreatedById`, `LastModifiedById`, `OwnerId`).

Fix: **remove the `<fieldPermissions>` block for that field entirely.** Apex SOQL on the bot user can still SELECT these fields — baseline license access covers them — you just can't grant FLS explicitly.

### Symptom: Chat shows raw structured data with "Entry 1/2" headers instead of the LWC card

The action ran and the structured payload reached the chat client, but the platform fell back to its default raw-data renderer. Three causes in order of frequency:

1. **Output Rendering not configured in Agent Builder UI.** Even with `complex_data_type_name` correctly set in the `.agent` file, the per-action UI binding does not always auto-configure on publish — verify it after every publish. Per [Step 8.5](#step-85-verify-output-rendering-in-agent-builder-ui), open the action in Agent Builder, expand Advanced Settings, and set Output Rendering to your custom Lightning type.
2. **(Service Agents) Enhanced Chat v1 still active.** CLTs render only in v2. Setup → Embedded Service Deployments → if you see "Switch to V2," you're on v1. Switch and republish.
3. **(Service Agents) Adaptive Response Formats enabled.** Disable in Agent Builder → Connections menu, then republish the ESD.

### Symptom: "property X was not found in the available list of properties: [...]"

The action's output parameter name in the `.agent` file (Agent Script Agent) or GenAi schema (Legacy Agent) does not match the field name on the wrapper / `Response` class. Apex `Response.<field>` ↔ `outputs.<key>` is a string-match pairing; renaming one without the other prevents the platform from finding the field on the returned object.

Fix: re-align the names. After a recent field rename, you may also need to delete and recreate the agent action (next symptom).

### Symptom: After Apex structural changes, the renderer no longer works

Adding, removing, or renaming fields on the response type or wrapper class can leave the agent action holding a stale snapshot of the type definition. Symptoms include "property not found," missing fields in the LWC, or rendering that worked before an Apex deploy and not after.

Fix: in Agent Builder, **delete and recreate the agent action**, then republish. The action caches the type definition at creation time; recreation forces a re-projection of the current Apex shape.

### Symptom: "Something went wrong" when opening the Agentforce header panel

(Agent Script only.) `sf agent publish` only generates a `Messaging` plannerSurface. The header panel runtime requires `CustomerWebClient`. Builder Preview behaves correctly regardless. Apply the [Step 8.4 patch](#step-84-agent-script-patch-customerwebclient-surface-for-header-panel) — reapply it after every `sf agent publish`.

### Symptom: CLTs don't render in Agent Builder Preview

The agent is in Draft mode. CLTs render in Builder Preview only when the agent is **activated** — known platform limitation. Activate the agent first, then preview.

### Symptom: "Unsupported Data Type" warning in Agent Builder

Shown in the **Map to Variable** parameter for displayable CLT outputs. **Expected and harmless** — you cannot map a complex CLT output to a Flow variable, but rendering still works.

### Symptom: HTTP 401 Unauthorized in Network tab when the rendered LWC calls Salesforce APIs

Applies when ECv2 is embedded in an Experience Cloud site. The LWC mounted but its `@wire`/imperative Apex/Connect API/UI API calls return 401. The ECv2 iframe is running in the auto-generated ESW site without the logged-in user's context. Two causes — both typically need addressing:

1. **ESW site membership doesn't mirror the Experience Cloud site's membership.** Add the same profiles + permission sets to the ESW site. See [Step 9C](#step-9c-ecv2-in-experience-cloud-sites-mirror-site-membership-and-share-a-domain).
2. **ESW site and Experience Cloud site are on different top-level domains.** Cross-site session resolution requires shared cookies, which require shared domain. Customize the ESW site domain to match.

After mirroring members or changing the domain, **log out and log back in** — a page refresh isn't enough.

### Symptom: Input form fields render as plain text (script agents on ECv2)

Known platform limitation, **W-22250928**. Affects input CLTs (editor LWC) only on script agents over the ECv2 connection. Output renderers behave correctly. Until the fix lands, plan around input CLTs for this combination — collect the inputs as separate text turns, or use an Employee Agent for input-heavy flows.

### Symptom: GenAiFunction deploy fails with a generic "unexpected error"

The `lightning:type` reference in the GenAi output schema is validated against an existing LightningTypeBundle at deploy time. If the LT and LWC haven't been deployed yet, the GenAiFunction deploy can't resolve the type and fails. Deploy the LightningTypeBundle and LWC first, then the GenAiFunction — this is why the [Legacy Agent deploy order](#legacy-agent-deploy-order) puts step 3 before step 4.

### Symptom: `sf agent preview --use-live-actions --authoring-bundle` fails with HTTP 400 "Validation failed... complex_data_type_name"

Full error shape from `/v1.1/preview/sessions`:

> `Validation failed for action '<actionName>' due to the invalid value for attribute 'complex_data_type_name' for the output parameter '<outputName>'. To fix, update the 'complex_data_type_name' attribute value for the output parameter '<outputName>' from 'c__<lightningType>' to '@apexClassType/c__<ClassName>'.`

**The validator's suggested "fix" is incorrect — do not apply it.** Replacing `c__<lightningType>` with `@apexClassType/c__<ClassName>` in the `.agent` file (or in Legacy Agent `output/schema.json`) bypasses the LightningType bundle entirely; the LWC will not mount and chat will show plain text instead of the custom renderer. The action-side reference is correct as-is.

**The underlying issue is in the LightningType bundle's `schema.json`** — it is missing the `c__` namespace prefix on `@apexClassType/...`. The strict ephemeral preview validator requires the prefix; the publish-and-activate path historically did not, which is why a published BotVersion can render correctly while the live-actions preview against the same source fails.

Diagnostic command:

```bash
rg -n '"@apexClassType/(?!c__)' force-app/main/default/lightningTypes --glob 'schema.json'
```

Every match needs the `c__` prefix.

**Resolution depends on whether the LightningType is already referenced by an active BotVersion:**

- **Not yet referenced** (newly authored LT, or LT only used by inactive/draft BotVersions): edit `schema.json` to insert the `c__` prefix, redeploy the LightningTypeBundle, retry the preview. Done.
- **Already referenced by an active BotVersion**: the schema is **immutable**. Redeploy returns *"Schema update contains breaking changes: '...' is an invalid value for $.lightning:type. You can only add, edit, or delete this keyword if the parent object contains the lightning:type keyword."* In this state, in-place repair is not available — the path forward is to author a new LightningTypeBundle (different API name) with the correct `@apexClassType/c__...` value and update every action that referenced the old LT. Because the migration cost is high, **the safest approach is to get the prefix right at first creation.** See the pre-deploy sanity check above and Step 2 hard rules.

**Prevention checklist before any new LT is committed or deployed:**

1. `rg -n '"@apexClassType/(?!c__)' force-app/main/default/lightningTypes --glob 'schema.json'` returns zero matches.
2. Every new LT's `schema.json` `lightning:type` value matches the form `@apexClassType/c__<ClassName>`.
3. The action-side reference (`complex_data_type_name` in Agent Script Agent, `lightning:type` in Legacy Agent `output/schema.json`) uses `c__<lightningTypeFolderName>` — this part was already correct in your existing examples and stays unchanged.

### Network-level diagnosis

In DevTools → Network, filter on `messages/stream`. Each agent turn produces one of these requests; the response body has a `result` array.

- **`show_command` emitted:** `result` contains one or more `{ "type": "copilotActionOutput/...", "value": {...} }` blocks. The `value` object is what your LWC receives as `@api value`.
- **`show_command` not emitted:** `result: []`. The agent's structured output existed inside Salesforce but was not selected for rendering.

When `result: []`, the fix lies in the topic action description and the topic / subagent reasoning instructions, not in code.

### Console iframe context

The chat widget runs inside an iframe. The parent page console does not show LWC logs from the chat widget. In DevTools, switch the console context dropdown to the **Agentforce Messaging iframe** (not "top"). Once in the iframe context, the `#### YourComponent input:` breadcrumb and any `console.error` from the component become visible. Without this switch, the console appears empty and the LWC's own logs are hidden from view.

### Where to author `show_command` directives

Two artifacts drive whether the planner emits `show_command` for a displayable output:

1. **Topic action description.** The short prose attached to the action itself — `<masterLabel>` / `<description>` on the `GenAiFunction` (Legacy Agent), and the `description:` line on the action block in `.agent` (Agent Script Agent). Mention the card by output key in present tense — e.g., "Submits a support case and presents the `case_result` card to the user."
2. **Topic / subagent reasoning instructions.** The longer authored prose that governs the topic — `genAiPluginInstructions` on the topic / `<localTopics>` (Legacy Agent), or `subagent.reasoning.instructions` (Agent Script Agent).

Reasoning instruction template:

```
CRITICAL: After the "Submit Case" action completes, you MUST present
the case_result output to the user. ALWAYS show the structured action
output (the Case Result card). Do NOT rewrite, restate, or summarize the
case details as plain text or bullet lists — the interactive UI is contained
in the case_result output and must be displayed as-is.
```

Three things make the directive land:

1. **Name the displayable output by key** (`case_result`). Without this, the planner doesn't know which output to render.
2. **Use directive language** — `MUST present`, `ALWAYS show`, `Do NOT rewrite`. Soft phrasing produces inconsistent rendering.
3. **Explain *why*** — "the interactive UI is contained in the output and must be displayed as-is."

Compare directive vs. vague phrasing:

| Directive (renders the card) | Vague (summarizes to text) |
|---|---|
| "present the user with the Case Result card (from the action's case_result output)" | "briefly summarize the case details for the user" |
| Names the displayable output by key | Doesn't reference the output by key |

---

## Pre-deploy sanity check

Run through this list before declaring the work complete. Every item below is a verification step that catches a real-world misalignment.

### Metadata chain

- Apex **renderer** DTO (the small dedicated class — not a reused domain DTO) has `global` access, `@JsonAccess(serializable='always' deserializable='always')`, and `@AuraEnabled` on its single `String` field.
- LightningType `schema.json` references the Apex class via `@apexClassType/c__<ClassName>`. **The `c__` namespace prefix is required** in any org without an installed managed-package namespace (the standard case). The unprefixed form (`@apexClassType/<ClassName>`) deploys cleanly, passes static `sf agent validate authoring-bundle`, and can render in production for an already-published BotVersion — but the `sf agent preview --use-live-actions --authoring-bundle` validator (`/v1.1/preview/sessions`) rejects it with HTTP 400. Once the LightningTypeBundle is referenced by an active BotVersion its `lightning:type` becomes immutable (deploy returns *"Schema update contains breaking changes"*), so the prefix cannot be added in place. Set the prefix at first creation. Pre-flight scanner that should return zero matches:

  ```bash
  rg -n '"@apexClassType/(?!c__)' force-app/main/default/lightningTypes --glob 'schema.json'
  ```
- Renderer has only `definition`. No `attributes` block. Channel folder picked by agent type: `lightningDesktopGenAi/` for Employee Agents, `enhancedWebChat/` for Service Agents, both for cross-channel coverage.
- (Legacy Agent) GenAi output schema has `copilotAction:isDisplayable: true` and the right `lightning:type: c__<lightningType>`.
- (Legacy Agent) Flow output variable name matches GenAi schema property name **exactly**.
- (Agent Script Agent) `.agent` action output has `complex_data_type_name: "c__<lightningType>"`, `is_displayable: True`, and `filter_from_agent: False` (canonical pairing per `agent-script-recipes`).
- (Agent Script Agent) Apex `Response` field name matches `.agent` outputs key **exactly**.
- All names align across the five files (Apex class, LT, LWC, GenAi, Flow / `.agent`).

### LWC bundle wiring

- Renderer bundle: `<target>lightning__AgentforceOutput</target>` + `<targetConfigs>` with `<sourceType name="c__<lightningType>"/>`.
- Editor bundle: `<target>lightning__AgentforceInput</target>` + `<targetConfigs>` with `<targetType name="c__<lightningType>"/>`.
- Separate bundles per role — do not combine Input + Output into one LWC.
- `sourceType` is renderer-only; `targetType` is editor-only. Confirm each is on the correct bundle.

### Forbidden metadata

- No `lightningSnapin__ChatMessage` target in the LWC's `js-meta.xml`.
- No `attributes` block in any `renderer.json` — schema is locked to `definition` only.

### LWC quality

- Renderer: simple `@api value;`, no getter/setter. Editor: `@api value` getter/setter that hydrates internal state, plus `@api readOnly`.
- One `get <fieldName>()` per Apex `@InvocableVariable`, returning `this.value?.<fieldName> ?? <default>`.
- `console.log('#### ComponentName input:', this.value);` in `connectedCallback()` — the `####` breadcrumb.
- Sensible defaults on every getter so missing fields render cleanly instead of breaking the template.
- (JSON-blob renderers only — see Appendix E — also need `connectedCallback()` `JSON.parse` wrapped in try/catch and a user-visible `errorMessage` slot.)

### Planner integration

- Topic / subagent instructions explicitly say "present" or "show" the displayable output.
- Instructions include "Do NOT rewrite as plain text" or equivalent.
- (Agent Script Agent, optional) If your action uses the paired-narrative pattern, instructions distinguish "use narrative for color, show card as-is."

### Deploy and run

- Order followed: Apex DTO → (Flow if Legacy Agent) → LT + LWC → action declaration → permset → planner bundle (Legacy Agent) or `sf agent publish` (Agent Script Agent).
- Permset assigned to the right user based on **agent type** — `<botUser>` for Service Agents, end users for Employee Agents (independent of authoring style).
- (Agent Script Agent only) New BotVersion confirmed active in `Setup → Agentforce` after `sf agent activate`.
- Tested in the target surface: Embedded Service Deployment republished and tested via Test Enhanced Web Chat in incognito (Enhanced Web Chat v2), or the Agentforce panel opened on a relevant Lightning page (Lightning Agentforce panel).

---

## Appendix A: Legacy Agent deploy checklist

```
- [ ] 1. Apex DTO class deployed
- [ ] 2. Flow deployed and Active
- [ ] 3. LightningTypeBundle + LWC deployed (before GenAiFunction)
- [ ] 4. GenAiFunction deployed (with output schema)
- [ ] 5. Permission set deployed (classAccesses + flowAccesses)
- [ ] 6. Permission set assigned based on AGENT TYPE (not path):
         Service Agent → assign to <botUser> via
           sf org assign permset --on-behalf-of <botUser>
         Employee Agent → assign to actual end users (typically via
           a Permission Set Group)
- [ ] 7. Agent deactivated
- [ ] 8. GenAiPlannerBundle deployed (topic linked to action via
         localActionLinks + localActions; topic instructions include
         explicit show_command language)
- [ ] 9. Agent reactivated
- [ ] 10. Tested in the target surface:
          Enhanced Web Chat v2 → Embedded Service Deployment published,
            tested in incognito via Test Enhanced Web Chat
          Lightning Agentforce panel → opened on a relevant Lightning page
```

---

## Appendix B: Agent Script Agent deploy checklist

```
- [ ] 1. Service Apex class deployed (e.g. CaseSubmissionService) —
         contains the renderer DTO (typed-fields inner class with @InvocableVariable
         on each rendered field), the request/response wrappers (with field names
         that MUST match .agent inputs.<key> / outputs.<key>), and the
         @InvocableMethod returning List<wrapper>.
         (For Shape 2: the wrapper lives in its own top-level class instead of
         inside the service. Same matching rules.)
- [ ] 2. (Reserved — typed-fields pattern combines DTO + wrapper + service in
         one Apex file. Skip this step.)
- [ ] 3. LightningTypeBundle + LWC deployed together
         (LightningType schema.json references the inner class via $:
         "@apexClassType/c__CaseSubmissionService$CaseResult")
- [ ] 4. Agent runtime permission set deployed (classAccesses for DTO + service
         classes; objectPermissions for queried objects with viewAllRecords/
         modifyAllRecords = false on Einstein Agent User license; fieldPermissions
         for non-system fields only — NO blocks for auto-number, system date, or
         system audit fields; flowAccesses ONLY if any action uses target: "flow://...")
- [ ] 5. (Service Agent + ECv2 on public site) Guest User permission set deployed —
         classAccesses ONLY for the same CLT class chain. No objects, no fields.
- [ ] 6. .agent file edited: action declared with target: "apex://...",
         output has complex_data_type_name + is_displayable: True +
         filter_from_agent: False
- [ ] 7. Subagent reasoning.instructions explicitly say
         "present the <output> output to the user" / "show the structured
         action output"
- [ ] 8. sf agent validate authoring-bundle --api-name <Bundle>  (0 errors)
- [ ] 9. sf agent publish authoring-bundle --api-name <Bundle>  (new BotVersion v<N>)
- [ ] 10. sf agent activate --api-name <Bundle> --version <N>
- [ ] 11. Permission sets assigned:
          Service Agent → agent runtime permset to <botUser> via
            sf org assign permset --on-behalf-of <botUser>
          Service Agent + ECv2 on public site → Guest User permset to EVERY
            site's Guest User (find at Setup → Digital Experiences → All Sites)
          Employee Agent → agent runtime permset to actual end users
            (no botUser, no Guest User scenario)
- [ ] 12. Tested in the target surface:
          Enhanced Web Chat v2 → Embedded Service Deployment published,
            tested in incognito via Test Enhanced Web Chat
          Lightning Agentforce panel → opened on a relevant Lightning page
```

---

## Appendix C: Reference templates

Copy-paste templates for the typed-fields pattern. Substitute `{{ServiceClassName}}`, `{{DtoClassName}}`, `{{lightningTypeFolderName}}`, `{{lwcComponentName}}` etc. as you go. For the JSON-blob pattern, see [Appendix E](#appendix-e-json-blob-pattern-alternative).

### Apex service with inner DTO + wrapper (typed fields, Agent Script Agent)

```apex
public with sharing class {{ServiceClassName}} {

    // Renderer DTO — referenced by schema.json as @apexClassType/c__{{ServiceClassName}}${{DtoClassName}}
    public class {{DtoClassName}} {
        @InvocableVariable(label='{{Field 1 Label}}') public String {{field1}};
        @InvocableVariable(label='{{Field 2 Label}}') public String {{field2}};
        @InvocableVariable(label='{{Field 3 Label}}') public Integer {{field3}};
        // ... one @InvocableVariable per field the LWC will render
    }

    // Editor input type (omit if no editor)
    public class {{InputDtoClassName}} {
        @InvocableVariable(label='{{Input 1 Label}}' required=true) public String {{input1}};
        @InvocableVariable(label='{{Input 2 Label}}')               public String {{input2}};
    }

    // Invocable request wrapper. Field name MUST match .agent inputs.<key>.
    public class {{ActionName}}Request {
        @InvocableVariable(required=true)
        public {{InputDtoClassName}} {{inputKey}};
    }

    // Invocable response wrapper. Field names MUST match .agent outputs.<key>.
    public class {{ActionName}}Response {
        @InvocableVariable
        public {{DtoClassName}} {{displayableOutputKey}};

        @InvocableVariable
        public String {{companionOutputKey}};
    }

    @InvocableMethod(label='{{Action Label}}' description='{{Action description}}')
    public static List<{{ActionName}}Response> {{methodName}}(List<{{ActionName}}Request> requests) {
        List<{{ActionName}}Response> responses = new List<{{ActionName}}Response>();
        for ({{ActionName}}Request req : requests) {
            {{InputDtoClassName}} input = req.{{inputKey}};

            // ... business logic ...

            {{DtoClassName}} result = new {{DtoClassName}}();
            result.{{field1}} = /* ... */;
            result.{{field2}} = /* ... */;
            result.{{field3}} = /* ... */;

            {{ActionName}}Response response = new {{ActionName}}Response();
            response.{{displayableOutputKey}} = result;
            response.{{companionOutputKey}} = /* ... */;
            responses.add(response);
        }
        return responses;
    }
}
```

### LightningTypeBundle `schema.json`

```json
{
  "title": "{{Human-Readable Title}}",
  "description": "{{Brief description}}",
  "lightning:type": "@apexClassType/c__{{ServiceClassName}}${{DtoClassName}}"
}
```

For top-level (non-inner) DTO classes, drop the `$`: `"@apexClassType/c__{{TopLevelDtoClassName}}"`.

### LightningTypeBundle `lightningDesktopGenAi/renderer.json`

```json
{
  "renderer": {
    "componentOverrides": {
      "$": {
        "definition": "c/{{lwcComponentName}}"
      }
    }
  }
}
```

### LWC `js-meta.xml` — renderer (output) bundle

```xml
<?xml version="1.0" encoding="UTF-8"?>
<LightningComponentBundle xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <isExposed>true</isExposed>
    <masterLabel>{{Component Label}}</masterLabel>
    <description>{{Component description}}</description>
    <targets>
        <target>lightning__AgentforceOutput</target>
    </targets>
    <targetConfigs>
        <targetConfig targets="lightning__AgentforceOutput">
            <sourceType name="c__{{lightningTypeFolderName}}"/>
        </targetConfig>
    </targetConfigs>
</LightningComponentBundle>
```

### LWC `js-meta.xml` — editor (input) bundle

```xml
<?xml version="1.0" encoding="UTF-8"?>
<LightningComponentBundle xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <isExposed>true</isExposed>
    <masterLabel>{{Component Label}}</masterLabel>
    <description>{{Component description}}</description>
    <targets>
        <target>lightning__AgentforceInput</target>
    </targets>
    <targetConfigs>
        <targetConfig targets="lightning__AgentforceInput">
            <targetType name="c__{{lightningTypeFolderName}}"/>
        </targetConfig>
    </targetConfigs>
</LightningComponentBundle>
```

### LWC JavaScript skeleton (typed-fields renderer)

```javascript
import { LightningElement, api } from 'lwc';

export default class {{ComponentClass}} extends LightningElement {
    @api value;

    connectedCallback() {
        console.log('#### {{ComponentClass}} input:', this.value);
    }

    // One getter per Apex @InvocableVariable field on the DTO.
    get {{field1}}() { return this.value?.{{field1}} ?? ''; }
    get {{field2}}() { return this.value?.{{field2}} ?? ''; }
    get {{field3}}() { return this.value?.{{field3}} ?? 0; }
    // ... etc

    // Computed/derived getters as needed.
    get {{computedField}}() {
        return /* compute from this.value?.<fields> */;
    }
}
```

Bindings in the HTML template are direct: `<p>{{field1}}</p>`, `<lightning-badge label={{field2}}></lightning-badge>`, etc.

### Legacy Agent: `GenAiFunction` `.genAiFunction-meta.xml`

```xml
<?xml version="1.0" encoding="UTF-8"?>
<GenAiFunction xmlns="http://soap.sforce.com/2006/04/metadata">
    <description>{{Action description for the planner}}</description>
    <developerName>{{ActionDevName}}</developerName>
    <invocationTarget>{{FlowApiName}}</invocationTarget>
    <invocationTargetType>flow</invocationTargetType>
    <isConfirmationRequired>false</isConfirmationRequired>
    <isIncludeInProgressIndicator>false</isIncludeInProgressIndicator>
    <localDeveloperName>{{ActionDevName}}</localDeveloperName>
    <masterLabel>{{Action Label}}</masterLabel>
</GenAiFunction>
```

### Legacy Agent: `output/schema.json`

```json
{
  "unevaluatedProperties": false,
  "properties": {
    "{{OutputPropertyName}}": {
      "title": "{{OutputPropertyName}}",
      "description": "{{Description}}",
      "lightning:type": "c__{{lightningTypeName}}",
      "lightning:isPII": false,
      "copilotAction:isDisplayable": true,
      "copilotAction:isUsedByPlanner": true,
      "copilotAction:useHydratedPrompt": false
    }
  },
  "lightning:type": "lightning__objectType"
}
```

### Legacy Agent: Flow output variable

```xml
<variables>
    <name>{{OutputPropertyName}}</name>
    <apexClass>{{ApexClassName}}</apexClass>
    <dataType>Apex</dataType>
    <isCollection>false</isCollection>
    <isInput>false</isInput>
    <isOutput>true</isOutput>
</variables>
```

Flow assignment to populate one DTO field (repeat per field — one assignment per `@InvocableVariable` on the DTO):

```xml
<assignmentItems>
    <assignToReference>{{OutputPropertyName}}.{{fieldName}}</assignToReference>
    <operator>Assign</operator>
    <value>
        <elementReference>{{sourceVariable}}</elementReference>
    </value>
</assignmentItems>
```

### Legacy Agent: `GenAiPlannerBundle` topic action wiring

```xml
<localTopics>
    <fullName>{{TopicId}}</fullName>
    <developerName>{{TopicId}}</developerName>
    <!-- ... scope, description, genAiPluginInstructions ... -->
    <localActionLinks>
        <functionName>{{ActionId}}</functionName>
    </localActionLinks>
    <localActions>
        <fullName>{{ActionId}}</fullName>
        <developerName>{{ActionId}}</developerName>
        <invocationTarget>{{FlowApiName}}</invocationTarget>
        <invocationTargetType>flow</invocationTargetType>
        <isConfirmationRequired>false</isConfirmationRequired>
        <isIncludeInProgressIndicator>true</isIncludeInProgressIndicator>
        <localDeveloperName>{{ActionDevName}}</localDeveloperName>
        <masterLabel>{{Action Label}}</masterLabel>
        <progressIndicatorMessage>Loading...</progressIndicatorMessage>
        <source>{{ActionDevName}}</source>
    </localActions>
</localTopics>
```

`<localActionLinks><functionName>` must match `<localActions><fullName>` for the action you want that topic to call.

### Legacy Agent: Topic show_command instruction template

```
When the user [trigger phrase], invoke "{{Action Label}}" once
with [input guidance].

CRITICAL: After the "{{Action Label}}" action completes, you MUST
present the {{OutputPropertyName}} output to the user. ALWAYS show
the structured action output. Do NOT rewrite or summarize the action
results as plain text. The interactive UI is contained in the action
output and must be displayed as-is.
```

### Agent Script Agent: `.agent` action block

```yaml
subagent {{SubagentName}}:
    label: "{{Subagent Label}}"
    description: "{{What this subagent does}}"
    reasoning:
        instructions: ->
            | {{High-level guidance for the LLM in this subagent.}}

              CRITICAL: After the "{{Action Label}}" action completes, you MUST present
              the {{displayableOutputName}} output to the user. ALWAYS show the structured
              action output. Do NOT rewrite, restate, or summarize the data as plain text —
              the interactive UI is contained in the {{displayableOutputName}} output and
              must be displayed as-is. In your text reply alongside the card, keep it short
              (1-2 sentences) and use the {{narrativeOutputName}} content for coaching color.
        actions:
            {{action_name}}: @actions.{{action_name}}
                with {{inputName}} = ...
                set @variables.{{narrativeResultVar}} = @outputs.{{narrativeOutputName}}

    actions:
        {{action_name}}:
            description: "{{Action description}}"
            label: "{{Action Label}}"
            require_user_confirmation: False
            include_in_progress_indicator: True
            progress_indicator_message: "{{Progress message}}"
            target: "apex://{{ApexClassName}}"        # or "flow://{{FlowApiName}}"
            inputs:
                {{inputName}}: string
                    description: "{{Input description}}"
                    label: "{{Input Label}}"
                    is_required: True
                    complex_data_type_name: "lightning__textType"
            outputs:
                {{displayableOutputName}}: object
                    description: "Structured payload rendered as the {{Card Name}} chat card."
                    label: "{{Card Label}}"
                    complex_data_type_name: "c__{{lightningTypeFolderName}}"
                    filter_from_agent: False
                    is_displayable: True
                success: boolean
                    label: "Success"
                    complex_data_type_name: "lightning__booleanType"
                    filter_from_agent: False
                    is_displayable: False
                message: string
                    label: "Message"
                    complex_data_type_name: "lightning__textType"
                    filter_from_agent: False
                    is_displayable: False
```

Optionally add a paired narrative output (only if your engagement specifically wants longer LLM prose alongside the card):

```yaml
                {{narrativeOutputName}}: string
                    description: "Plain-text narrative for the LLM to weave into its reply."
                    label: "{{Narrative Label}}"
                    complex_data_type_name: "lightning__textType"
                    filter_from_agent: False
                    is_displayable: False
```

### Agent Script Agent: Apex Invocable returning DTO

```apex
public class {{ServiceClassName}} {

    public class Request {
        @InvocableVariable(required=true label='{{Input Label}}')
        public String {{inputName}};
    }

    public class Response {
        @InvocableVariable
        public Boolean success;

        @InvocableVariable(label='{{Card Label}}'
            description='Structured payload for the {{Card Name}} LWC renderer.')
        public {{DtoClassName}} {{displayableOutputName}};    // ← DTO instance the LWC renders

        @InvocableVariable
        public String message;

        // Optional: paired narrative if your engagement wants longer LLM prose alongside the card.
        // @InvocableVariable
        // public String {{narrativeOutputName}};
    }

    @InvocableMethod(label='{{Action Label}}'
        description='{{Action description}}')
    public static List<Response> execute(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            try {
                // ... business logic ...
                response.{{displayableOutputName}} =
                    new {{DtoClassName}}(build{{Card}}JSON(/* ... */));
                response.success = true;
                response.message = '{{Card Name}} retrieved successfully.';
            } catch (Exception e) {
                response.success = false;
                response.message = 'Error: ' + e.getMessage();
                response.{{displayableOutputName}} = new {{DtoClassName}}(
                    '{"error":"' + e.getMessage().replace('"', '\\"') + '"}'
                );
            }
            responses.add(response);
        }
        return responses;
    }
}
```

### Agent Script Agent: Permission set skeleton — agent runtime user (Employee Agent or `<botUser>`)

For Service Agents, this perm set is assigned to `<botUser>`; for Employee Agents, to actual end users (typically via a Permission Set Group).

```xml
<?xml version="1.0" encoding="UTF-8"?>
<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">
    <label>{{Agent Access Label}}</label>
    <description>Action runtime access for {{Agent}} — Apex classes, objects, fields, flows.</description>
    <hasActivationRequired>false</hasActivationRequired>

    <!-- DTO + wrapper + nested types used by every displayable output -->
    <classAccesses>
        <apexClass>{{DtoClassName1}}</apexClass>
        <enabled>true</enabled>
    </classAccesses>

    <!-- Every @InvocableMethod service class targeted by an apex:// action -->
    <classAccesses>
        <apexClass>{{ServiceClassName1}}</apexClass>
        <enabled>true</enabled>
    </classAccesses>

    <!-- Object permissions for every object the action queries or modifies.
         IMPORTANT for Service Agents on Einstein Agent User license:
         viewAllRecords/modifyAllRecords MUST be false — license enforcement, not optional. -->
    <objectPermissions>
        <allowCreate>false</allowCreate>
        <allowDelete>false</allowDelete>
        <allowEdit>true</allowEdit>
        <allowRead>true</allowRead>
        <modifyAllRecords>false</modifyAllRecords>
        <object>{{ObjectApiName}}</object>
        <viewAllRecords>false</viewAllRecords>
    </objectPermissions>

    <!-- Field permissions for every NON-system field the action reads/writes.
         Do NOT add fieldPermissions blocks for auto-number fields (CaseNumber),
         system dates (CreatedDate, ClosedDate, LastModifiedDate, SystemModstamp),
         or system audit fields (CreatedById, LastModifiedById, OwnerId) — the
         Einstein Agent User license rejects them at deploy with "cannot deploy
         to a required field." Baseline license access already covers them. -->
    <fieldPermissions>
        <editable>true</editable>
        <field>{{ObjectApiName}}.{{FieldApiName}}</field>
        <readable>true</readable>
    </fieldPermissions>

    <!-- ONLY include flowAccesses if the .agent has any target: "flow://..." actions -->
    <!--
    <flowAccesses>
        <flow>{{FlowApiName}}</flow>
        <enabled>true</enabled>
    </flowAccesses>
    -->
</PermissionSet>
```

### Agent Script Agent: Permission set skeleton — Guest User (Service Agent + ECv2 only)

A separate, narrowly-scoped perm set for the Guest User of every ESW / Experience Cloud site where the widget renders. **Apex class access only.** No object permissions, no field permissions, no Flow access. See [Step 9D](#step-9d-service-agent--ecv2-guest-user-clt-class-access).

```xml
<?xml version="1.0" encoding="UTF-8"?>
<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">
    <label>{{Agent}} Guest User Access</label>
    <description>CLT type-chain resolution for Guest Users of ECv2 sites. Apex class access only.</description>
    <hasActivationRequired>false</hasActivationRequired>

    <classAccesses>
        <apexClass>{{DtoClassName1}}</apexClass>
        <enabled>true</enabled>
    </classAccesses>
    <classAccesses>
        <apexClass>{{ServiceClassName1}}</apexClass>
        <enabled>true</enabled>
    </classAccesses>
    <!-- Plus any wrapper class (Shape 2) and any nested @apexClassType target.
         Do NOT add objectPermissions or fieldPermissions here — the Guest User
         must not be able to query the underlying objects directly. -->
</PermissionSet>
```

Assign to each site's Guest User (find them at Setup → Digital Experiences → All Sites → site → **Guest User**):

```bash
sf org assign permset -n {{Agent}}_Guest_User_Access -o <target-org-alias> \
  --on-behalf-of <site-guest-user-username>
```

---

## Appendix D: Context variables and follow-on actions (ESW v2)

If your renderer is interactive — buttons that send messages back to the agent, selections that update context — you need to know about ESW v2's context APIs.

### Where Salesforce documents it

| Topic | URL |
|---|---|
| Context Events in Enhanced Web Chat v2 | https://developer.salesforce.com/docs/service/messaging-web/guide/context-events.html |
| `utilAPI.setSessionContext` | https://developer.salesforce.com/docs/service/messaging-web/references/m4w-reference/utilAPI.html |
| Create context variable fields in agent conversations | https://help.salesforce.com/s/articleView?id=service.agent_context_variables.htm&type=5 |
| Use Context Variables in Messaging Conversations | https://help.salesforce.com/s/articleView?id=ai.service_agent_context_variables.htm&type=5 |

The canonical client API for ESW v2 is `embeddedservice_bootstrap.utilAPI` — *not* `embeddedservice_configuration.util`, which appears in older sample code. Call `setSessionContext` only **after** `onEmbeddedMessagingReady`, never inside `initEmbeddedMessaging`.

### Sending an utterance from the LWC (always works for the planner)

If your LWC has a Submit button that should send a message to the agent on the user's behalf:

```javascript
handleSubmit() {
    const payload = this.formatSelectedItems();
    if (window.embeddedservice_bootstrap?.utilAPI?.sendTextMessage) {
        window.embeddedservice_bootstrap.utilAPI
            .sendTextMessage(payload)
            .then(() => { /* ok */ })
            .catch((e) => { console.error(e); });
    }
}
```

In the topic instructions, tell the agent how to read the next-turn user message, e.g. "When the user replies with `SELECTED:` followed by item ids, parse those ids and call the next action."

### Setting session context

Use the exact JSON shape from `setSessionContext` (nested `name` / `value` / `valueType` / `StructuredValue` / `currentPage`). Treat any unofficial `setContextVariable` snippet as suspect until you've verified it on your deployment's bootstrap API.

In topics and action input descriptions, reference `{!$AgentContext.value.currentPage}` (and related paths your context variable definitions expose). To make a downstream action see the data, document the reference in **both**:

1. The topic / plugin instructions ("For Submit X, pass `{!$AgentContext.value.currentPage}` ...").
2. The next action's input description in Builder or metadata, with the same reference.

### Schema constraint

Under `_AgentContext`, the API reference calls out structured fields including `currentPage` (string) and `search` (search object). Common practice is to JSON-stringify a payload into `currentPage` so a downstream action can parse out widget selections. Confirm payload size and format against your org's context variable configuration before relying on it.

---

## Appendix E: JSON-blob pattern (alternative)

> **Reference only.** New work should use typed fields per Step 1. This appendix exists for two reasons: (1) you've inherited an engagement that uses the JSON-blob pattern and need to maintain or extend it, or (2) typed fields can't carry your payload (deeply nested polymorphic data, card shape iterating faster than metadata can keep up, or "Unsupported Data Type" projection failures in older orgs that you cannot resolve).

### When to use it

The JSON-blob pattern keeps the Apex DTO at exactly one `@AuraEnabled @InvocableVariable String` field. The service builds a `Map<String, Object>`, `JSON.serialize()`s it, and hands the string to the DTO. The LWC reads `this.value.<jsonField>` and `JSON.parse`s it in `connectedCallback()`.

The trade-off:

| Concern | Typed fields | JSON blob |
|---|---|---|
| Schema mutability | Locked into immutable `lightning:type` once the bundle is referenced by an active BotVersion | Frozen at one `String`; card shape evolves freely in code |
| Iteration cost | Add/rename/remove field → Apex + LightningType redeploy + agent action recreate | Code-only change; no metadata churn |
| Planner behavior | LLM sees discrete fields; may summarize to text if instructions aren't explicit | LLM sees one opaque `String`; biases planner toward `show_command` more reliably |
| LWC code | One `get` per field, declarative HTML | `JSON.parse` in `connectedCallback()`, try/catch, error sentinel handling |
| Apex tests | Field-by-field assertions | Assert on raw strings or `JSON.deserializeUntyped` |
| Nested data | Hits projection edge cases for deeply nested classes, polymorphic shapes, maps with non-primitive keys | Anything `JSON.serialize` can produce, the LWC can parse |

### DTO class

```apex
@JsonAccess(serializable='always' deserializable='always')
global class Acme_AccountHealthData {

    @AuraEnabled
    global String healthJSON;

    global Acme_AccountHealthData(String healthJSON) {
        this.healthJSON = healthJSON;
    }

    global Acme_AccountHealthData() {
        this.healthJSON = '';
    }
}
```

This pattern uses `global` + `@JsonAccess` + `@AuraEnabled` because the JSON-blob pattern was historically associated with cross-namespace serialization safety and broader managed-package compatibility. The canonical typed-fields pattern doesn't need any of these annotations; the JSON-blob pattern includes them out of inherited convention. `public` would also work in most orgs.

The DTO has two constructors: a parameterless one (for runtime rehydration) and a convenience constructor that takes the JSON string.

### LightningTypeBundle

`lightningTypes/Acme_AccountHealth/Acme_AccountHealth.lightningTypeBundle-meta.xml`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<LightningTypeBundle xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <description>Custom Lightning Type for the Acme account health renderer.</description>
    <isExposed>true</isExposed>
    <masterLabel>Acme Account Health</masterLabel>
</LightningTypeBundle>
```

`lightningTypes/Acme_AccountHealth/schema.json`:

```json
{
  "title": "Acme Account Health",
  "description": "Structured payload for the Acme account health chat card.",
  "lightning:type": "@apexClassType/c__Acme_AccountHealthData"
}
```

`lightningTypes/Acme_AccountHealth/lightningDesktopGenAi/renderer.json`:

```json
{
  "renderer": {
    "componentOverrides": {
      "$": {
        "definition": "c/acmeAccountHealth"
      }
    }
  }
}
```

### LWC

`lwc/acmeAccountHealth/acmeAccountHealth.js`:

```javascript
import { LightningElement, api, track } from 'lwc';

export default class AcmeAccountHealth extends LightningElement {
    @api value;
    @track data = {};
    @track errorMessage = '';

    connectedCallback() {
        console.log('#### AcmeAccountHealth input:', this.value);
        try {
            if (!this.value || !this.value.healthJSON) {
                this.errorMessage = 'No data provided';
                return;
            }
            const raw = this.value.healthJSON;
            const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
            if (parsed?.error) {
                this.errorMessage = parsed.error;
                return;
            }
            this.data = parsed;
        } catch (e) {
            console.error('AcmeAccountHealth parse error:', e);
            this.errorMessage = 'Error loading widget';
        }
    }
}
```

LWC rules specific to the JSON-blob pattern:

- **`@api value` plus `@track data` and `@track errorMessage`.** The `data` slot holds the parsed payload; the `errorMessage` slot renders a user-visible fallback when parsing fails.
- **Parse in `connectedCallback()`.** Runs after `value` is set.
- **Handle a sentinel `error` object.** The Apex service should populate the DTO with `'{"error":"..."}'` on failure; the LWC honors `parsed.error` and renders a graceful "Error loading card" state instead of a blank card.
- **`#### ComponentName input:` breadcrumb.** Single most useful debugging tool.
- **No getter/setter on `value`.** Renderers mount once.

### Agent Script Agent `.agent` action and Apex Invocable

```yaml
subagent AccountIntelligence:
    label: "Account Intelligence"
    description: "Account health and engagement analysis."
    reasoning:
        instructions: ->
            | Use this capability for account health and engagement.

              CRITICAL: After the "Get Account Health" action completes, you MUST
              present the accountHealth output to the user. ALWAYS show the structured
              action output (the Account Health card). Do NOT rewrite, restate, or
              summarize the health data as plain text or bullet lists — the
              interactive UI is contained in the accountHealth output and must be
              displayed as-is.
        actions:
            get_account_health: @actions.get_account_health
                with accountId = ...

    actions:
        get_account_health:
            description: "Assess account health based on recency and risk signals."
            label: "Get Account Health"
            require_user_confirmation: False
            include_in_progress_indicator: True
            progress_indicator_message: "Assessing account health"
            target: "apex://Acme_AccountHealthService"
            inputs:
                accountId: string
                    description: "Salesforce Account Id"
                    label: "Account ID"
                    is_required: True
                    complex_data_type_name: "lightning__textType"
            outputs:
                accountHealth: object
                    description: "Structured payload rendered as the Account Health chat card."
                    label: "Account Health"
                    complex_data_type_name: "c__Acme_AccountHealth"
                    filter_from_agent: False
                    is_displayable: True
                success: boolean
                    label: "Success"
                    complex_data_type_name: "lightning__booleanType"
                    filter_from_agent: False
                    is_displayable: False
                message: string
                    label: "Message"
                    complex_data_type_name: "lightning__textType"
                    filter_from_agent: False
                    is_displayable: False
```

Apex Invocable (Shape 1, inner Response class):

```apex
public with sharing class Acme_AccountHealthService {

    public class Request {
        @InvocableVariable(required=true label='Account ID')
        public String accountId;
    }

    public class Response {
        @InvocableVariable
        public Boolean success;

        @InvocableVariable(label='Account Health Card'
            description='Structured payload for the Acme Account Health LWC renderer.')
        public Acme_AccountHealthData accountHealth;

        @InvocableVariable
        public String message;
    }

    @InvocableMethod(label='Get Account Health'
        description='Assesses the health of a specific account.')
    public static List<Response> execute(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request request : requests) {
            Response response = new Response();
            try {
                // 1. Build domain data using domain DTOs (Acme_DTO inner classes).
                Acme_RawData data = Acme_DataService.build(request.accountId);
                Acme_HealthComputation health = computeHealth(data);

                // 2. Build a Map<String, Object> shaped like the JSON the LWC expects.
                //    Pick only the fields the card renders.
                Map<String, Object> payload = new Map<String, Object>{
                    'accountName'   => data.accountName,
                    'riskScore'     => health.riskScore,
                    'lastTouchDays' => health.daysSinceLastTouch,
                    'topRisks'      => health.topRiskIds
                    // ... etc
                };

                // 3. Wrap the JSON in the renderer DTO and assign.
                response.accountHealth = new Acme_AccountHealthData(JSON.serialize(payload));
                response.success = true;
                response.message = 'Account health retrieved successfully.';
            } catch (Exception e) {
                response.success = false;
                response.message = 'Error: ' + e.getMessage();
                // Always populate the displayable, even on error.
                response.accountHealth = new Acme_AccountHealthData(
                    '{"error":"' + e.getMessage().replace('"','\\"') + '"}'
                );
            }
            responses.add(response);
        }
        return responses;
    }
}
```

### A second JSON-blob example: Daily Priorities

The same shape applies to a list-style card showing the user's daily priorities:

| Layer | Name |
|---|---|
| LightningType folder / API ref | `Acme_DailyPriorities` / `c__Acme_DailyPriorities` |
| LWC bundle | `acmeDailyPriorities` |
| Apex renderer DTO | `Acme_DailyPrioritiesData` (one `@AuraEnabled global String prioritiesJSON` field) |
| Renderer DTO JSON field | `prioritiesJSON` (read by the LWC as `this.value.prioritiesJSON`) |
| Apex service | `Acme_RepDailyWorkloadService` |
| Action displayable output key | `dailyPriorities` |

The service queries the user's tasks/opportunities, computes urgency scoring, builds a `Map<String, Object>` shaped like the card needs, `JSON.serialize`s it, and wraps it in the DTO. The LWC parses the JSON in `connectedCallback()` and renders a list of priority items.

### Domain DTOs vs renderer DTOs

The JSON-blob pattern often coexists with **domain DTOs** that the service uses internally — e.g., `Acme_DTO.AccountData`, `Acme_DTO.TaskData`, etc. These are plain inner classes (no annotations) used by the service to ingest query results and run business logic. They are *not* serialized directly into the renderer DTO — pick the fields you actually want to ship into the `Map<String, Object>` you build in step 2 above.

This separation matters: serializing the domain DTO directly often ships fields the card doesn't need, exposes you to schema drift every time the service layer evolves, and may have inner objects whose names don't match what the LWC expects.

### Permission set

The DTO and service class need to be granted in the agent runtime permset:

```xml
<classAccesses>
    <apexClass>Acme_AccountHealthData</apexClass>
    <enabled>true</enabled>
</classAccesses>
<classAccesses>
    <apexClass>Acme_AccountHealthService</apexClass>
    <enabled>true</enabled>
</classAccesses>
```

For Service Agent + ECv2 on a public site, both classes also need to be granted in the Guest User permset (Apex class access only — no objects, no fields). See [Step 9D](#step-9d-service-agent--ecv2-guest-user-clt-class-access).

### Migrating from JSON blob to typed fields

If you're maintaining an existing JSON-blob renderer and want to convert it to typed fields, the migration is **destructive on the metadata side** because the LightningTypeBundle's `lightning:type` is immutable once referenced by an active BotVersion. The path:

1. Author a new LightningTypeBundle (different folder name, e.g., `caseResultV2/`) with `lightning:type` pointing at a new typed Apex class.
2. Author a new typed DTO class (or convert the existing one — but you can't change its `lightning:type` projection in place).
3. Update the action's `complex_data_type_name` in the `.agent` file to point at the new bundle.
4. Update the service code to populate typed fields instead of `JSON.serialize`.
5. Update the LWC to read fields directly via getters instead of `JSON.parse`.
6. Republish the agent and the ESD.
7. Once nothing references the old bundle, delete it.

Plan for a migration window where both bundles exist side by side. Don't try to mutate the original bundle's schema in place.
