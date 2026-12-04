---
name: zob-finish
description: Finish a change in the Zachraň oběd (zachranobed) repo in one go. Runs zob-commit, zob-pr and zob-qa-notes in this order.
disable-model-invocation: true
---

# zob-finish

Run these skills one after another:

1. `zob-commit`
2. `zob-pr`
3. `zob-qa-notes`

Follow each skill as written, including its own confirmations.

If a step fails, or the user declines it, stop. Do not run the steps after it. Tell the user which step stopped and why.

When all steps are done, end with the PR link and the QA notes.
