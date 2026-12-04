---
name: zob-qa-notes
description: Write testing notes for QA in the Zachraň oběd (zachranobed) repo. Produces Czech markdown that starts with "Poznámky pro testování" and lists the test pair, preconditions, platforms and numbered test scenarios. Use when the user asks for QA notes, testing notes, poznámky pro testování or what to test for a change in this repo. For commit messages use zob-commit, for PR descriptions use zob-pr.
---

# zob-qa-notes

Write testing notes for QA about the current change. The output is Czech markdown in a code block for copy-paste. Do not post it anywhere.

## 1. Collect the context

- `git diff develop...HEAD` and uncommitted changes, to see what changed.
- The conversation: the problem, the fix, decisions, edge cases found and what was already tested.
- Exact UI texts from `lib/l10n/app_cs.arb` for every string the scenarios mention.
- Backend behavior that affects timing or states, from `functions/src/` when relevant.

## 2. Ask for the test pair

Ask the user which test pair to use, unless the conversation already names it. A pair is written as its id and the two entity names, for example:

```
test-zo-jidelna-multi-2-test-zo-charita-multi (Hostinec u Prasečí hlavy <> Bradavice)
```

## 3. Pick the scenarios

Cover, in this order:

1. **Main flow.** The new or fixed behavior itself.
2. **Edge cases.** Time boundaries, weekends and non-working days, several items at once, empty states.
3. **Negative cases.** Where the behavior must not happen, for example another carrier or another role.
4. **Regression risk.** Nearby features the change could break.

Scale with the change. A small fix needs 1 or 2 scenarios. A feature gets up to about 6. Merge similar scenarios and skip what cannot break.

## 4. Write the notes

Czech, with diacritics, short sentences. Quote UI texts exactly in Czech quotes („…“). Technical details are welcome when they help QA set up or check something: field names, Firestore states, Cloud Tasks timing.

Platforms: derive them from the diff. Shared Flutter code means Android, iOS and Web. Name a single platform only when the change is specific to it. For Cloud Functions only changes, say that the platform does not matter.

Template:

```markdown
**Poznámky pro testování**

Lze otestovat na páru `<pair id>` (<jídelna> <> <charita>).

**Předpoklady:** <What the pair, the user or the data must look like. Leave out when there is nothing.>
**Platformy:** <Android, iOS, Web>

1. **<Scenario name>**
   - <Step.>
   - <Expected result.>
2. **<Scenario name>**
   - <Step.>
   - <Expected result.>
```

- Each scenario has a short bold name and bullets. Bullets mix steps and expected results in the order QA does them.
- Write what QA should see, not how the code works.

## 5. Output

Print the notes in a code block with the `markdown` language tag. No text before it. At most one line after it, only when something needs a decision.
