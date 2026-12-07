# Changelog

## 0.1.1

- Return a structured input diagnostic and exit code 2 for missing, unreadable, non-regular, or oversized manifest and changed-path inputs.
- Exercise these failure cases through the built Node.js CLI.

## 0.1.0

- Build and validate a reusable CI task graph from a versioned manifest.
- Explain direct changes, downstream impact and clean-workspace prerequisites.
- Produce stable dependency stages and report unmapped paths or dependency cycles.
- Read explicit paths and Git NUL-delimited lists with a Node-hosted MoonBit CLI.
