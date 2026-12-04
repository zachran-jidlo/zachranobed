---
name: zob-pr
description: Open a pull request in the Zachraň oběd (zachranobed) repo. Writes the PR title and description in the project format, pushes the branch and creates the PR against develop with gh after the user confirms. Use when the user asks to create a PR, open a pull request, or write a PR summary or description in this repo. For commit messages use zob-commit, for QA notes use zob-qa-notes.
---

# zob-pr

Write the PR title and description, then push the branch and open the PR.

PRs are squash merged into `develop`, and the PR title becomes the commit subject there.

## 1. Check the state

- Run `git branch --show-current`. On `develop` or `master`, stop and tell the user.
- If there are uncommitted changes, run the `zob-commit` skill first, then continue.
- Run `gh pr view --json url,state` for the branch. If a PR already exists, print its link and stop.

## 2. Collect the context

- `git log develop..HEAD` and `git diff develop...HEAD` for the whole branch.
- The ticket is the `ZOB-<number>` in the branch name or in the commit subjects. Without one, the PR has no ticket.
- The conversation: the problem, the cause, decisions made and what was tested.

## 3. Write the title

Same rules as the subject in `zob-commit`: `ZOB-<number> <Sentence>`, English, imperative, no period. Write it for the whole branch, not only for the first commit. If the branch has a single commit, its subject is usually the right title.

## 4. Write the description

English, plain and short sentences. Scale the length with the change. A small fix needs a few lines. A bigger feature gets all sections.

```markdown
## Summary

JIRA: https://etnetera.atlassian.net/browse/ZOB-<number>
Figma: <link to the design>

<The problem and its cause, in 1-3 sentences. What the PR does about it.>

### Changes
- <One bullet per change that matters to a reviewer.>

### Why

<Only when the reason is not obvious from the summary. For example a security fix, an SDK upgrade or a trade-off.>

### Testing
- <What was verified and how: device, flavor, test pair, unit tests.>
```

- Without a ticket, leave out the `JIRA:` line.
- Add the `Figma:` line when the change implements a design and the link is known from the conversation. For a UI change without a known link, ask the user if there is one. Otherwise leave the line out.
- Leave out `### Why` when the summary already explains the reason.
- `### Testing` lists only what was actually verified. If the conversation does not say what was tested, ask the user before writing it.
- Write about behavior and reasons, not about every file. Do not repeat the diff.
- No attribution line at the end.

## 5. Confirm and create

Show the title and the description in a code block and wait for the user to confirm. Then:

1. `git push -u origin HEAD`
2. `gh pr create --base develop --title "<title>" --body-file <file>`. Write the body to a file in the scratchpad first.
3. `gh pr view --web` to open the PR in the browser.

If the change touches UI (`lib/**/presentation/`, assets or `.arb` texts), remind the user to add screenshots to the PR.
