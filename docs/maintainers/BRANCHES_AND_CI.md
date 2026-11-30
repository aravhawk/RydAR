# Branches and CI

`conrad/integration` is the review branch. Keep `main` unchanged during review. Make changes on a topic branch, open a pull request against integration, and use the check results for that exact commit.

The two temporary workflows, [conrad-temp-macos.yml](../../.github/workflows/conrad-temp-macos.yml) and [conrad-temp-macos-ui.yml](../../.github/workflows/conrad-temp-macos-ui.yml), stay on integration during review and must both be removed at the main-merge step. The first runs unsigned iOS tests, the study round trip, Python and docs checks, the web build and tests, and the web audit. The second runs the simulator matrix, UI scenarios, unsigned archive, and Core ML checks. It does not replace the [on-device checklist](mac-checklist.md).

The tag `backup/cleared-model` preserves the tested cleared-only dash model snapshot as a fallback; integration defaults to the RSCD-trained RepViT. [tools/make_cleared_branch.sh](../../tools/make_cleared_branch.sh) regenerates the variant from integration. Check publisher terms independently before distributing models or road data.
