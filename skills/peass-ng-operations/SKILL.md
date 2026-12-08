---
name: peass-ng-operations
description: Invoke this skill when an already-reached target host (Linux or Windows, via an obtained shell) needs automated privilege-escalation-candidate enumeration — staging and running linPEAS or winPEAS from PEASS-ng on that target, then handing the output to linux-privesc or windows-privesc for exploitation. This is recon output, not an exploit path by itself, and it runs on the target, not inside ARTEX's own container.
trigger: peass-ng, linpeas, winpeas, privilege escalation, enumeration
---

# PEASS-ng (linPEAS / winPEAS) — Privilege Escalation Recon

[PEASS-ng](https://github.com/carlospolop/PEASS-ng) is real and actively maintained; linPEAS and
winPEAS are its two flagship scripts. The original description of what they do was largely
accurate — the correction here is about *where* they run and what comes after.

## Where this runs

linPEAS/winPEAS execute **on the target host**, using whatever shell/session access has already
been obtained on that machine (an Impacket `wmiexec.py`/`psexec.py` session, an SSH session, a
reverse shell, etc.) — not inside ARTEX's own Debian container. ARTEX's container is the staging
point: it has `curl`/`wget`/`git` to fetch the scripts, but the scripts themselves must be
transferred to and executed on the target.

```bash
# From ARTEX's container: fetch the script
curl -L https://github.com/carlospolop/PEASS-ng/releases/latest/download/linpeas.sh -o linpeas.sh
curl -L https://github.com/carlospolop/PEASS-ng/releases/latest/download/winPEAS.exe -o winpeas.exe

# Stage onto the target via whatever transfer channel the existing session supports
# (impacket smbclient.py put, a web server + certutil/curl on the target, scp, etc.),
# then execute ON the target:
#   Linux target:   ./linpeas.sh
#   Windows target:  winpeas.exe
```

## Capabilities

- **linPEAS**: kernel/OS version, installed packages, SUID/SGID/capabilities, sudo
  misconfigurations, cron jobs, writable services/paths, interesting groups (docker/lxd/disk/adm),
  credentials in files/history/env, network configuration, container indicators — color-coded by
  likely exploitability.
- **winPEAS**: OS/patch level, installed software, services (including weak permissions/unquoted
  paths), scheduled tasks, registry-stored credentials, token privileges, AlwaysInstallElevated,
  UAC level, and more — same color-coded output convention.

Both also have a network-discovery mode (`linpeas.sh -t`/`-d`/`-i`) that does light host/port
discovery from the target's vantage point — useful for lateral movement planning, but it duplicates
`nmap-scanning`'s job and should not replace a proper nmap pass from ARTEX's container when network
position allows one.

## Handoff — this is recon, not exploitation

PEASS-ng output is a prioritized list of *candidates*, not a shell. Once it flags something
(writable service binary, SUID binary, a specific CVE-vulnerable kernel, cron wildcard injection,
etc.), hand off to the matching technique skill:

- **Linux target** → `linux-privesc` for the exact exploitation steps for whatever linPEAS flagged
  (SUID/capability abuse, sudo escapes, cron/PATH hijacks, LD_PRELOAD, container breakout, etc.)
- **Windows target** → `windows-privesc` for the exact exploitation steps for whatever winPEAS
  flagged (service/DLL/COM hijacking, Potato-family token impersonation, AlwaysInstallElevated,
  scheduled task abuse, etc.)
- If the target turns out to be domain-joined and the finding is AD-specific (cached domain
  credentials, LAPS, delegation), hand off to `active-directory-attacks` instead.
- `internal-pentest-operations` is the orchestrator tying the discovery → AD → privesc →
  lateral-movement phases together across an engagement; this skill is its Phase 4 recon step.

## Safety & Authorization

Use requires written engagement authorization, for the user's own authorized red team / internal
pentest work only. Staging an executable onto a production host is a real action on that host —
treat it with the same non-destructive-by-default posture as the rest of an ARTEX engagement (see
this repo's `CLAUDE.md`), and don't run winPEAS/linPEAS modules that actively exploit (as opposed
to merely enumerate) without the same sign-off any other exploitation step would need.
