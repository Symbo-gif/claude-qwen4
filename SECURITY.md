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

These are about the model's own tools and the worker. What code run by a check does is a known limit, below.

- The local model reading or writing outside the project, or reading a file that holds secrets
- The model changing files an order does not list, or running commands the order does not contain
- Content hidden or forged in the report or diff that Claude reviews
- `undo_order` losing someone else's work

## Known limits (documented, not vulnerabilities by themselves)

- **Check commands are not sandboxed.** The limits on what the model can read, change and run apply to its
  own tools, not to the checks. Checks run as you and run code the model just wrote, so that code can read
  any file you can (including `.env`), change files outside the list or outside the project (also this
  tool's records of the order), and use the internet. Undo does not cover those changes, and changes
  outside the project are not reported.
- Secret files are recognised by name; secret variables by name and shape.
- Dependency, virtual-environment, cache, version control and some tool folders (such as `node_modules`,
  `.venv`, `.next`, `.turbo`) are not watched for changes made by checks (in `.git`, hooks and config are).
- Other files that checks change in the project are listed in the report, by comparing size and time, which
  code can fake. Undo does not cover them (except files the order itself changed).
- This mode is not offline: Claude runs in the cloud.
