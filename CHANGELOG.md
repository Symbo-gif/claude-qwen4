# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/),
and versions follow [Semantic Versioning](https://semver.org/).

## [0.1.2] - 2026-12-28

### Security

- Variables with plural names such as `OPENAI_API_KEYS` or `SIGNING_KEYS` are now hidden from check commands. Earlier versions passed them on, to code the local model may have written.

## [0.1.1] - 2026-12-28

### Fixed

- `-UseApiKey` works with a key set only in the current terminal.
- The launcher notices a model server started from another folder before loading a second one, and no longer treats end of input as "yes".
- `start-qwen4.ps1` refuses to start when another program is already listening on its port; `start-claude-qwen.ps1` names that program and does not load a model onto the port.
- `Get-Help` now shows each script's help, with each description on the right parameter.
- The newest llama.cpp build is chosen by build number.
- Python installed with the Python install manager or from the Store is found.
- Running the tests no longer clears your `QWEN4_*` variables.

### Documentation

- **Check commands are not limited by the model's file rules.** Code the model writes and runs as a check can read and change files outside the order and use the network. See the note under "What the local model can do in an order" in the README.
- Which tuning parameters `start-claude-qwen.ps1` accepts and how to set the others.
- Setup steps: disk space, requirements and the exact llama.cpp download.

## [0.1.0] - 2026-12-27

First public release.

[0.1.2]: https://github.com/Symbo-gif/claude-qwen4/releases/tag/v0.1.2
[0.1.1]: https://github.com/Symbo-gif/claude-qwen4/releases/tag/v0.1.1
[0.1.0]: https://github.com/Symbo-gif/claude-qwen4/releases/tag/v0.1.0
