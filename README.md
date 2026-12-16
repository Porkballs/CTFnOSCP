# A Collection of tools for OSCP/CTF/Bug-Bounty 

#### WARNING - There are auto-exploit tools. Check before using!

# Kali Setup — Apps & Programs Inventory

Everything [`KaliSetUpforOSCP.sh`](https://github.com/Porkballs/CTFnOSCP/blob/main/KaliSetUpforOSCP.sh) installs, stages, or configures on a fresh Kali VM.

---

## ⚠️ OSCP+ Compliance Legend

Tools are marked per **OffSec's OSCP+ Exam Guide** (not my own judgement). OffSec's own official allowed list is included at the bottom of this section; anything not on that list is judged against their stated rule: *"no automatic exploitation tools like SQLmap, SQLninja, db_autopwn, browser_autopwn — or any tool that performs a similar function"*.

| Marker | Meaning |
|---|---|
| ✅ | **OSCP+ ALLOWED** — either on OffSec's explicit allowed list, or functionally equivalent to allowed tools (enumeration, single-purpose exploits, payload generators, tunneling, etc.) |
| ⚠️ | **OSCP+ RESTRICTED** — allowed only with conditions (e.g. Responder analyze-only, Metasploit one-target-only) |
| 🚫 | **OSCP+ PROHIBITED** — SQLmap-class auto-exploit tool. Using this in the exam is a violation |

**OffSec's official OSCP+ allowed tools list** (from the OSCP+ Exam FAQ): BloodHound (Legacy & CE), SharpHound, PowerShell Empire, Covenant, PowerView, Rubeus, evil-winrm, Responder *(poisoning/spoofing not allowed)*, CrackMapExec/NetExec, Mimikatz, Impacket, PrintSpoofer.

**⚠️ SQLmap is Kali default but is PROHIBITED on OSCP+.** Same for the three prohibited tools this script installs — they are intentionally included because this toolkit isn't OSCP-exam-only; it's your working red-team box. Just don't run them during the exam.

---

## ⚡ Air-gapped prompt

The script's first question: **"Is this Kali box air-gapped (no internet once deployed)? [y/N]"**

- **Yes** → Docker is enabled and HackTricks + HackTricks Cloud + CyberChef are installed as persistent containers, so the full offline reference set is available with no connectivity. Answer is persisted to `/opt/.toolkit-airgapped` so the weekly `update-toolkit` timer knows to keep updating them.
- **No / default** → Docker is never enabled and none of the three containers are installed — on a normally-connected box the same sites are a browser tab away, so there's no reason to carry the disk/bandwidth/maintenance cost. `update-toolkit` skips that section entirely.

Re-running the script always re-asks; the containers can be added later simply by re-running and answering "y".

---

## 1. System Repositories & apt Packages

### Repositories added
- **Sublime Text** — `download.sublimetext.com/apt/stable` (signed-by keyring)

### Packages installed via `apt-get`

| Package | OSCP+ | Purpose |
|---|---|---|
| `gedit` | ✅ | GUI text editor |
| `sublime-text` | ✅ | Code / notes editor |
| `libreoffice` | ✅ | Office suite (open client docs, loot, and report writing) |
| `flameshot` | ✅ | Screenshot tool with annotation (markup, arrows, blur, copy to clipboard) |
| `seclists` | ✅ | Wordlists |
| `gobuster` | ✅ | Directory / DNS / vhost fuzzer |
| `feroxbuster` | ✅ | Recursive content discovery (Rust) |
| `netexec` | ✅ | **On OffSec allowed list** (as CrackMapExec/NetExec) |
| `eyewitness` | ✅ | Screenshots + headers + default-cred ID for web/RDP/VNC — visual recon |
| `bloodhound` | ✅ | **On OffSec allowed list** — AD attack-path analysis (BloodHound CE: pulls in `neo4j` + `postgresql`) |
| `python3-impacket` | ✅ | Protocol library — dependency for targetedKerberoast, pywhisker, and others |
| `sstimap` | 🚫 | **PROHIBITED** — SQLmap-class auto-exploit for SSTI |
| `chisel-common-binaries` | ✅ | Prebuilt chisel binaries |
| `golang-go` | ✅ | Go toolchain |
| `docker.io` | ✅ | Docker engine — only enabled if you answer "yes" to the air-gapped prompt (runs HackTricks + CyberChef persistent containers) |
| `pipx` | ✅ | Isolated Python app installer |
| `unzip`, `p7zip-full` | ✅ | Archive extraction |
| `wget`, `curl` | ✅ | HTTP downloaders |
| `git` | ✅ | Version control |
| `ruby` | ✅ | Ruby interpreter (for XXEinjector) |
| `build-essential`, `python3-dev` | ✅ | Build deps |
| `libsasl2-dev`, `libldap2-dev`, `libssl-dev` | ✅ | Build deps for `python-ldap` |
| `krb5-user` | ✅ | Kerberos client — provides `kinit`, `klist`, `kdestroy` |
| `libkrb5-dev`, `krb5-config` | ✅ | Kerberos dev headers (for building `gssapi`, `ldeep`) |
| `ntpsec-ntpdate` | ✅ | Time sync — required before Kerberos ops (KRB_AP_ERR_SKEW if drift >5 min) |
| `odat` | ⚠️ | **RESTRICTED** — Oracle Database Attacking Tool. Enumeration modules (`sidguesser`, `passwordguesser`, `tnscmd`) are fine; the `all` module and the exploitation modules (`utlfile`, `dbmsscheduler`, `externaltable` → file write / RCE) automate the discovery → exploitation chain like SQLmap, and `tnspoison` is poisoning. Pulls in `oracle-instantclient-basic`/`-devel` (contrib) |
| `oracle-instantclient-sqlplus` | ✅ | `sqlplus` CLI — manual Oracle TNS interaction once you have credentials. The package registers no ld.so path, so the script writes `/etc/ld.so.conf.d/oracle-instantclient.conf` and runs `ldconfig`, otherwise `sqlplus` fails on `libclntsh.so` |

---

## 2. Python Libraries (system pip, `--break-system-packages`)

All libraries — utility only, no OSCP+ classification needed.

| Library | Used by |
|---|---|
| `python-ldap` | PowerView-py, general AD tooling |
| `pyasn1`, `pyasn1-modules` | `windapsearch.py` |
| `pylnk3` | `hashgrab.py` |
| `ldap3`, `pycryptodome` | Ad-hoc LDAP scripting, `ldapsearch-ad`, `ldeep` |
| `gssapi` | Python GSSAPI bindings — enables Kerberos auth for `ldap3` + Impacket |

Also from `XSStrike/requirements.txt`: `python-Levenshtein`, `prettytable`, `requests`, `tld`, `fuzzywuzzy`.

---

## 3. Python Tools (pipx — global CLI commands)

| Command | OSCP+ | Purpose |
|---|---|---|
| `ldapsearch-ad.py` | ✅ | LDAP enum (equivalent to allowed PowerView/windapsearch) |
| `ldeep` | ✅ | **In-depth** LDAP enum — bitlocker keys, silos, auth policies, SCCM, LAPS |
| `bloodyAD` | ✅ | **Write-side** AD privilege abuse — WriteOwner/WriteDACL/GenericAll, RBCD, shadow creds, DCsync |
| `wenum` | ✅ | Fuzzer (equivalent to allowed DirBuster/gobuster) |
| `gopherus3` | ✅ | Generates SSRF **payloads** — operator manually delivers them |
| `droopescan` | ✅ | CMS version/plugin enumeration (Drupal, Silverstripe, WordPress, Joomla) |
| `pywhisker` | ✅ | Shadow Credentials attack — (re)sets `msDS-KeyCredentialLink` for cert-based auth |

Note on `gopherus3`: it doesn't auto-exploit — it generates payload strings you paste into your own request. Analogous to using `revshells.com` to build a reverse shell. Not a SQLmap-class tool.

Note on `droopescan`: its `cement` dependency (old release) imports the Python 2-era `imp` module, which Python 3.12+ removed — it crashes with `ModuleNotFoundError: No module named 'imp'` on current Kali out of the box. The script pins a working version automatically (`pipx inject droopescan cement==2.10.14 setuptools --force`); if you installed it manually before this fix, run that command yourself.

---

## 4. Standalone Applications

### Installed under `/opt/`

| Path | OSCP+ | What |
|---|---|---|
| `/opt/ligolo-ng/proxy` | ✅ | Tunneling proxy (symlinked to `/usr/local/bin/ligolo-proxy`) |
| `/opt/ligolo-ng/agents/linux/agent` | ✅ | Ligolo Linux agent |
| `/opt/ligolo-ng/agents/windows/agent.exe` | ✅ | Ligolo Windows agent |
| `/opt/hacktricks/` | ✅ | HackTricks — served at `http://localhost:3337` via Docker (persistent) — **air-gapped install only** |
| `/opt/hacktricks-cloud/` | ✅ | HackTricks Cloud — served at `http://localhost:3338` via Docker (persistent) — **air-gapped install only** |
| CyberChef (Docker) | ✅ | `ghcr.io/gchq/cyberchef:latest` — served at `http://localhost:3339` (persistent) — **air-gapped install only** |
| `/opt/XSStrike/` | 🚫 | **PROHIBITED** — SQLmap-class auto-exploit for XSS |
| `/opt/XXEinjector/` | 🚫 | **PROHIBITED** — SQLmap-class auto-exploit for XXE |
| `/opt/joomla-bruteforce/` | ✅ | Joomla admin login brute force — single-purpose, not auto-exploit |
| `/opt/targetedKerberoast/` | ✅ | **On OffSec allowed list** — Kerberoasts every reachable SPN account in one pass |
| `/opt/BloodHound-Legacy/` | ✅ | **On OffSec allowed list** — classic standalone GUI, frozen at v4.3.1 |

### Wrappers on `/usr/local/bin/`

| Command | OSCP+ | Wraps |
|---|---|---|
| `ligolo-proxy` | ✅ | Symlink → `/opt/ligolo-ng/proxy` |
| `xsstrike` | 🚫 | Shim → `python3 /opt/XSStrike/xsstrike.py` |
| `xxeinjector` | 🚫 | Shim → `ruby /opt/XXEinjector/XXEinjector.rb` |
| `joomla-bruteforce` | ✅ | Shim → `python3 /opt/joomla-bruteforce/joomla-brute.py` |
| `targetedKerberoast` | ✅ | Shim → `python3 /opt/targetedKerberoast/targetedKerberoast.py` |
| `bloodhound-legacy` | ✅ | Shim → `/opt/BloodHound-Legacy/BloodHound --no-sandbox` |
| `bloodhound-start`, `bloodhound-setup` | ✅ | BloodHound CE (from apt package `bloodhound`) |
| `update-toolkit` | ✅ | Updates everything non-apt; CyberChef + HackTricks only on an air-gapped install (also runs weekly via systemd timer) |

### BloodHound — one-time setup

Both editions share one apt-installed Neo4j backend (`bolt://localhost:7687`) — run only one GUI at a time against it.

**CE** (apt package `bloodhound` — current, actively developed):
```bash
sudo bloodhound-setup                 # starts postgresql, creates db, starts neo4j
# Browser: http://localhost:7474 — log in neo4j/neo4j, set a new password
sudo vim /etc/bhapi/bhapi.json        # put the new Neo4j password in
sudo bloodhound-start
# Browser: http://localhost:8080/ui/login
# Default login "admin" — generated password prints on first start, or:
journalctl -u bloodhound 2>/dev/null | grep "Initial Password Set To:"
# Reset anytime: sudo env bhe_recreate_default_admin=true bloodhound-start
```

**Legacy** (frozen v4.3.1 — what most OSCP/HTB walkthroughs and `Bloodhound_Cyphers.md` assume):
```bash
sudo neo4j start                      # if CE setup above hasn't started it already
bloodhound-legacy                     # connects to bolt://localhost:7687
```

### Other

| Item | OSCP+ | Location |
|---|---|---|
| RustScan | ✅ | GitHub `.deb` — port scanner |
| Obsidian | ✅ | GitHub `.deb` — note-taking / vault |
| Powerline fonts | ✅ | User-level install |
| `rockyou.txt` extracted | ✅ | `/usr/share/wordlists/rockyou.txt` |

---

## 4a. Note-Taking Tools

Tools for documenting findings, annotating screenshots, and writing reports during engagements.

| Tool | OSCP+ | Install | Purpose |
|---|---|---|---|
| **Obsidian** | ✅ | GitHub `.deb` (auto-updated via `update-toolkit`) | Primary note vault — Markdown-based, local, works offline. Use for structured engagement notes, methodology checklists, and loot storage |
| **flameshot** | ✅ | apt | Screenshot + annotation — arrows, boxes, text, blur, copy-to-clipboard. Primary tool for evidence capture during reporting |
| **Sublime Text** | ✅ | apt (repo) | Fast file/code editor. Good for editing payloads, scripts, and quick notes |
| **LibreOffice** | ✅ | apt | Open `.docx`/`.xlsx` loot from shares; write formal reports if not using SysReptor |
| **gedit** | ✅ | apt | Lightweight GUI editor for quick edits |

### Flameshot quick-reference

```bash
# GUI capture with annotation toolbar
flameshot gui

# Fullscreen capture direct to clipboard
flameshot full --clipboard

# Capture and save to file
flameshot gui --path ~/Screenshots/

# Bind to PrintScreen in your desktop settings for instant access
```

### Obsidian vault layout suggestion for engagements

```
Vault/
├── 00-Templates/          # recon, nmap, finding templates
├── 01-Active/
│   └── <engagement>/
│       ├── Recon/         # nmap, enum notes
│       ├── Foothold/      # initial access steps
│       ├── PrivEsc/       # privesc notes + evidence
│       └── Loot/          # credentials, hashes, flags
└── 02-Reference/          # methodology, cheat sheets, payloads
```

### Persistent Docker services

**Installed only if you answered "yes" to the air-gapped prompt at the start of the script.** On a normally-connected box, Docker is never enabled and none of this exists.

All three auto-start on boot via `--restart unless-stopped`. Check with `sudo docker ps`.

| Container | URL | Image |
|---|---|---|
| `hacktricks` | http://localhost:3337 | `ghcr.io/hacktricks-wiki/hacktricks-cloud/translator-image` |
| `hacktricks-cloud` | http://localhost:3338 | `ghcr.io/hacktricks-wiki/hacktricks-cloud/translator-image` |
| `cyberchef` | http://localhost:3339 | `ghcr.io/gchq/cyberchef:latest` |

Management:
- Stop all: `sudo docker stop hacktricks hacktricks-cloud cyberchef`
- Start all: `sudo docker start hacktricks hacktricks-cloud cyberchef`
- Status: `sudo docker ps`
- Logs: `sudo docker logs -f <container>`

### Firefox bookmarks (enterprise policy)

**Air-gapped installs only** (same condition as the Docker services above — no containers, no bookmarks).

Added to the bookmarks toolbar via `policies.json` (survives profile resets). Restart Firefox to see them.

| Bookmark | URL |
|---|---|
| HackTricks | http://localhost:3337 |
| HackTricks Cloud | http://localhost:3338 |
| CyberChef | http://localhost:3339 |

Policy files: `/usr/lib/firefox-esr/distribution/policies.json` and `/etc/firefox/policies/policies.json`

### Updates

| What | Command |
|---|---|
| apt tools | `sudo apt update && sudo apt upgrade` |
| Everything else | `sudo update-toolkit` (also runs weekly via `update-toolkit.timer`) |

`update-toolkit` covers: pipx tools, pip libraries, /opt git clones (XSStrike, XXEinjector, joomla-bruteforce, targetedKerberoast), all GitHub release binaries (including Obsidian and RustScan), raw GitHub scripts, and — only on an air-gapped install, marked by `/opt/.toolkit-airgapped` — CyberChef (docker pull) and HackTricks (git pull + container restart).

---

## 5. Windows Toolkit — `~/Toolkit/Windows/`

### `Windows/AD/` — Active Directory tooling

**PowerShell scripts** — all ✅ (single-purpose scripts, not auto-exploit frameworks)

| File | OSCP+ | Purpose |
|---|---|---|
| `PowerView.ps1` | ✅ | **On OffSec allowed list** |
| `PowerUp.ps1` | ✅ | Local privesc audit (PowerSploit) |
| `Invoke-Kerberoast.ps1` | ✅ | Auto-request Kerberoast hashes (Kerberoasting is a manual technique) |
| `adPEAS.ps1` | ✅ | AD enum aggregator |
| `DomainPasswordSpray.ps1` | ✅ | Password spray |
| `Powermad.ps1` | ✅ | `ms-DS-MachineAccountQuota` abuse |
| `PowerUpSQL.ps1` | ✅ | SQL Server enum + specific attacks |
| `Invoke-RunasCs.ps1` | ✅ | Execute-as-user helper |

**Pre-compiled .NET binaries** (Flangvik/SharpCollection)

| Binary | OSCP+ | Purpose |
|---|---|---|
| `Rubeus.exe` | ✅ | **On OffSec allowed list** — Kerberos attacks |
| `Certify.exe` | ✅ | AD CS template enumeration |
| `SharpUp.exe` | ✅ | Local privesc audit |
| `SharpGPOAbuse.exe` | ✅ | GPO abuse (specific single attack) |
| `SharpSCCM.exe` | ✅ | SCCM attacks (specific tool) |
| `SharpShares.exe` | ✅ | Share enumeration |
| `KrbRelayUp.exe` | ✅ | Kerberos relay privesc (specific attack chain) |
| `GMSAPasswordReader.exe` | ✅ | gMSA password reader (single-purpose) |

**Additional binaries**

| Binary | OSCP+ | Purpose |
|---|---|---|
| `SpoolSample.exe` | ✅ | PrinterBug trigger (single-purpose) |
| `SeManageVolumeExploit.exe` | ✅ | Specific privesc (analogous to PrintSpoofer) |
| `SharpHound.exe`, `SharpHound.ps1` | ✅ | **On OffSec allowed list** — BloodHound collector |
| `Snaffler.exe` | ✅ | Share credential loot (analogous to Impacket workflow) |
| `mimikatz.exe` | ✅ | **On OffSec allowed list** |
| `kerbrute_{linux,darwin,windows}_amd64[.exe]` | ✅ | User enum + password spray |
| `windapsearch-{linux,darwin,windows}-amd64[.exe]` | ✅ | LDAP enum |
| `windapsearch.py` | ✅ | LDAP enum (Python) |
| `PsExec64.exe` | ✅ | Remote exec (Sysinternals) |
| `procdump64.exe` | ✅ | Process dump (Sysinternals) |
| `ADExplorer64.exe` | ✅ | AD inspection (Sysinternals) |
| `aquatone` | ✅ | Visual recon — also symlinked to `/usr/local/bin/aquatone` so it's usable directly on Kali |
| `azurehound` | ✅ | Azure attack-path collector (analogous to BloodHound) |
| `nc64.exe` | ✅ | Netcat |
| `agent.exe`, `proxy` | ✅ | Ligolo binaries |

### `Windows/EXEs/` — General exploitation binaries

| Binary | OSCP+ | Purpose |
|---|---|---|
| `chisel`, `chiselx64.exe` | ✅ | Tunneling |
| `GodPotato/GodPotato-NET{2,35,4}.exe` | ✅ | `SeImpersonate` → SYSTEM (single-purpose) |
| `JuicyPotato.exe` | ✅ | Legacy `SeImpersonate` → SYSTEM |
| `PrintSpoofer{64,32}.exe` | ✅ | **On OffSec allowed list** |
| `plink.exe` | ✅ | SSH tunneling |
| `nc.exe`, `nc64.exe` | ✅ | Netcat |
| `Procmon/...` | ✅ | Process monitor (Sysinternals) |
| `PowerUp.ps1` | ✅ | Copy of `../AD/PowerUp.ps1` |
| `agent.exe` | ✅ | Ligolo agent |

### `Windows/` (top-level)

| File | OSCP+ | Purpose |
|---|---|---|
| `pspy64` | ✅ | Linux process snooping (misplaced — actually a Linux tool) |
| `winPEASx64.exe` | ✅ | Windows privesc enum |
| `SharpHound.exe`, `SharpHound.ps1` | ✅ | Copy of `AD/SharpHound.*` |
| `kerbrute`, `kerbrute.exe` | ✅ | Copies of `AD/kerbrute_*` |

---

## 6. Linux Toolkit — `~/Toolkit/LinuxTools/`

| File | OSCP+ | Purpose |
|---|---|---|
| `linpeas.sh` | ✅ | Linux privesc enum |
| `lse.sh` | ✅ | Linux Smart Enumeration |
| `unix-privesc-check` | ✅ | Privesc audit |
| `hashgrab.py` | ✅ | Generates SCF/URL/LNK forced-authentication files — drop on an SMB share to coerce NTLM auth from anyone who browses it, capture the hash with Responder/ntlmrelayx |
| `chisel` | ✅ | Tunneling |
| `nc` | ✅ | Netcat |
| `KvcForensic/KvcForensic{,_static}` | ✅ | Offline `lsass.dmp` parsing (analogous to mimikatz) |
| `KvcForensic/KvcForensic.json` | ✅ | Offset templates |

---

## 7. Manual Follow-up (Not Auto-Fetched)

All ✅ for OSCP+ (utility scripts, editors, legacy tools).

### `Windows/AD/`
- `ADenum.ps1` — pick a fork
- `chrome_online.paf.exe` — PortableApps.com
- `Get-SPN.ps1` — not standalone; use PowerView's `Get-DomainSPNTicket`
- `ldapdomaindump.exe` — `pipx install ldapdomaindump`
- `Microsoft.ActiveDirectory.Management.dll` — extract from RSAT
- `vncpwd.exe` — legacy
- `watch_processes.ps1` — custom script

### `Windows/EXEs/`
- `adduser.c` / `adduser.exe` — custom code
- `base64.ps1` — custom script
- `dirty_pipe_*.c` — CVE-2022-0847 POCs
- `Juicy.Potato.x86.exe` — older variant
- `socat` / `socatx64.exe` — try `3ndG4me/socat`

### `Windows/` (top-level)
- `powershell_reverse_base64.ps1` — custom script

---

## 8. OSCP+ Exam Checklist

**Before the exam, remember these are 🚫 PROHIBITED — do NOT run them:**

- `sstimap` — even if you find SSTI, do it manually with Tplmap-style payload testing or by hand
- `xsstrike` — XSS must be exploited manually (Burp Repeater + custom payloads)
- `xxeinjector` — XXE payloads must be constructed manually
- **`sqlmap`** *(Kali default)* — SQLi must be exploited manually. Use manual UNION/blind/time-based techniques
- `nessus`, `openvas`, `nexpose` — no mass vuln scanners

**Also remember these OSCP+ RESTRICTIONS:**

- ⚠️ **Metasploit** — allowed against ONE target only (Auxiliary, Exploit, Post modules or Meterpreter)
- ⚠️ **Responder** — allowed in analyze-only mode (`-A`). **Poisoning/spoofing is prohibited**
- ⚠️ **`odat`** — enumeration modules only (`sidguesser`, `passwordguesser`, `tnscmd`). The `all` module and the exploitation modules (`utlfile`, `dbmsscheduler`, `externaltable`) are SQLmap-class auto-exploit, and `tnspoison` is poisoning — do NOT run them
- ⚠️ **No spoofing** — IP, ARP, DNS, NBNS, etc.

**All the ⚡ tools I originally flagged are actually ✅ ALLOWED on OSCP+:**
mimikatz, Rubeus, kerbrute, netexec, all Sharp* tools, all Potato exploits, PrintSpoofer, SpoolSample, Snaffler, gopherus3 (payload gen only), hashgrab (forced-auth file generator — not network poisoning, so distinct from the Responder restriction above), KvcForensic, DomainPasswordSpray, Invoke-Kerberoast, targetedKerberoast, pywhisker (Shadow Credentials), etc.

The OSCP+ line isn't "does it automate anything?" — it's "does it automate the vulnerability discovery → exploitation chain like SQLmap does?" Almost none of the AD/privesc tools do that. They're targeted single-purpose exploits or enumeration, both of which OffSec explicitly permits.

---

## 9. Quick-Reference Command Map

| Command | OSCP+ | Attack surface | Provided by |
|---|---|---|---|
| `subl` | ✅ | (editor) | Sublime Text (apt) |
| `feroxbuster`, `gobuster` | ✅ | Content discovery | apt |
| `wenum` | ✅ | Parameter fuzzing | pipx |
| `netexec` (`nxc`) | ✅ | SMB/WinRM/LDAP/MSSQL | apt |
| `odat` | ⚠️ | Oracle TNS enumeration (SID / credential guessing) — exploitation modules prohibited | apt |
| `sqlplus` | ✅ | Oracle SQL client — manual interaction once you have creds | apt (`oracle-instantclient-sqlplus`) |
| `eyewitness` | ✅ | Screenshot + header + default-cred recon | apt |
| `bloodhound-start`, `bloodhound-legacy` | ✅ | AD attack-path analysis (CE / Legacy GUI) | apt / GitHub release |
| `droopescan` | ✅ | CMS enumeration (Drupal/WordPress/Joomla/Silverstripe) | pipx |
| `aquatone` | ✅ | Screenshot/visual recon across hosts | GitHub release, `/usr/local/bin/` |
| `sstimap` | 🚫 | SSTI → RCE | apt |
| `xsstrike` | 🚫 | XSS | wrapper |
| `xxeinjector` | 🚫 | XXE | wrapper |
| `joomla-bruteforce` | ✅ | Joomla admin login brute force | wrapper |
| `targetedKerberoast` | ✅ | Kerberoast every SPN account reachable, no TGT needed first | wrapper |
| `pywhisker` | ✅ | Shadow Credentials — add/list/remove `msDS-KeyCredentialLink` | pipx |
| `gopherus3` | ✅ | SSRF payloads | pipx |
| `ldapsearch-ad.py` | ✅ | AD LDAP enum | pipx |
| `ldeep` | ✅ | In-depth AD LDAP enum (LAPS, silos, SCCM, etc.) | pipx |
| `bloodyAD` | ✅ | AD write-side abuse (WriteOwner/DACL, RBCD, DCsync, shadow creds) | pipx |
| `kinit`, `klist`, `kdestroy` | ✅ | Kerberos TGT request / manage | apt (`krb5-user`) |
| `ntpdate` | ✅ | Sync clock before Kerberos ops | apt (`ntpsec-ntpdate`) |
| `rustscan` | ✅ | Fast port scanning | GitHub `.deb` |
| `ligolo-proxy` | ✅ | Reverse tunneling | `/opt/ligolo-ng/` |
| `update-toolkit` | ✅ | Update all non-apt tools (binaries, pipx; CyberChef/HackTricks if air-gapped) | `/usr/local/bin/` |
| `7z` | ✅ | Archive extraction | apt |

---

*Classifications derived from the OSCP+ Exam Guide (help.offsec.com) and OSCP+ Exam FAQ. Regenerate this file after modifying [`KaliSetUpforOSCP.sh`](https://github.com/Porkballs/CTFnOSCP/blob/main/KaliSetUpforOSCP.sh).*
