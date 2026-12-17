---
name: sosia-code-review
description: "Review the work done for a plan in docs/plan/ along three axes: Standards (does the code follow this repo's documented standards?), Spec (does it do what the plan and SPEC.md asked, and is every checklist item really done?) and Correctness (bugs, concurrency, safety, security, dependencies). Runs the axes in parallel sub-agents, reports them side by side, and writes the findings back into the plan as a fix checklist. Use when a plan is finished, or when the user asks to review a branch, work in progress, or changes since X."
---

Adapted from Matt Pocock's `code-review` skill (https://github.com/mattpocock/skills, MIT). Changes for us:
the spec comes from our `docs/plan/` file and `SPEC.md` rather than an issue tracker; a third axis looks for
bugs and safety problems; findings go back into the plan as a checklist so we fix them.

This is step 4 of how we work: research in `docs/research/` → plan with a checklist in `docs/plan/` → build →
**review and fix**.

Three axes, reviewed separately:

- **Standards**: does the code follow this repo's documented standards?
- **Spec**: does the code do what the plan (and `SPEC.md`) asked, and is each ticked checklist item really done?
- **Correctness**: will it break? Bugs, Swift concurrency, safety rules, security, dependencies.

Each axis runs as a **parallel sub-agent** with a fresh context, so one axis doesn't colour another. Then this
skill gathers the reports.

## Process

### 1. Pin the fixed point

Use whatever the user names (a commit SHA, branch, tag, `main`, `HEAD~5`). If they named nothing, use the
commit before the plan's first commit: find the commit that added the plan file
(`git log --diff-filter=A --format=%H -- docs/plan/<plan>.md`) and use its parent, then confirm the choice with
the user in one line.

The diff is `git diff --merge-base <fixed-point>` plus untracked files
(`git ls-files --others --exclude-standard`). List commits with `git log <fixed-point>..HEAD --oneline`.

Before going further, check that the fixed point resolves (`git rev-parse <fixed-point>`) and the diff is not
empty. A bad ref or an empty diff should fail here, not inside three sub-agents.

### 2. Find the spec

In this order:

1. The plan the user names, or the plan in `docs/plan/` that matches the branch or the work. If several could
   match, ask which.
2. The research it draws on in `docs/research/` (pass the paths; the sub-agent reads them if it needs to).
3. `SPEC.md` (currently `docs/skydive-style-assistant-spec/SPEC.md`) for the product-level requirements, especially
   section 6 (voice settings to port exactly), section 9 (latency targets) and section 11 (safety).

If there is no plan, ask the user where the spec is. If there isn't one, the Spec sub-agent is skipped and
the report says "no spec available".

### 3. Find the standards

Collect every file that says how code should be written: `CLAUDE.md` files, `CODING_STANDARDS.md`,
`CONTRIBUTING.md`, anything under `docs/` that sets rules, `.swift-format`, `.swiftlint.yml`. Skip anything a
tool already enforces.

On top of what the repo documents, the Standards axis always carries the **smell baseline** below: a fixed set
of Fowler code smells (_Refactoring_, ch. 3) that applies even when the repo documents nothing. Two rules:

- **The repo overrides.** A documented repo standard always wins; where it endorses something the baseline
  would flag, drop the smell.
- **Always a judgement call.** Each smell is a labelled heuristic ("possible Feature Envy"), never a hard
  violation.

Each smell: _what it is_ → _how to fix_.

- **Mysterious Name**: a function, variable or type whose name doesn't say what it does or holds. → rename it;
  if no honest name comes, the design is murky.
- **Duplicated Code**: the same logic shape in more than one hunk or file. → extract it, call it from both.
- **Feature Envy**: a method that reaches into another type's data more than its own. → move it onto that
  data.
- **Data Clumps**: the same few fields or parameters keep travelling together. → bundle them into one type.
- **Primitive Obsession**: a primitive or string standing in for a domain concept. → give the concept its own
  small type.
- **Repeated Switches**: the same `switch` or `if` cascade on the same type recurs. → one protocol, or one map
  both sites share.
