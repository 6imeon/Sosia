# 113 — Drawing the answer to a question

Goal: somebody asks how the two products work together, and Sosia draws it while it explains.

The owner's words: "I asked it to explain how the integration between both apps worked. It explained it but couldn't show me
via diagram on screen as it wasn't allowed during presentation. Can we maybe add that, so at the end if someone asks a
technical question it can show visually."

## What was so before

While Sosia presents, only the tools that work in the places it may show are let through (plan 111). `diagram` wasn't one: it
could draw in a whiteboard app that isn't in the presentation. On the overlay it would have been a rough outline over the page,
and hidden from those who watch a shared screen.

## What it does

| | |
|---|---|
| Where | A board of the presentation's own, in place of the page or slide. The room sees it, also in a shared screen |
| When | Asked how something works or fits together, at any question, in the middle or at the end. Nobody has to ask for a drawing |
| How | Three to five steps, each one short sentence with the boxes and arrows it is about. What is new comes in, the rest makes room |
| How it looks | On the dark of the presentation: one colour for each product, what is passed on written on the arrow. As big as fits any screen |
| Arrows | Straight; round a box that is in the way, on the emptier side |
| After it | Another question can add to it. With "go on", or a step in the product, what was on before comes back |
| The next question | Once something else was shown, a new drawing begins |

## Decisions

| Question | Choice | Why |
|---|---|---|
| `sketch` too? | No. It is told to use `diagram` | A technical question is about parts and what goes between them. `sketch` draws in apps |
| Drawn by the overlay's pen? | No, by the presentation itself | Sharp at any size, seen by all, and never over the page |
| Kept with the script? | No | It answers one question |
| From what? | Notes, documents and what the product shows | Nothing made up, as with any answer |

## Checklist

- [x] The board: layout from the planner of plan 20, fitted to the screen, arrows round what is in the way
- [x] `diagram` let through while presenting, and never into an app then
- [x] What was on comes back
- [x] What the model is told; the handbook; SPEC
- [x] Tests, and pictures looked at
- [x] Tried by the owner, with a real model, at the end of Rowan and Tally: "sounds and looks good"
- [x] `sosia-code-review`, with plans 111 and 112: the fixes are listed in plan 111
