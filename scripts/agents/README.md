# agent-repo

Repository automation for C++ agent workflows.

This file is generated from `Get-AgentRepoUsageModel` in `scripts/agents/lib/Agent.RepoCliHelp.ps1`. Update that model and regenerate this content instead of editing command metadata by hand.

## Usage

```powershell
agent-repo help [-Json]
agent-repo <command> -Path <repo> [-Json]
agent-repo run-workflow -Path <repo> -Until publish-compile-commands [-WhatIf]
```

## Start Sequence

```powershell
scripts/agents/agent-tools.ps1 doctor -OfferInstall
agent-repo status -Path <repo>
agent-repo next -Path <repo>
agent-repo handoff -Path <repo>
agent-repo run-next -Path <repo>
agent-repo run-workflow -Path <repo> -Until publish-compile-commands
```

## Policy Semantics

- `read-only`: inspects repository or host state and does not modify files.
- `safe`: applies deterministic local repository changes or setup steps intended to be safe for normal automation.
- `safe by default`: runs safe workflow steps unless explicit steps are opted in.
- `explicit`: can run build or test commands and requires an explicit user decision in workflow orchestration.
- `manual`: integrates external agent tooling or guidance and is intentionally left for a human handoff.

## Minimal New C++ Repository Path

```powershell
scripts/agents/agent-tools.ps1 doctor -OfferInstall
agent-repo status -Path <repo>
agent-repo run-workflow -Path <repo> -Until publish-compile-commands
agent-repo handoff -Path <repo>
```

## Commands

### Inspect

| Command | Policy | Summary | Example |
| --- | --- | --- | --- |
| `doctor` | `read-only` | Inspect repository shape, host tools, and integrations. | `agent-repo doctor -Path <repo>` |
| `status` | `read-only` | Show normalized workflow state and all steps. | `agent-repo status -Path <repo>` |
| `next` | `read-only` | Show the current step and next terminal command. | `agent-repo next -Path <repo>` |
| `handoff` | `read-only` | Explain manual or blocked handoff actions. | `agent-repo handoff -Path <repo>` |
| `workflow` | `read-only` | Show the raw ordered workflow. | `agent-repo workflow -Path <repo>` |

### Planning

| Command | Policy | Summary | Example |
| --- | --- | --- | --- |
| `init-cpp` | `read-only` | Plan the C++ agent workflow without applying changes. | `agent-repo init-cpp -Path <repo>` |

### Safe Apply

| Command | Policy | Summary | Example |
| --- | --- | --- | --- |
| `ensure-presets` | `safe` | Create or merge the code-intel CMake presets. | `agent-repo ensure-presets -Path <repo>` |
| `configure` | `safe` | Configure the code-intel CMake build tree. | `agent-repo configure -Path <repo>` |
| `publish-compile-commands` | `safe` | Copy generated compile_commands.json to the repository root. | `agent-repo publish-compile-commands -Path <repo>` |
| `run-next` | `safe by default` | Run exactly the current workflow step when policy allows it. | `agent-repo run-next -Path <repo>` |
| `run-workflow` | `safe by default` | Run safe workflow steps up to the selected target. | `agent-repo run-workflow -Path <repo> -Until publish-compile-commands` |

### Explicit

| Command | Policy | Summary | Example |
| --- | --- | --- | --- |
| `build` | `explicit` | Build the code-intel CMake preset. | `agent-repo build -Path <repo>` |
| `test` | `explicit` | Run the code-intel CTest preset. | `agent-repo test -Path <repo>` |

### Manual

| Command | Policy | Summary | Example |
| --- | --- | --- | --- |
| `serena-index` | `manual` | Create or update Serena project indexing. | `agent-repo serena-index -Path <repo>` |
| `graphify-update` | `manual` | Create or update the Graphify code graph. | `agent-repo graphify-update -Path <repo>` |
| `ensure-agents-md` | `manual` | Create or merge AGENTS.md workflow guidance. | `agent-repo ensure-agents-md -Path <repo>` |

### Meta

| Command | Policy | Summary | Example |
| --- | --- | --- | --- |
| `help` | `read-only` | Show this command guide. | `agent-repo help` |
