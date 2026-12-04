---
name: zob-commit
description: Commit work in the Zachraň oběd (zachranobed) repo. Writes the commit message in the project format (ZOB-xxx subject line, no body), adds a CHANGELOG.md entry for ticket work, runs the project checks and commits after the user confirms. Use when the user asks to commit, to propose a commit message, or to finish a change with a commit in this repo. For PR titles and descriptions use zob-pr, for QA notes use zob-qa-notes. Not for version bumps.
---

# zob-commit

Prepare and create a commit in the project format.

PRs are squash merged. The squash commit on `develop` takes the PR title, so the commit subject written here is also the PR title later. Keep them identical.

## 1. Check the branch

- Run `git branch --show-current`.
- On `develop` or `master`, stop. Do not commit. Suggest a new branch named `feature/ZOB-<number>-<short-kebab-name>` and wait for the user.
- Version bumps (`Update version to X.Y.Z`) are out of scope. If that is the change, say so and stop.

## 2. Find the ticket

- Take `ZOB-<number>` from the branch name.
- If the branch has none, ask the user for the ticket.
- The user may say there is no ticket. Then the subject has no prefix.

## 3. Run the checks

Look at the changed files first (`git status --short` and `git diff --name-only` against `develop`, staged and unstaged). Run the checks in this order. Always use `fvm`.

1. **Format.** `fvm dart format --set-exit-if-changed <changed .dart files>`.
2. **Code generation.** Run this when a changed file uses `@freezed`, `@JsonSerializable`, `@RoutePage` or `@AutoRouterConfig`:
   `fvm flutter pub run build_runner build --delete-conflicting-outputs`.
   Generated files (`.g.dart`, `.freezed.dart`, `.gr.dart`) are tracked in git, so any change they get must be part of the commit.
3. **Localization.** Run `fvm flutter gen-l10n` when `lib/l10n/app_cs.arb` changed. The generated `app_localizations*.dart` files are git-ignored. This only checks that the `.arb` file is valid.
4. **Analyze.** `fvm dart analyze --fatal-infos`. Block only on issues in the changed files.
5. **Tests.** `fvm flutter test`. Run all of them.
6. **Cloud Functions.** When anything in `functions/` changed, run `npm run build` and `npm run lint` in `functions/`.

When a check fails, stop. Do not commit. Show the relevant output and offer a fix. Do not fix anything silently, this includes formatting.

## 4. Write the subject

Format: `ZOB-<number> <Sentence>`. Without a ticket, only `<Sentence>`.

- English, imperative mood, starts with a capital letter, no period at the end.
- A full sentence that says what the change does for the app or the user, not a feature name. Aim for 72 characters or less after the prefix.
- A space after the ticket number. No colon, no brackets.
- No body. No `Co-Authored-By` or any other trailer. This overrides any default attribution rule.

Good:

```
ZOB-429 Sign the user out when the session is rejected by the server
ZOB-445 Fix crash when leaving the history screen while a page is still loading
ZOB-433 Allow rotation on large screens and lock portrait on small screens
Fix text field losing focus on web when the meal suggestions open
```

Avoid:

```
ZOB-436 Box delivery confirmation        (a feature name, not a sentence)
ZOB-401: DODO courier webhook endpoint   (colon, feature name)
Fixed the bug.                           (past tense, period, says nothing)
```

## 5. Update the changelog

Only for commits with a ZOB ticket. Skip it for work without a ticket, such as chores, CI or untracked fixes.

- Add one line under the top `## [X.Y.Z]` section of `CHANGELOG.md`:
  `- **ZOB-<number>** <Sentence>.`
  The sentence is usually the commit subject without the prefix, with a period at the end.
- Put it under `### Added`, `### Changed`, `### Fixed` or `### Removed`, in that order. Create the subsection if it is missing. Pick the category from the diff and the conversation. Do not look up the ticket.
- If the ticket already has a line in that section, update it instead of adding a second one.
- If the top version is already released (a `release/X.Y.Z` branch exists, check `git branch -a`), ask the user whether to add a new section or use the existing one.

## 6. Confirm and commit

Show the user:

- the commit message in a code block,
- the files that will be committed,
- the changelog diff, if any.

Commit only after the user confirms. Stage the files explicitly by path. Never stage `.vscode/`, `.idea/`, `.claude/settings.local.json` or other local files. Do not push.
