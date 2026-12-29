# In other words: from what you'd say to what it's called

28 December 2026. The owner's note, "Sosia Translator": you say what feels wrong in your own words, Sosia puts it in the terms of that kind of
work, you approve it, and the coding agent gets it. Can it be done, and does it help? Yes to the first. The second is likely, and plan 105 tests it.
Built nothing yet.

## The name

"Translator" sounds like French to English. Sosia may well do that one day, so the name should stay free.

| Name | For | Against |
|---|---|---|
| **In other words** (chosen by the owner, 28 December 2026) | It is what people say just before they do this. It fits on the card as a heading | Three words |
| What you mean | Short | Sounds like a correction |
| The proper word | Clear | A little schoolish |

Nobody needs the name to use it. They say what is wrong, and the card comes.

## What others found

| Study | What it found | What it means for us |
|---|---|---|
| [Ambig-SWE](https://arxiv.org/html/2502.13069v3), coding agents given vague tasks | Agents "almost never interact" unless told to: they guess. Asking raised results by up to 74% over not asking. More questions weren't reliably better | Clear up a vague wish **before** it leaves, because the agent won't ask. One good question, not five |
| The same, on what helps | Knowing which file is meant helped five of the six models | The place matters as much as the term. Send where it is, as well as what it is |
| [DesignWeaver](https://arxiv.org/html/2502.09867v2), 52 beginners at design | Shown the terms, they used about twice as many, and experts found their results more novel. Their hopes also rose beyond what the tool could do | Show the term beside the plain words. Don't promise that the term fixes it |

Both are about neighbouring things. No study was found that tests this exact step, a plain complaint rewritten for a coding agent. Some of the numbers
were read from a summary of the page, not the page itself, and the 74% is the authors' own headline.

## The danger: a confident wrong cure

The note's first example is "the foot shouldn't slide" → "lock the foot to the ground with inverse kinematics". That is one cure of several:

| Cause | Usual cure |
|---|---|
| The character moves faster or slower than its steps | Match the speed to the stride. Often called the easiest, and it doesn't cure sliding sideways |
| The animation was made for another skeleton | [Fix it as it is retargeted](https://dev.epicgames.com/documentation/en-us/unreal-engine/fix-foot-sliding-with-ik-retargeter-in-unreal-engine) |
| The body moves apart from the animation | Let the animation move it (root motion) |
| What is left after those | Lock the foot with inverse kinematics |

Sosia sees a picture, not the code. If it orders inverse kinematics, the agent builds that, and the speed is still wrong underneath. (The table is from
[forum answers](https://forums.unrealengine.com/t/anything-i-can-do-to-stop-foot-sliding/94496) and Epic's page, not from a study.)

**So three parts, kept apart:**

| Part | Example | How the agent is to take it |
|---|---|---|
| You said | "The foot shouldn't slide" | The goal. It is done when this is no longer true |
| It's called | Foot sliding, or foot skating | Sosia's reading of it |
| It could be | Walking speed that doesn't match the stride; then foot locking | A guess. Find the cause first |

For taste, such as "it feels cramped", the third part is a suggestion in the same way: more padding, more line spacing.

## When to do it, and when to keep out of the way

| They say | Sosia |
|---|---|
| "Make the button blue" | Sends it as it is. It is already clear |
| "It feels cramped" | Puts it in other words, on the card |
| "Make it pop" | Two meanings, and different work: asks one short question, with two or three answers to pick from |
| "Lock the foot with IK" | Sends it as it is. They know the term |

## What Sosia has already

| Part | Ready? |
|---|---|
| A card that shows words Sosia wrote, for one press, then sends them to a job | Yes, plan 103 |
| "No, leave out the gun" brings the card again | Yes, plan 103 |
| Seeing what they point at | Yes: `ui_snapshot`, the pointer's place, a picture |
| Your words beside Sosia's on that card | No |
| Remembering what was tried, for "it still slides a bit" | No. The talk may know, the job doesn't |

It is a small plan: a second line on a card that exists, and instructions.

## A list of terms?

The note asks for terms for games, websites, interfaces and slides. The models know them. A list would cost tokens on every turn, go out of date,
and pull towards the terms on it. **Test first**: about 40 plain phrases, ten to a field, each with the terms that count as right and whether to ask.
Where the model fails, write a short guide for that field, read only when it is needed.

A real test uses the owner's plan, so it waits for their yes.
