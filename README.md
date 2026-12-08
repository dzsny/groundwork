<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.svg">
    <img alt="Groundwork, standing on six layers: sprint plan, design, MVP, spec, BRD and idea" src="assets/banner-light.svg" width="100%">
  </picture>
</p>

**A Claude Code plugin that takes a software project from a one-line idea to an MVP plan, and
keeps its documentation honest after that.**

Most projects have documentation that was true once. Groundwork writes it from evidence, updates
it in the same change as the behavior it describes, and audits it against reality. It works from
the first requirement of a new project, and it retrofits onto a legacy codebase that has nothing
at all.

[Install](#install) &nbsp;&nbsp; [How it flows](#how-it-flows) &nbsp;&nbsp; [Existing projects](#existing-projects) &nbsp;&nbsp; [Skills](#skills) &nbsp;&nbsp; [Hooks](#hooks) &nbsp;&nbsp; [Configuration](#configuration) &nbsp;&nbsp; [Principles](#principles)

## Install

In Claude Code:

```
/plugin marketplace add dzsny/groundwork
/plugin install groundwork@groundwork
```

Then, in the repository you want to work on:

| You have | Run | What happens |
| --- | --- | --- |
| An idea, or half-written requirements | `/groundwork:start` | Finds the stage the project is really at and runs the next one |
| Code that already exists | `/groundwork:init` | Assesses the repository and installs only what its maturity supports |

<details>
<summary>Try it without installing</summary>

```bash
git clone https://github.com/dzsny/groundwork
claude --plugin-dir ./groundwork
```

</details>

## How it flows

```mermaid
%%{init: {"flowchart": {"nodeSpacing": 22, "rankSpacing": 26, "padding": 9}}}%%
flowchart LR
  idea([An idea]) --> brd
  import([Outside BRD]) --> brd
  brd[BRD] --> spec[Spec] --> check[Gap-check]
  check -- gaps --> spec
  check --> mvp[MVP] --> design[Design] --> sprint[Sprint plan]
  code([Existing code]) --> design

  classDef pink fill:#ec9a9b,stroke:#1c2126,color:#1c2126
  classDef violet fill:#b1a2d8,stroke:#1c2126,color:#1c2126
  classDef blue fill:#6cc5d6,stroke:#1c2126,color:#1c2126
  classDef green fill:#a3cf74,stroke:#1c2126,color:#1c2126
  classDef orange fill:#f6bb62,stroke:#1c2126,color:#1c2126
  classDef yellow fill:#f7e37c,stroke:#1c2126,color:#1c2126
  class idea,import,code pink
  class brd violet
  class spec,check blue
  class mvp green
  class design orange
  class sprint yellow
```

Each stage is done when its document exists and passes its check, not when someone feels
finished. Bring a BRD from another tool and it is imported and normalized, not redone. Bring
only an idea and it is interviewed out of you.

> [!IMPORTANT]
> **"I don't know" is a valid answer, and it is never filled in for you.** A figure nobody gave
> becomes an open question with an owner and a date. Invented, it would turn into a test
> threshold, then a go-live gate, and nobody would ever learn it was fiction.

## Existing projects

`/groundwork:init` reads your repository and tells you where it stands, not where you wish it
stood. From that it assigns a maturity layer.

| Layer | You have | Groundwork adds |
| :---: | --- | --- |
| **1** | Code, and possibly nothing else | Review discipline: the review gauntlet, commit convention, PR template, and a coverage ratchet seeded at today's number |
| **2** | Layer 1 | The design package, reverse-engineered from the code if need be, plus a draft spec of what the system *actually does* |
| **3** | Layer 2 | Verification: the design's claims tested against real providers, real load, real failure |
| **4** | Layer 3 | The go-live gate register, including retroactively for something already in production |

A reconstructed design page carries an **as-built, unverified** banner until a human verifies
it. A guess that reads like authoritative design is worse than no page at all.

The on-ramp is described in [`docs/patch-up.md`](docs/patch-up.md).

## Skills

Claude picks these up on its own when the work calls for them. You can also call any of them as
`/groundwork:<name>`.

### Decide what to build

| Skill | What it does |
| --- | --- |
| `start` | Detects which stage a project is at, from idea to sprint plan, and runs the next one |
| `interview` | Asks one round of questions at a time, each with a recommended answer, until nothing is silently assumed |
| `brd` | Writes a BRD from an idea, or imports one made elsewhere: stable ids, numeric objectives, priorities, named approver |
| `functional-spec` | Derives the full spec from a BRD (stories, numeric targets, traceability), or completes a partial one |
| `user-story` | Writes or repairs a story: scope, flows, error paths, GIVEN/WHEN/THEN criteria, named acceptance authority |
| `spec-gap-check` | Checks requirements for completeness, ambiguity and BRD coverage, and returns ready or not ready for design |
| `mvp-scope` | Cuts the smallest end-to-end release: the bet, exit criteria, walking skeleton, stories in and out |

### Design and plan it

| Skill | What it does |
| --- | --- |
| `init` | Detects the maturity layer, writes the config, installs what that layer supports |
| `design-package` | Writes the design pages: architecture, rationale, infrastructure, external contracts, security |
| `design-reconstruct` | Recovers all of that from an undocumented codebase, plus the de-facto user stories |
| `adr` | Writes or supersedes an architecture decision record |
| `sprint-plan` | Turns a design into a machine-readable plan with tracks, dependencies and a critical path |
| `sprint-ticket` | Adds one ticket and carries its dependencies and critical path through the plan |

### Build, ship and keep it true

| Skill | What it does |
| --- | --- |
| `ticket-implementation` | Resolves the design first, plans the commits upfront, then builds test-first with per-commit approval |
| `code-review` | Runs three rounds: design compliance, acceptance criteria, downstream dependencies, clean code, security |
| `go-live-gates` | Keeps the readiness register, where a gate closes only on a dated observation |
| `release-cut` | Changelog from commits, verified checklist, SemVer tag, hotfix and back-merge |
| `drift-audit` | Compares design, code and deployed reality, and turns every finding into a triaged ticket |

Five shorter commands cover the everyday calls: `/groundwork:status`, `/groundwork:fs`,
`/groundwork:gap-check`, `/groundwork:gate` and `/groundwork:review`.

## Hooks

Nothing blocks by default. The hooks need `jq`; without it they stay silent.

| Hook | When it speaks |
| --- | --- |
| **Session context** | At session start. Tells Claude which design pages exist, which are missing and which are still unverified, so it doesn't cite a document that isn't there |
| **Docs reminder** | At most once per session, when product code is edited and no design page has been |
| **Commit lint** | Before a commit whose subject breaks Conventional Commits, or carries a ticket id or AI attribution. `warn` explains, `enforce` blocks |

Switch commit lint to `enforce` only after your team has seen the warnings for a while. That is
their decision, not the plugin's.

## Configuration

One file at the repository root, `.groundwork.yaml`, is the only place Groundwork learns
anything about your project. It names an *issue tracker*, not a vendor, and a *spec*, not a wiki
product. `init` writes the file for you.

<details>
<summary>See an example</summary>

```yaml
layer: 2
project:
  name: acme-billing
  ai_surfaces: false
  in_production: true
  owner: "Jane Doe"
paths:
  design: design/
  brd: requirements/brd.md
  spec: requirements/spec.md
  mvp: requirements/mvp.md
tracks: [CORE, DATA, PLAT, TEST, LIVE, GL, OP]
tracker:
  kind: github
  url_template: "https://github.com/acme/billing/issues/{id}"
policy:
  conventional_commits: warn
  docs_in_same_pr: warn
  diff_coverage_min: 80
```

</details>

Every field is described in [`docs/configuration.md`](docs/configuration.md).

## Principles

**A check whose input is missing fails loudly.** It never passes green. That is why maturity
layers are detected, not declared.

**Review rules beat development rules.** Change a development rule and nobody retro-fixes the
codebase. Change a review rule and every future PR applies it, so the code heals as it is
touched.

**Every fact lives in one place.** Requirements in the spec, design intent in `SPRINT.md`, live
status in the tracker, decision history in `adr/`. Two copies always drift, and drift is silent.

**Wrong design is fixed in the same PR as the code.** Follow-up doc tickets are how design
packages die.

**A gate closes only on a dated observation.** Not on green CI, not on "should be fine":

> ✅ 2026-03-14 — pod-kill drill: 3 of 3 runs recovered within 22 s against the 60 s threshold.

**The gate judges the diff, never the legacy code.** Adopting Groundwork never means rewriting
until the linter is happy.

**An audit that produces prose instead of tickets has failed.** Findings that aren't scheduled
aren't findings.

The full process is in [`docs/workflow.md`](docs/workflow.md). Read it once; the skills enforce
it from then on.

## Contributing

Issues and pull requests are welcome. The most useful contribution is a skill that failed on a
real repository, with the repository shape that broke it. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). The `interview` skill adapts the design-tree and frontier method of `grilling`
from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT).
