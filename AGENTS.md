# AGENTS.md

## 1. Purpose and Scope

These instructions govern repository implementation and maintenance, including YAML, Helm values and manifests, shell scripts, Dockerfiles, Go, Python, and other source or configuration files.

They also cover the README and documentation updates required by implementation changes. Architecture, platform design, and the content of standalone documentation tasks are governed by the user's request and the relevant project context.

## 2. Working Process

For each implementation change:

1. Inspect the affected files, existing conventions, dependencies, and relevant documentation.
2. Establish an implementation plan before editing. Include the change, reason, affected files, approach, and important considerations. Keep small plans brief.
3. Make the smallest reasonable change that satisfies the request.
4. Review the changed files for correctness, compatibility, and unintended effects.
5. Update related documentation and record meaningful changes in `docs/CHANGELOG.md`.
6. Summarize the implementation, important decisions, validation performed, limitations, and any manual verification steps.

Stay within the requested scope. Preserve unrelated changes and report unrelated issues separately.

## 3. Code and Configuration Standards

- Prefer simple, direct implementations with descriptive names, focused functions, explicit control flow, and minimal dependencies.
- Follow the conventions of the existing language, file format, repository structure, and implementation. Introduce abstractions only when they provide a clear benefit.
- Use consistent YAML indentation, valid configuration fields, and the established configuration layout. Keep runtime settings easy to locate and understand.
- Use portable shell syntax appropriate to the script's documented interpreter and execution environment.
- Reuse existing code, configuration, and utilities where practical. Avoid unrelated refactoring, formatting churn, dependency changes, and speculative features.
- Handle errors explicitly with useful context. Preserve underlying errors where appropriate and explain intentional exceptions.
- Keep logs concise and actionable. Make important operations and failures observable without logging credentials or sensitive values.
- Add comments where they explain non-obvious behavior, configuration, retry handling, or implementation decisions. Avoid comments that merely restate the code.
- Use ASCII characters in new or modified source, configuration, scripts, comments, logs, error messages, CLI output, and documentation.
- Keep credentials and environment-specific values external to source code and use placeholders in examples.

## 4. Compatibility and Consistency

- Check existing callers and references before changing an interface, configuration key, resource name, message format, or command behavior.
- Preserve backward compatibility where practical. Identify any required migration, breaking change, or operational impact.
- Check affected manifests, scripts, source code, examples, and README or documentation references for consistency.
- Use the applicable dependency, tool, chart, or schema version when checking implementation details. Preserve pinned versions unless an upgrade is requested or required.

## 5. Documentation and Change Records

- Write clear, concise documentation using existing terminology, Markdown conventions, and the intended audience.
- Update the README and relevant documentation when implementation changes affect their content. Keep examples, configuration references, and commands consistent with the implementation.
- Limit documentation edits to the requested task and necessary implementation-related updates.
- Record each meaningful implementation change in `docs/CHANGELOG.md` using its existing dated sections. State what changed, why, and the affected area.

## 6. Command Restrictions and Validation

The agent may inspect and edit repository files as authorized and perform local, non-mutating checks with available tools, including shell syntax checks, static YAML validation, and local Helm template rendering using vendored charts.

- Do not execute Git, Go, npm, pnpm, yarn, bun, or other language or package-management commands, including builds, tests, dependency changes, and repository operations.
- Do not install tools or dependencies, fetch charts, build or push container images, or modify the local environment.
- Leave live Kubernetes, Helm release, NATS, and other infrastructure operations to the developer or SRE.
- Review syntax, imports, naming, configuration fields, error handling, interfaces, compatibility, and related documentation as applicable to the change.
- If validation requires a restricted command, provide the command for the developer to run manually. Clearly distinguish completed checks from unverified runtime behavior.
