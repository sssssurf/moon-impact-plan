# Changelog

## 0.4.1

- Link to the tagged GitHub workflow from Mooncakes documentation.
- Check local Markdown links against the packaged ZIP during acceptance and CI.

## 0.4.0

- Declare Graph as an opaque type for MoonBit 1.0.0-rc3 while keeping its public methods unchanged.
- Reuse stable task ordering and directory matches when planning batches of changes.
- Limit repeated audit traversals while retaining each path's regression evidence.
- Detect empty entries in NUL-delimited Git input during parsing.
- Verify source archives using a bundled path snapshot checked against the release tags in CI.

## 0.3.0

- Report baseline path coverage and add a strict audit mode for incomplete or empty baselines.
- Traverse affected tasks sparsely during audits while keeping the existing plan and report ordering.
- Identify whether the baseline, candidate, or change list caused an audit input error.
- Replay the Git history example in CI and provide a single acceptance command for a full checkout.

## 0.2.0

- Audit baseline and candidate manifests against each changed path independently.
- Report uncovered paths, omitted tasks and tasks that lose their affected role, with the reasons that explain each change.
- Reproduce a hidden CI rule regression against the project's historical Git changes.

## 0.1.1

- Return a structured input diagnostic and exit code 2 for missing, unreadable, non-regular, or oversized manifest and changed-path inputs.
- Exercise these failure cases through the built Node.js CLI.

## 0.1.0

- Build and validate a reusable CI task graph from a versioned manifest.
- Explain direct changes, downstream impact and clean-workspace prerequisites.
- Produce stable dependency stages and report unmapped paths or dependency cycles.
- Read explicit paths and Git NUL-delimited lists with a Node-hosted MoonBit CLI.
