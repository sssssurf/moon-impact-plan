# Changelog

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
