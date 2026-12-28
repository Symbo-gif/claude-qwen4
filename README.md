<p align="center"><img src="assets/icon.png" width="96" alt=""></p>

<h1 align="center">claude-qwen4</h1>

<p align="center">Claude Code plans and reviews. A model on your own GPU writes the code.</p>

<p align="center">
  <a href="https://github.com/Symbo-gif/claude-qwen4/actions/workflows/ci.yml"><img src="https://github.com/Symbo-gif/claude-qwen4/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/platform-Windows-0078D4.svg" alt="Windows">
  <img src="https://img.shields.io/badge/PowerShell-7.3%2B-5391FE.svg" alt="PowerShell 7.3+">
</p>

## How it works

```mermaid
flowchart LR
    you([You]) <--> claude[Claude Code<br>plans and reviews]
    claude -- work order --> worker[qwen-worker<br>MCP server]
    worker <--> qwen[Qwen4 on llama.cpp<br>your GPU + CPU]
    worker -- check results + diff --> claude
```

1. You ask Claude for something.
2. Claude reads the code and writes a **work order**: instructions, the files that may change, and the
   check commands (tests, a build) that must pass.
3. The local model carries it out: reads, edits, runs the checks, fixes what fails. A second window shows
   this live.
4. Claude gets the **measured** check results and the diff of the model's edits, then accepts, corrects, or undoes.

One order runs at a time, at roughly 30 tokens per second. In the author's small test tasks an order
took 38 to 78 seconds. There has been no test on a large project.

## What the local model can do in an order

With its own tools:

| | |
|---|---|
| Read | text files in the project, except version control folders and files that usually hold secrets |
| Change | only the files the order lists; never `.git`, `.claude`, `.husky` or `.mcp.json` |
| Run | only the order's check commands, by name |
| Internet | no tool for it |
| Undo | originals are copied first; `undo_order` refuses if someone else edited the file since |

> [!IMPORTANT]
> The table above limits the model's own tools, not the check commands. Checks run as you and run code the
> model just wrote, so that code can read any file you can (including `.env`), change files outside the
> list or outside the project (also this tool's records of the order), and use the internet. Undo does not
> cover those changes, and changes outside the project are not reported. Use this on projects under version
> control. Claude runs in the cloud: what it reads, and the model's reports (which quote failed checks) and
> diffs, go to Anthropic.

> [!NOTE]
> The model tested here is a community **uncensored** build: it has no refusals trained into it. Treat
> what it writes, and what it is allowed to do, accordingly. Other Qwen4-35B-A3B GGUF files should work
> but have not been tried.

## Requirements

- Windows 10 or 11 with [PowerShell 7.3+](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows)
- NVIDIA GPU with 8 GB of VRAM and 32 GB of RAM (tested: RTX 4060 8 GB)
- About 45 GB of free disk space on an SSD for the IQ4_XS model (50 GB for Q4_K_P)
- [llama.cpp](https://github.com/ggml-org/llama.cpp/releases/tag/b13728), Windows x64 CUDA build (tested: **b13728**; the launcher uses `--moe-cache-mib`, a build without that flag will not work)
- A Qwen4-35B-A3B GGUF (tested: [this build](https://huggingface.co/HauhauCS/Qwen4-35B-A3B-Uncensored-HauhauCS-Aggressive), IQ4_XS and Q4_K_P)
- Python 3.12+
- [Claude Code](https://code.claude.com/docs), signed in
- [Git](https://git-scm.com/download/win), or download the repository as a ZIP from its **Code** button on GitHub

## Setup

```powershell
git clone https://github.com/Symbo-gif/claude-qwen4
cd claude-qwen4
```

1. **llama.cpp:** from [release b13728](https://github.com/ggml-org/llama.cpp/releases/tag/b13728) download
   `llama-b13728-bin-win-cuda-12.4-x64.zip` and `cudart-llama-bin-win-cuda-12.4-x64.zip` (the tested pair),
   and unpack both into `llama.cpp\b13728\` (name the folder after the build).
2. **Model:** put the `.gguf` file anywhere under `models\`. To send pictures to the model server with
   `.\start-qwen4.ps1 -Vision` (Claude + Qwen4 does not use pictures), also download
   `mmproj-Qwen4-35B-A3B-Uncensored-HauhauCS-Aggressive-f16.gguf` (about 0.9 GB) from the
   [model page](https://huggingface.co/HauhauCS/Qwen4-35B-A3B-Uncensored-HauhauCS-Aggressive) and put it in the same folder as the model.

Keep them elsewhere instead by setting `QWEN4_LLAMA_SERVER` and `QWEN4_MODEL` to their full paths.
If you downloaded this repository as a ZIP, run `Get-ChildItem -Recurse *.ps1 | Unblock-File` once.

3. **Check**, then optionally add the desktop shortcut:

```powershell
.\start-qwen4.ps1 -DryRun
```

```powershell
.\install-shortcut.ps1
```

## Use

```powershell
.\start-claude-qwen.ps1 D:\code\myproject
```

Or start the **Claude + Qwen4** shortcut and pick a folder, or drop a folder onto it. Then talk to Claude
as usual. The model loads in a minimised "Qwen4 worker" window and stops when you close Claude.

| Option | Effect |
|---|---|
| `-ClaudeArgs '--permission-mode','manual'` | Be asked before each order |
| `-ClaudeArgs '--model','opus'` | Choose Claude's model |
| `-ClaudeArgs '--continue'` | Continue the last conversation |
| `-UseApiKey` | Let Claude use `ANTHROPIC_API_KEY` (billed per use). Otherwise it is ignored and your claude.ai sign-in is used |

Your own Claude Code settings decide what needs approval. In auto mode, orders are approved without asking.

To change how Claude plans and delegates, edit [`claude-qwen/planner.md`](claude-qwen/planner.md).

## Files

| | |
|---|---|
| `start-claude-qwen.ps1` | launcher |
| `claude-qwen/qwen-worker.py` | MCP server: `run_order`, `order_diff`, `undo_order`, `status`; enforces the table above on the model's tools |
| `claude-qwen/planner.md` | Claude's instructions |
| `claude-qwen/worker-window.ps1` | the live window; stops the model when no session is left |
| `claude-qwen/orders/` | one folder per order with transcript and originals (ignored by git; delete old ones when you like) |

## Performance

Measured on an RTX 4060 8 GB with 32 GB of RAM, build b13728, IQ4_XS, 64K context:

| | |
|---|---|
| Generation | about 31 tokens/s with a 1 GB GPU expert cache, 37 with 2 GB |
| Prompt reading | about 950 tokens/s |

The attention layers run on the GPU and the MoE experts stay in system RAM. Your numbers will differ.

## Help and contributing

[Wiki](https://github.com/Symbo-gif/claude-qwen4/wiki) · [Discussions](https://github.com/Symbo-gif/claude-qwen4/discussions) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md)

## Related projects

- [qwen4-offline](https://github.com/Symbo-gif/qwen4-offline): The model with no tools and no internet
- [qwen4-tools-web](https://github.com/Symbo-gif/qwen4-tools-web): The model with coding tools and web access

## License and trademarks

[MIT](LICENSE). The model, llama.cpp and other software you download have their own licenses.

This is an independent community project. It is not affiliated with or endorsed by Anthropic, Alibaba (Qwen), ggml-org (llama.cpp) or the model publisher. Product names
are used only to say what works together.
