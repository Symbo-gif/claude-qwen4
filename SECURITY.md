# Security policy

## Supported versions

Only the latest release and `main` receive fixes.

## Reporting a vulnerability

Please report privately through
[GitHub private vulnerability reporting](https://github.com/Symbo-gif/claude-qwen4/security/advisories/new).
Do not open a public issue or discussion.

Include what you did, what happened, what you expected, and your llama.cpp build and model. This is a
spare-time project: expect a first answer within about a week.

## In scope

- The local model reading or writing outside the project, or reading a file that holds secrets
- The model changing files an order does not list, or running commands the order does not contain
- Content hidden or forged in the report or diff that Claude reviews
- `undo_order` losing someone else's work

## Known limits (documented, not vulnerabilities by themselves)

- **Check commands are not sandboxed.** They run as you and run code the model just wrote.
- Secret files are recognised by name; secret variables by name and shape.
- Build output, `node_modules`, virtual environments and caches are not watched or covered by undo.
- This mode is not offline: Claude runs in the cloud.