- **Shotgun Surgery**: one logical change forces scattered edits across many files. → gather what changes
  together into one module.
- **Divergent Change**: one file or module edited for several unrelated reasons. → split it.
- **Speculative Generality**: abstraction, parameters or hooks for needs the plan doesn't have. → delete it.
- **Message Chains**: long `a.b().c().d()` walks the caller shouldn't depend on. → hide the walk behind one
  method.
- **Middle Man**: a type or function that mostly just delegates. → call the real target directly.
- **Refused Bequest**: an implementer that ignores or overrides most of what it inherits or conforms to. → use
  composition instead.

### 4. Spawn the three sub-agents in parallel

Send all three calls in one message, in the foreground, and gather what they return.

**Standards sub-agent** gets:

- Both diff commands and the commit list.
- The standards files from step 3, **and the smell baseline pasted in full** (it has no other way to see it).
- The brief: "Report, per file or hunk, (a) every place the diff breaks a documented standard, citing the file
  and rule; and (b) any baseline smell you spot, named, with the hunk quoted. Separate hard violations from
  judgement calls: breaches of documented standards can be hard; baseline smells are always judgement calls,
  and a documented repo standard overrides the baseline. Skip anything tooling enforces."

**Spec sub-agent** gets:

- Both diff commands and the commit list.
- The plan path, the research paths, and the `SPEC.md` path.
- The brief: "Report: (a) requirements the plan or spec asked for that are missing or partial; (b) checklist
  items ticked in the plan that the diff doesn't actually deliver; (c) behaviour in the diff that wasn't asked
  for (scope creep); (d) requirements that look implemented but where the implementation looks wrong, including
  any setting from SPEC.md section 6 that differs from the value given there. Quote the plan or spec line for
  each finding."

**Correctness sub-agent** gets:

- Both diff commands and the commit list.
- The `SPEC.md` path (sections 9 and 11 especially).
- The brief: "Find defects, not style. Report each with the file and line, a concrete scenario that goes wrong,
  and how sure you are (confirmed by reading the code, or plausible). Look for: logic bugs and edge cases; Swift
  6 concurrency problems (data races, actor isolation, work on the main thread that blocks audio or UI, tasks
  that are never cancelled); audio real-time safety (allocation or locks on the audio thread); leaks and retain
  cycles; error paths that swallow failures; breaks of the safety rules in SPEC.md section 11 (an irreversible
  action that can run without the confirm gate, an approval that can come from voice, on-screen text treated as
  an instruction, the overlay visible to capture, Stop that depends on the model); secrets in code, logs or
  commits; API keys outside the Keychain; and dependencies that are not pinned to an exact version or whose
  pinned release is less than 7 days old at the time it was added. Skip style; another reviewer covers it."

If there's no spec, skip the Spec sub-agent and say so in the report.

### 5. Gather and report

Show the three reports under `## Standards`, `## Spec` and `## Correctness`, verbatim or lightly cleaned. Do
**not** merge or re-rank findings across axes: they are separate on purpose (see _Why separate axes_).

End with one line: the number of findings per axis and the worst issue _within each axis_. Don't pick one winner
across axes.

### 6. Write the fixes into the plan

Append a section to the end of the plan file:

```markdown
## Code review — <date>, against <fixed-point>

### Fixes
- [ ] [Correctness] <finding, file:line> — <what to do>
- [ ] [Spec] ...
- [ ] [Standards] ...

### Not fixing
- <finding> — <why: judgement call declined, out of scope, false positive>
```

Show the user the list and agree which findings to fix and which go under "Not fixing" before you write the
file. Then work through the fixes, ticking each one, and run the build and tests after them. If the fixes were
large, offer to run the review again against the same fixed point.

## Why separate axes

A change can pass one axis and fail another:

- Follows every standard but builds the wrong thing → **Standards pass, Spec fail.**
- Does exactly what the plan asked but breaks the project's conventions → **Spec pass, Standards fail.**
- Clean and on-spec but races on the audio thread or lets a Send through without the gate → **Correctness
  fail.**

Reporting them separately stops one axis hiding another.
