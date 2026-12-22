# Artex Fork — Session State

Captured: 2026-12-17 12:38 PDT · Host: alexandra-palace (192.168.1.71)

## Deployments

- **Live install (do not disturb):** `/opt/artex`, `./artex -addr :25057`, pid 548825, origin `jiwoochris/artex-global` @ `06b36d7`, DB `artex` on host PostgreSQL.
- **Fork install:** `/opt/artex-fork`, origin `anonartex/Artex` @ `9e7076b`, Docker Compose project `artex-fork`.
  - `artex-fork-artex-1`: `0.0.0.0:25058 -> 8787` (UI), `127.0.0.1:25059 -> 8788` (recording proxy)
  - `artex-fork-postgres-1`: own Postgres 16 container, DB/user `artex_fork`, no host port
  - `artex-fork-caldera-1`: Caldera sidecar
  - Volumes: `artex-fork_artex_data`, `artex-fork_artex_keys`, `artex-fork_pgdata`, `artex-fork_caldera_data`
- Fork only intentional compose edits: host ports 25058/25059 + `.env` (`POSTGRES_USER/PASSWORD/DB`, bind).
- **LLM profiles copied from live:** `Local-Tactical` (`http://192.168.1.71:11434/v1`, `ravenx-cyberagent`), `Online-Strategic` (Nous `deepseek/deepseek-v4-pro`, default). Keys encrypted at rest in fork.

## Skills (58 in fork image `/app/skills`)

Sections 1 and 2 assigned; section 3 pending; current per-agent visibility:

- planner: atomic-red-team, credking-operations, edr-bypass-re, tor-egress
- mainagent: tor-egress
- worker: api-recon, atomic-red-team, caldera-adversary-emulation, credking-operations, edr-bypass-re, malware-analysis, patch-diff, rea, third-party-code-review, youmaypasser-operations, zero-day-research
- auto: api-recon
- pentest: api-recon, atomic-red-team, caldera-adversary-emulation, codeaudit, credking-operations, edr-bypass-re, exfiltration, exploit-development, linux-privesc, malware-analysis, patch-diff, peass-ng-operations, rea, reverse-engineering, sysinternals-toolkit, third-party-code-review, tor-egress, tunneling-port-forwarding, windows-privesc, youmaypasser-operations, zero-day-research
- retester: tor-egress
- exploiter: api-recon, atomic-red-team, caldera-adversary-emulation, codeaudit, credking-operations, edr-bypass-re, exfiltration, exploit-development, linux-privesc, malware-analysis, patch-diff, peass-ng-operations, rea, reverse-engineering, sysinternals-toolkit, third-party-code-review, tor-egress, tunneling-port-forwarding, windows-privesc, youmaypasser-operations, zero-day-research
- postex: exfiltration, linux-privesc, peass-ng-operations, sysinternals-toolkit, tor-egress, tunneling-port-forwarding, windows-privesc
- webapp: api-security, email-parser-attacks, http-request-smuggling, payloads-all-the-things, php2shell, playwright-cli, saml-attacks, ssrf-url-bypass, web-pentesting
- recon: active-recon, api-recon, bbot-recon, dns-recon, external-recon, google-dorking, nmap-scanning, osint-pentest-tools, penetration-testing-wsl, scopesentry, shodan-operations
- goals/reporter: none

## Agents on fork

| key | name | notes |
|---|---|---|
| goals | Goal Decomposer | builtin |
| planner | Planner | builtin; has `list_executors` tool |
| mainagent | Main | builtin |
| worker | Worker | builtin; always an executor |
| auto | Auto | builtin |
| pentest | Penetration Testing | builtin assistant |
| reporter | Report writer | custom, trigger exists (legacy) |
| retester | Vulnerability Retest | custom |
| exploiter | Exploiter | custom, `interactive_shell=true`, `planner_executor=true`; on-finding trigger parallel, max 10 |
| postex | Post-Exploitation | custom, `interactive_shell=true`, `planner_executor=true`; section 4 executor |
| webapp | Web/API | custom, `interactive_shell=true`, `planner_executor=true`; section 2 executor |
| recon | Recon/OSINT | custom, `interactive_shell=true`, `planner_executor=true`; section 1 executor |

## Prompts & Rules

- Active fork prompts: original fork **v1** English prompts (translation v2 was added then deleted/restored). Base prompt prepended as new **v2** for planner, mainagent, worker, pentest, retester; custom executors (exploiter/postex/webapp/recon) embed base prompt in their v1.
- `local/base-prompt.md` (repo copy; workspace copy at `/home/raajee/.openclaw/workspace/coordinator/base-prompt.md`): rule 1 Tor-first egress with clearnet fallback; rule 2 immediate exploitation of findings. Scope wording removed.
- Exploiter prompt includes base prompt + exploitation instructions; postex prompt includes base prompt + post-exploitation instructions.
- Global proxy setting: **not configured** in fork DB at capture time.
- Tor: `/usr/bin/tor` active, SOCKS5 on `127.0.0.1:9050` only; Docker fork cannot reach host loopback (`172.20.0.1:9050` needs Tor listener/forwarder; not done). Fallback proxy service that was briefly built was **removed** (port 3128 closed, unit/script deleted).

## Scope cleanup (fork DB)

- `task_scope=0`, `company_scope=0`, `task_constraints=0`, `asset_intercept_rules=0`, `task_intercept_rules=0`, `companies=0`, `tasks=0`
- `asset_intercept_default_rules_v1=done` so built-in block rules won't reseed.

## Code changes — fork branch `local/executor-registry` @ `6421c75`

- Task-scoped trigger chats: `agent/runinfo.go`, `agent/chat.go`, `server/conversations.go`
- Task-scoped tools for triggered chats: `server/assembly.go`, `server/server.go`
- Planner executor registry:
  - `planner_executor` column: `db/schema.sql`, `db/config.go`, DTO/API/UI (`server/dto.go`, `server/server_mgmt.go`, `web/src/...`, agent-editor toggle)
  - `list_executors` planner tool: `server/orchestration.go`
  - `add_intent.executor` + validation: `agent/tools.go`, `agent/executor_registry.go`
  - per-agent executor worker (# own prompt/skills/tools): `agent/worker.go`, `server/task_llm.go`, `server/engine.go`, `server/server.go`
- Backups moved out of repo: `/opt/artex-backups/chat_task_context_backup`, `/opt/artex-backups/executor_registry_backup`.
- `local/base-prompt.md` added to repo.

## Open / pending

- Apply base prompt to remaining agents (not done).
- Assign skillset section 3 selectively (sections 1 and 2 done).
- Configure Global proxy / Tor reachable to Docker if desired (not done).
- Live `/opt/artex` untouched except earlier requested 58-skills install (uncommitted in live repo).
- Git repo for live changes not committed.
