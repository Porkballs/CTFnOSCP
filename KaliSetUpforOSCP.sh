#!/bin/bash
#
# KaliSetUpforOSCP.sh
# https://github.com/Porkballs/CTFnOSCP/blob/main/KaliSetUpforOSCP.sh
#

set -euo pipefail

# ---- Setup ------------------------------------------------------------------

# Resolve the script's own directory so relative file lookups don't depend on CWD
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Use sudo only if not already root
if [ "$(id -u)" -eq 0 ]; then
    SUDO=""
else
    SUDO="sudo"
fi

log() { printf '\n[*] %s\n' "$*"; }
warn() { printf '\n[!] %s\n' "$*" >&2; }

# Resolve "owner/repo" → latest GitHub release tag (e.g. v1.2.3).
# Defined here so it's available throughout the entire script — not just
# the toolkit section where it was previously first defined.
gh_latest_tag() {
    curl -sLI -o /dev/null -w '%{url_effective}' \
        "https://github.com/$1/releases/latest" \
        | sed -E 's|.*/tag/||; s|/$||'
}

# ---- Air-gapped prompt -------------------------------------------------------
# HackTricks and CyberChef are Docker-based offline references. Worth having
# on a box with no internet access once deployed; just dead weight (disk,
# bandwidth, an unused Docker install) on a normally-connected one where the
# same sites are a browser tab away. Answer persisted to /opt/.toolkit-airgapped
# so update-toolkit's weekly timer knows whether to bother with them later.
read -rp "Is this Kali box air-gapped (no internet once deployed)? [y/N]: " AIRGAPPED_ANS < /dev/tty || AIRGAPPED_ANS="n"
case "$AIRGAPPED_ANS" in
    [yY]*) AIRGAPPED=true ;;
    *)     AIRGAPPED=false ;;
esac

# ---- System update + core packages ------------------------------------------

# Add the official Sublime Text repository (modern signed-by approach;
# apt-key is deprecated). Skips if any sublime-text source already exists,
# regardless of keyring filename, to avoid Signed-By conflicts.
if grep -rq 'download\.sublimetext\.com' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
    log "Sublime Text repository already configured, skipping."
elif [ ! -f /etc/apt/keyrings/sublimehq-archive.gpg ]; then
    log "Adding Sublime Text repository..."
    $SUDO install -d -m 0755 /etc/apt/keyrings
    curl -fsSL https://download.sublimetext.com/sublimehq-pub.gpg \
        | $SUDO gpg --dearmor -o /etc/apt/keyrings/sublimehq-archive.gpg
    echo "deb [signed-by=/etc/apt/keyrings/sublimehq-archive.gpg] https://download.sublimetext.com/ apt/stable/" \
        | $SUDO tee /etc/apt/sources.list.d/sublime-text.list >/dev/null
fi

log "Updating package lists and upgrading..."
$SUDO apt-get update -y
$SUDO DEBIAN_FRONTEND=noninteractive apt-get upgrade -y

log "Installing core tools..."
# DEBIAN_FRONTEND=noninteractive prevents krb5-user's default-realm prompt
# (and any other package's debconf prompts) from stalling the script.
$SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y \
    gedit \
    sublime-text \
    libreoffice \
    flameshot \
    seclists \
    gobuster \
    feroxbuster \
    netexec \
    eyewitness \
    bloodhound \
    python3-impacket \
    sstimap \
    chisel-common-binaries \
    golang-go \
    docker.io \
    pipx \
    unzip \
    p7zip-full \
    wget \
    curl \
    git \
    build-essential \
    python3-dev \
    ruby \
    krb5-user \
    libkrb5-dev \
    krb5-config \
    ntpsec-ntpdate \
    libsasl2-dev \
    libldap2-dev \
    libssl-dev

# ---- Oracle TNS tooling -----------------------------------------------------
# odat pulls oracle-instantclient-basic/-devel (Kali contrib) in as dependencies;
# sqlplus ships as a separate binary package from the same source. Deliberately
# kept out of the core apt list above: these live in contrib, and one missing
# package there would abort the whole provisioning run under `set -e`.
log "Installing Oracle TNS tooling (odat + sqlplus)..."
if $SUDO DEBIAN_FRONTEND=noninteractive apt-get install -y odat oracle-instantclient-sqlplus; then
    # The Kali packages drop their libs under /usr/lib/oracle/<ver>/client64/lib
    # but register no ld.so search path, so sqlplus dies with
    # "error while loading shared libraries: libclntsh.so". Glob the version
    # instead of pinning it - Kali currently ships 12.2 but has shipped 19.6.
    ORACLE_LIB=$(ls -d /usr/lib/oracle/*/client64/lib 2>/dev/null | sort -V | tail -1)
    if [ -n "$ORACLE_LIB" ]; then
        echo "$ORACLE_LIB" | $SUDO tee /etc/ld.so.conf.d/oracle-instantclient.conf >/dev/null
        $SUDO ldconfig
        log "Registered Oracle client libs: $ORACLE_LIB"
    else
        warn "No /usr/lib/oracle/*/client64/lib found - sqlplus will not run until its libs are on the ld.so path"
    fi
else
    warn "Oracle TNS tooling did not install - check that 'contrib' is enabled in /etc/apt/sources.list"
fi

# ---- Python deps ------------------------------------------------------------
# Libraries (not applications), so pipx is the wrong tool. Install with pip
# into the system Python (Kali enforces PEP 668, hence --break-system-packages).
#   - python-ldap         : LDAP bindings (PowerView-py, windapsearch, etc.)
#   - pyasn1 / -modules   : ASN.1 support, required by windapsearch.py
#   - pylnk3              : LNK file parsing, required by hashgrab.py
#   - ldap3               : pure-Python LDAP (used by bloodyAD, ldeep, etc.)
#   - pycryptodome        : crypto backend for ldapsearch-ad NTLM auth
#   - gssapi              : Python GSSAPI bindings — enables Kerberos auth
#                           via ldap3 and impacket (needs libkrb5-dev at build)
#   - rich                : terminal formatting, required by targetedKerberoast.py
#                           (impacket itself comes from apt: python3-impacket)

log "Installing Python libraries (python-ldap, pyasn1*, pylnk3, ldap3, pycryptodome, gssapi, rich)..."
$SUDO pip install --break-system-packages \
    python-ldap \
    'pyasn1>=0.4.5' \
    'pyasn1-modules>=0.2.5' \
    pylnk3 \
    ldap3 \
    pycryptodome \
    gssapi \
    rich

pipx ensurepath

# ---- Docker service ---------------------------------------------------------
# Only needed for HackTricks/CyberChef (the only things in this script that
# use Docker). Skipped entirely when not air-gapped, per the prompt above.
if [ "$AIRGAPPED" = true ]; then
    # Enable so containers with --restart always survive reboots.
    log "Enabling Docker service..."
    $SUDO systemctl enable docker --now 2>/dev/null || warn "Could not enable Docker (non-systemd env?)"

    # Add current user to the docker group so docker commands don't need sudo.
    # Takes effect on next login — for this session use: newgrp docker
    if ! groups "$USER" | grep -qw docker; then
        $SUDO usermod -aG docker "$USER"
        log "Added $USER to docker group (takes effect on next login)"
    fi

    $SUDO mkdir -p /opt && $SUDO touch /opt/.toolkit-airgapped
else
    log "Not air-gapped — skipping Docker service enable (HackTricks/CyberChef not installed)."
fi

# ---- Rockyou ----------------------------------------------------------------

log "Extracting rockyou.txt if needed..."
if [ -f /usr/share/wordlists/rockyou.txt.gz ]; then
    $SUDO gunzip /usr/share/wordlists/rockyou.txt.gz
elif [ -f /usr/share/wordlists/rockyou.txt ]; then
    echo "    Already extracted, skipping."
else
    warn "rockyou.txt(.gz) not found — is the wordlists package installed?"
fi

# ---- Powerline fonts --------------------------------------------------------

log "Installing Powerline fonts..."
mkdir -p ~/Scripts
cd ~/Scripts
if [ ! -d fonts ]; then
    git clone https://github.com/powerline/fonts
else
    git -C fonts pull --ff-only || true
fi
cd fonts
chmod +x install.sh
./install.sh
cd "$SCRIPT_DIR"

# ---- RustScan (latest release) ----------------------------------------------
# GitHub's /releases/latest/download/<asset> redirect always points at the most
# recent non-prerelease asset — no version pinning needed.

log "Installing latest RustScan from GitHub..."
RUSTSCAN_TMP=$(mktemp -d)
trap 'rm -rf "$RUSTSCAN_TMP"' EXIT

RUSTSCAN_URL="https://github.com/bee-san/RustScan/releases/latest/download/rustscan.deb.zip"

if wget -q --show-progress -O "$RUSTSCAN_TMP/rustscan.deb.zip" "$RUSTSCAN_URL"; then
    unzip -o "$RUSTSCAN_TMP/rustscan.deb.zip" -d "$RUSTSCAN_TMP/"

    # The zip ships multiple debs (amd64, arm64, etc.). Pick the one for this box.
    ARCH=$(dpkg --print-architecture)
    DEB=$(find "$RUSTSCAN_TMP" -name "rustscan_*_${ARCH}.deb" -print -quit)

    if [ -z "$DEB" ]; then
        warn "No rustscan .deb matched arch '$ARCH'. Available files:"
        find "$RUSTSCAN_TMP" -name "*.deb"
        # Fall back to first .deb so the user at least gets something installable
        DEB=$(find "$RUSTSCAN_TMP" -name "rustscan_*.deb" -print -quit)
    fi

    if [ -n "$DEB" ]; then
        echo "    Installing: $(basename "$DEB")"
        $SUDO dpkg -i "$DEB" || $SUDO apt-get install -f -y
    else
        warn "No .deb found inside the zip; skipping RustScan."
    fi
else
    warn "Could not download RustScan zip; skipping."
fi

# ---- Obsidian (note-taking, GitHub release .deb) ----------------------------
log "Installing Obsidian..."
OBS_TAG=$(gh_latest_tag "obsidianmd/obsidian-releases")
if [ -n "$OBS_TAG" ]; then
    OBS_VER="${OBS_TAG#v}"
    OBS_DEB="obsidian_${OBS_VER}_amd64.deb"
    OBS_URL="https://github.com/obsidianmd/obsidian-releases/releases/download/${OBS_TAG}/${OBS_DEB}"
    OBS_TMP=$(mktemp -d)
    if wget -q --show-progress -O "$OBS_TMP/${OBS_DEB}" "$OBS_URL"; then
        $SUDO dpkg -i "$OBS_TMP/${OBS_DEB}" 2>/dev/null \
            || $SUDO apt-get install -f -y >/dev/null
        echo "    [ok] Obsidian ${OBS_VER} installed"
    else
        warn "Obsidian download failed"
    fi
    rm -rf "$OBS_TMP"
else
    warn "Could not resolve Obsidian latest tag; skipping."
fi

# ---- Ligolo-ng (latest release) ---------------------------------------------
# Asset names embed the version (e.g. ligolo-ng_agent_0.8.3_linux_amd64.tar.gz),
# so resolve the latest tag via curl -I on the /releases/latest redirect.
# Stages all three binaries under /opt/ligolo-ng so the Win/Linux agents are
# ready to copy to targets, and symlinks the proxy onto $PATH.

log "Installing latest Ligolo-ng (linux proxy + linux/windows agents)..."
LIGOLO_TMP=$(mktemp -d)
trap 'rm -rf "$RUSTSCAN_TMP" "$LIGOLO_TMP"' EXIT

# Follow the /releases/latest redirect and pull the tag (e.g. v0.8.3) off the end
LIGOLO_TAG=$(curl -sLI -o /dev/null -w '%{url_effective}' \
    https://github.com/nicocha30/ligolo-ng/releases/latest \
    | sed -E 's|.*/tag/||; s|/$||')

if [ -z "$LIGOLO_TAG" ] || [ "${LIGOLO_TAG#v}" = "$LIGOLO_TAG" ]; then
    warn "Could not resolve Ligolo-ng latest tag (got '$LIGOLO_TAG'); skipping."
else
    LIGOLO_VER="${LIGOLO_TAG#v}"   # strip leading 'v'
    LIGOLO_BASE="https://github.com/nicocha30/ligolo-ng/releases/download/${LIGOLO_TAG}"

    LINUX_PROXY="ligolo-ng_proxy_${LIGOLO_VER}_linux_amd64.tar.gz"
    LINUX_AGENT="ligolo-ng_agent_${LIGOLO_VER}_linux_amd64.tar.gz"
    WIN_AGENT="ligolo-ng_agent_${LIGOLO_VER}_windows_amd64.zip"

    echo "    Latest tag: $LIGOLO_TAG"

    cd "$LIGOLO_TMP"
    for asset in "$LINUX_PROXY" "$LINUX_AGENT" "$WIN_AGENT"; do
        echo "    Fetching $asset"
        wget -q --show-progress -O "$asset" "${LIGOLO_BASE}/${asset}"
    done

    # Stage everything under /opt/ligolo-ng
    $SUDO mkdir -p /opt/ligolo-ng/agents/linux /opt/ligolo-ng/agents/windows

    # Linux proxy → /opt/ligolo-ng/proxy + symlink onto PATH
    tar -xzf "$LINUX_PROXY"
    $SUDO install -m 755 proxy /opt/ligolo-ng/proxy
    $SUDO ln -sf /opt/ligolo-ng/proxy /usr/local/bin/ligolo-proxy

    # Linux agent → /opt/ligolo-ng/agents/linux/agent
    rm -f agent
    tar -xzf "$LINUX_AGENT"
    $SUDO install -m 755 agent /opt/ligolo-ng/agents/linux/agent

    # Windows agent → /opt/ligolo-ng/agents/windows/agent.exe
    unzip -o "$WIN_AGENT" >/dev/null
    $SUDO install -m 755 agent.exe /opt/ligolo-ng/agents/windows/agent.exe

    cd "$SCRIPT_DIR"

    echo "    Installed:"
    echo "      Proxy:         /opt/ligolo-ng/proxy  (run as 'ligolo-proxy')"
    echo "      Linux agent:   /opt/ligolo-ng/agents/linux/agent"
    echo "      Windows agent: /opt/ligolo-ng/agents/windows/agent.exe"
fi

# ---- update-toolkit (update script + systemd timer) -------------------------
# Manages updates for tools that don't come from apt:
#   - CyberChef  : docker pull latest, recreate container if image changed
#   - HackTricks : git pull both repos, docker restart only if new commits landed
#
# Installed at /usr/local/bin/update-toolkit (run manually: sudo update-toolkit)
# Systemd timer runs it weekly and persists the last-run time across reboots.

log "Installing update-toolkit script and systemd timer..."

$SUDO tee /usr/local/bin/update-toolkit > /dev/null << 'UPDATE_SCRIPT'
#!/bin/bash
# update-toolkit — update all non-apt tools
# Run manually: sudo update-toolkit
# Run automatically: weekly systemd timer (update-toolkit.timer)
#
# Tools managed:
#   apt upgrade  : handles gedit, sublime, feroxbuster, netexec, sstimap,
#                  chisel, golang, docker, krb5, ntpdate, ruby, seclists, etc.
#   THIS SCRIPT  : everything else (see sections below)

set -euo pipefail

log()  { printf '\n[*] %s\n' "$*"; }
ok()   { printf '    [ok]      %s\n' "$*"; }
skip() { printf '    [skip]    %s\n' "$*"; }
upd()  { printf '    [update]  %s\n' "$*"; }
warn() { printf '\n[!] %s\n' "$*" >&2; }

# ---- Config / state ---------------------------------------------------------
CONFIG_FILE="/opt/.toolkit-config"
VERSIONS_FILE="/opt/.toolkit-versions"

if [ ! -f "$CONFIG_FILE" ]; then
    warn "$CONFIG_FILE not found — run KaliSetUpforOSCP.sh first."; exit 1
fi
# shellcheck disable=SC1090
source "$CONFIG_FILE"

TOOLKIT_PATH="${TOOLKIT_PATH:-$HOME/Toolkit}"
WIN_AD="$TOOLKIT_PATH/Windows/AD"
WIN_EXES="$TOOLKIT_PATH/Windows/EXEs"
WIN_ROOT="$TOOLKIT_PATH/Windows"
LIN_TOOLS="$TOOLKIT_PATH/LinuxTools"

touch "$VERSIONS_FILE"

# ---- Helpers ----------------------------------------------------------------
gh_latest_tag() {
    curl -sLI -o /dev/null -w '%{url_effective}' \
        "https://github.com/$1/releases/latest" \
        | sed -E 's|.*/tag/||; s|/$||'
}

get_ver() { grep "^${1}=" "$VERSIONS_FILE" 2>/dev/null | cut -d= -f2 || echo "none"; }
set_ver() {
    if grep -q "^${1}=" "$VERSIONS_FILE" 2>/dev/null; then
        sed -i "s|^${1}=.*|${1}=${2}|" "$VERSIONS_FILE"
    else
        echo "${1}=${2}" >> "$VERSIONS_FILE"
    fi
}

# Returns 0 (update needed, LATEST_TAG+LATEST_VER set) or 1 (already current)
needs_update() {
    local key="$1" repo="$2"
    LATEST_TAG=$(gh_latest_tag "$repo")
    LATEST_VER="${LATEST_TAG#v}"
    local stored; stored=$(get_ver "$key")
    if [ "$LATEST_TAG" = "$stored" ]; then
        skip "$key $LATEST_TAG"; return 1
    fi
    upd "$key: $stored → $LATEST_TAG"; return 0
}

# Always download — for raw GitHub master-branch files (no versioning)
force_fetch() {
    local url="$1" dest="$2"
    mkdir -p "$(dirname "$dest")"
    if wget -q -O "${dest}.tmp" "$url"; then
        mv "${dest}.tmp" "$dest"
        ok "$(basename "$dest")"
    else
        rm -f "${dest}.tmp"
        warn "FAIL: $(basename "$dest")  ($url)"
    fi
}

# ---- 1. pipx tools ----------------------------------------------------------
log "Upgrading pipx tools..."
# upgrade-all handles PyPI-sourced packages (ldapsearchad, ldeep, bloodyAD)
pipx upgrade-all --quiet 2>/dev/null || true
# Git-sourced packages (wenum, gopherus3, pywhisker) need reinstall to pick up new commits
for pkg in wenum gopherus3 pywhisker; do
    pipx reinstall "$pkg" --quiet 2>/dev/null \
        && ok "$pkg (git reinstall)" \
        || warn "$pkg reinstall failed"
done

# ---- 2. Python system libraries ---------------------------------------------
log "Upgrading Python system libraries..."
pip install --break-system-packages --upgrade --quiet \
    python-ldap 'pyasn1>=0.4.5' 'pyasn1-modules>=0.2.5' \
    pylnk3 ldap3 pycryptodome gssapi \
    && ok "pip libraries"

# ---- 3. /opt git clones (XSStrike, XXEinjector, joomla-bruteforce, targetedKerberoast) ---------
log "Updating /opt git clones..."
for repo in XSStrike XXEinjector joomla-bruteforce targetedKerberoast; do
    if [ -d "/opt/$repo" ]; then
        OUT=$(git -C "/opt/$repo" pull --ff-only --quiet 2>&1)
        echo "$OUT" | grep -q "Already up to date" && skip "$repo" || ok "$repo pulled"
    else
        warn "/opt/$repo not found — run KaliSetUpforOSCP.sh"
    fi
done
# Re-run XSStrike deps in case requirements.txt changed
[ -f /opt/XSStrike/requirements.txt ] && \
    pip install --break-system-packages --quiet -r /opt/XSStrike/requirements.txt
# Re-apply the 'rb+' -> 'rb' wordlist-mode patch in case upstream pull overwrote it
[ -f /opt/joomla-bruteforce/joomla-brute.py ] && \
    sed -i "s/'rb+'/'rb'/" /opt/joomla-bruteforce/joomla-brute.py 2>/dev/null

# ---- 4. GitHub release assets (version-checked) ----------------------------
log "Checking GitHub release assets..."

# RustScan
if needs_update "rustscan" "bee-san/RustScan"; then
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' RETURN
    ARCH=$(dpkg --print-architecture)
    wget -q -O "$TMP/rustscan.deb.zip" \
        "https://github.com/bee-san/RustScan/releases/latest/download/rustscan.deb.zip"
    unzip -o "$TMP/rustscan.deb.zip" -d "$TMP/" >/dev/null
    DEB=$(find "$TMP" -name "rustscan_*_${ARCH}.deb" -print -quit)
    [ -z "$DEB" ] && DEB=$(find "$TMP" -name "rustscan_*.deb" -print -quit)
    if [ -n "$DEB" ]; then
        dpkg -i "$DEB" >/dev/null 2>&1 || apt-get install -f -y >/dev/null
        set_ver "rustscan" "$LATEST_TAG"
        ok "RustScan $LATEST_TAG"
    fi
    trap - RETURN; rm -rf "$TMP"
fi

# Obsidian
if needs_update "obsidian" "obsidianmd/obsidian-releases"; then
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' RETURN
    OBS_DEB="obsidian_${LATEST_VER}_amd64.deb"
    wget -q -O "$TMP/${OBS_DEB}" \
        "https://github.com/obsidianmd/obsidian-releases/releases/download/${LATEST_TAG}/${OBS_DEB}"
    if [ -f "$TMP/${OBS_DEB}" ]; then
        dpkg -i "$TMP/${OBS_DEB}" >/dev/null 2>&1 || apt-get install -f -y >/dev/null
        set_ver "obsidian" "$LATEST_TAG"
        ok "Obsidian $LATEST_TAG"
    else
        warn "Obsidian download failed"
    fi
    trap - RETURN; rm -rf "$TMP"
fi

# Ligolo-ng
if needs_update "ligolo-ng" "nicocha30/ligolo-ng"; then
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' RETURN
    BASE="https://github.com/nicocha30/ligolo-ng/releases/download/${LATEST_TAG}"
    wget -q -O "$TMP/proxy.tar.gz"       "${BASE}/ligolo-ng_proxy_${LATEST_VER}_linux_amd64.tar.gz"
    wget -q -O "$TMP/agent_linux.tar.gz" "${BASE}/ligolo-ng_agent_${LATEST_VER}_linux_amd64.tar.gz"
    wget -q -O "$TMP/agent_win.zip"      "${BASE}/ligolo-ng_agent_${LATEST_VER}_windows_amd64.zip"
    cd "$TMP"
    tar -xzf proxy.tar.gz       && install -m 755 proxy     /opt/ligolo-ng/proxy
    rm -f agent
    tar -xzf agent_linux.tar.gz && install -m 755 agent     /opt/ligolo-ng/agents/linux/agent
    unzip -o agent_win.zip >/dev/null
    install -m 755 agent.exe /opt/ligolo-ng/agents/windows/agent.exe
    cp /opt/ligolo-ng/agents/windows/agent.exe "$WIN_AD/agent.exe"   2>/dev/null || true
    cp /opt/ligolo-ng/agents/windows/agent.exe "$WIN_EXES/agent.exe" 2>/dev/null || true
    cp /opt/ligolo-ng/proxy                    "$WIN_AD/proxy"        2>/dev/null || true
    cd - >/dev/null
    trap - RETURN; rm -rf "$TMP"
    set_ver "ligolo-ng" "$LATEST_TAG"
    ok "Ligolo-ng $LATEST_TAG"
fi

# peass-ng (winpeas + linpeas)
if needs_update "peass-ng" "peass-ng/PEASS-ng"; then
    BASE="https://github.com/peass-ng/PEASS-ng/releases/download/${LATEST_TAG}"
    force_fetch "$BASE/winPEASx64.exe" "$WIN_ROOT/winPEASx64.exe"
    force_fetch "$BASE/linpeas.sh"     "$LIN_TOOLS/linpeas.sh"
    chmod +x "$LIN_TOOLS/linpeas.sh" 2>/dev/null || true
    set_ver "peass-ng" "$LATEST_TAG"
fi

# kerbrute
if needs_update "kerbrute" "ropnop/kerbrute"; then
    BASE="https://github.com/ropnop/kerbrute/releases/download/${LATEST_TAG}"
    force_fetch "$BASE/kerbrute_linux_amd64"       "$WIN_AD/kerbrute_linux_amd64"
    force_fetch "$BASE/kerbrute_darwin_amd64"      "$WIN_AD/kerbrute_darwin_amd64"
    force_fetch "$BASE/kerbrute_windows_amd64.exe" "$WIN_AD/kerbrute_windows_amd64.exe"
    chmod +x "$WIN_AD/kerbrute_linux_amd64" "$WIN_AD/kerbrute_darwin_amd64" 2>/dev/null || true
    cp "$WIN_AD/kerbrute_linux_amd64"        "$WIN_ROOT/kerbrute"     2>/dev/null || true
    cp "$WIN_AD/kerbrute_windows_amd64.exe"  "$WIN_ROOT/kerbrute.exe" 2>/dev/null || true
    set_ver "kerbrute" "$LATEST_TAG"
fi

# windapsearch Go binaries
if needs_update "windapsearch" "ropnop/go-windapsearch"; then
    BASE="https://github.com/ropnop/go-windapsearch/releases/download/${LATEST_TAG}"
    force_fetch "$BASE/windapsearch-linux-amd64"       "$WIN_AD/windapsearch-linux-amd64"
    force_fetch "$BASE/windapsearch-darwin-amd64"      "$WIN_AD/windapsearch-darwin-amd64"
    force_fetch "$BASE/windapsearch-windows-amd64.exe" "$WIN_AD/windapsearch-windows-amd64.exe"
    chmod +x "$WIN_AD/windapsearch-linux-amd64" "$WIN_AD/windapsearch-darwin-amd64" 2>/dev/null || true
    set_ver "windapsearch" "$LATEST_TAG"
fi

# SharpHound — resolve actual zip URL via GitHub API (filename changes between releases)
if needs_update "sharphound" "SpecterOps/SharpHound"; then
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' RETURN
    SH_URL=$(curl -sL "https://api.github.com/repos/SpecterOps/SharpHound/releases/latest" \
        | grep '"browser_download_url"' \
        | grep '\.zip"' \
        | grep -vi "source" \
        | head -1 \
        | cut -d'"' -f4)
    if [ -n "$SH_URL" ]; then
        wget -q -O "$TMP/sh.zip" "$SH_URL"
        mkdir -p "$TMP/sh_inner"
        unzip -o "$TMP/sh.zip" -d "$TMP/sh_inner/" >/dev/null 2>&1
        find "$TMP/sh_inner" -name "SharpHound.exe" -exec cp {} "$WIN_AD/" \; 2>/dev/null
        find "$TMP/sh_inner" -name "SharpHound.ps1" -exec cp {} "$WIN_AD/" \; 2>/dev/null
        cp "$WIN_AD/SharpHound.exe" "$WIN_ROOT/SharpHound.exe" 2>/dev/null || true
        cp "$WIN_AD/SharpHound.ps1" "$WIN_ROOT/SharpHound.ps1" 2>/dev/null || true
        set_ver "sharphound" "$LATEST_TAG"
        ok "SharpHound $LATEST_TAG"
    else
        warn "SharpHound: could not resolve asset URL from GitHub API"
    fi
    trap - RETURN; rm -rf "$TMP"
fi

# Snaffler
if needs_update "snaffler" "SnaffCon/Snaffler"; then
    force_fetch \
        "https://github.com/SnaffCon/Snaffler/releases/download/${LATEST_TAG}/Snaffler.exe" \
        "$WIN_AD/Snaffler.exe"
    set_ver "snaffler" "$LATEST_TAG"
fi

# mimikatz
if needs_update "mimikatz" "gentilkiwi/mimikatz"; then
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' RETURN
    wget -q -O "$TMP/mimi.zip" \
        "https://github.com/gentilkiwi/mimikatz/releases/download/${LATEST_TAG}/mimikatz_trunk.zip"
    unzip -o -j "$TMP/mimi.zip" "x64/mimikatz.exe" -d "$WIN_AD/" >/dev/null 2>&1
    trap - RETURN; rm -rf "$TMP"
    set_ver "mimikatz" "$LATEST_TAG"
fi

# pspy64
if needs_update "pspy" "DominicBreuker/pspy"; then
    force_fetch \
        "https://github.com/DominicBreuker/pspy/releases/download/${LATEST_TAG}/pspy64" \
        "$WIN_ROOT/pspy64"
    chmod +x "$WIN_ROOT/pspy64" 2>/dev/null || true
    set_ver "pspy" "$LATEST_TAG"
fi

# GodPotato
if needs_update "godpotato" "BeichenDream/GodPotato"; then
    for net in NET2 NET35 NET4; do
        force_fetch \
            "https://github.com/BeichenDream/GodPotato/releases/download/${LATEST_TAG}/GodPotato-${net}.exe" \
            "$WIN_EXES/GodPotato/GodPotato-${net}.exe"
    done
    set_ver "godpotato" "$LATEST_TAG"
fi

# PrintSpoofer
if needs_update "printspoofer" "itm4n/PrintSpoofer"; then
    BASE="https://github.com/itm4n/PrintSpoofer/releases/download/${LATEST_TAG}"
    force_fetch "$BASE/PrintSpoofer64.exe" "$WIN_EXES/PrintSpoofer64.exe"
    force_fetch "$BASE/PrintSpoofer32.exe" "$WIN_EXES/printspoofer32.exe"
    set_ver "printspoofer" "$LATEST_TAG"
fi

# JuicyPotato
if needs_update "juicypotato" "ohpe/juicy-potato"; then
    force_fetch \
        "https://github.com/ohpe/juicy-potato/releases/download/${LATEST_TAG}/JuicyPotato.exe" \
        "$WIN_EXES/JuicyPotato.exe"
    set_ver "juicypotato" "$LATEST_TAG"
fi

# aquatone
if needs_update "aquatone" "michenriksen/aquatone"; then
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' RETURN
    wget -q -O "$TMP/aq.zip" \
        "https://github.com/michenriksen/aquatone/releases/download/${LATEST_TAG}/aquatone_linux_amd64_${LATEST_VER}.zip"
    unzip -o -j "$TMP/aq.zip" "aquatone" -d "$WIN_AD/" >/dev/null 2>&1
    chmod +x "$WIN_AD/aquatone" 2>/dev/null || true
    ln -sf "$WIN_AD/aquatone" /usr/local/bin/aquatone
    trap - RETURN; rm -rf "$TMP"
    set_ver "aquatone" "$LATEST_TAG"
fi

# azurehound
if needs_update "azurehound" "SpecterOps/AzureHound"; then
    TMP=$(mktemp -d); trap 'rm -rf "$TMP"' RETURN
    wget -q -O "$TMP/az.zip" \
        "https://github.com/SpecterOps/AzureHound/releases/download/${LATEST_TAG}/AzureHound_${LATEST_TAG}_linux_amd64.zip"
    unzip -o -j "$TMP/az.zip" "azurehound" -d "$WIN_AD/" >/dev/null 2>&1
    chmod +x "$WIN_AD/azurehound" 2>/dev/null || true
    trap - RETURN; rm -rf "$TMP"
    set_ver "azurehound" "$LATEST_TAG"
fi

# KvcForensic — release tag is the literal string "latest" (no version to diff)
# Always re-download; 7z extract overwrites in place.
log "Refreshing KvcForensic (Linux)..."
TMP=$(mktemp -d)
if wget -q -O "$TMP/KvcForensic_Linux.7z" \
    "https://github.com/wesmar/KvcForensic/releases/download/latest/KvcForensic_Linux.7z"; then
    7z x -y -p"github.com" "$TMP/KvcForensic_Linux.7z" -o"$LIN_TOOLS/KvcForensic" >/dev/null 2>&1 \
        && chmod +x "$LIN_TOOLS/KvcForensic/KvcForensic" \
                    "$LIN_TOOLS/KvcForensic/KvcForensic_static" 2>/dev/null \
        && ok "KvcForensic refreshed" \
        || warn "KvcForensic extract failed"
fi
rm -rf "$TMP"

# ---- 5. Raw GitHub files (always re-fetch — tracks master/main branch) ------
log "Refreshing raw GitHub files..."

# PowerShell scripts (PowerSploit / Empire / standalone repos)
PS_BASE="https://raw.githubusercontent.com/PowerShellMafia/PowerSploit/master"
force_fetch "$PS_BASE/Recon/PowerView.ps1"  "$WIN_AD/PowerView.ps1"
force_fetch "$PS_BASE/Privesc/PowerUp.ps1"  "$WIN_AD/PowerUp.ps1"
cp "$WIN_AD/PowerUp.ps1" "$WIN_EXES/PowerUp.ps1" 2>/dev/null || true

force_fetch "https://raw.githubusercontent.com/EmpireProject/Empire/master/data/module_source/credentials/Invoke-Kerberoast.ps1" "$WIN_AD/Invoke-Kerberoast.ps1"
force_fetch "https://raw.githubusercontent.com/61106960/adPEAS/main/adPEAS.ps1"                              "$WIN_AD/adPEAS.ps1"
force_fetch "https://raw.githubusercontent.com/dafthack/DomainPasswordSpray/master/DomainPasswordSpray.ps1" "$WIN_AD/DomainPasswordSpray.ps1"
force_fetch "https://raw.githubusercontent.com/Kevin-Robertson/Powermad/master/Powermad.ps1"                "$WIN_AD/Powermad.ps1"
force_fetch "https://raw.githubusercontent.com/NetSPI/PowerUpSQL/master/PowerUpSQL.ps1"                     "$WIN_AD/PowerUpSQL.ps1"
force_fetch "https://raw.githubusercontent.com/antonioCoco/RunasCs/master/Invoke-RunasCs.ps1"               "$WIN_AD/Invoke-RunasCs.ps1"
force_fetch "https://raw.githubusercontent.com/ropnop/windapsearch/master/windapsearch.py"                  "$WIN_AD/windapsearch.py"
chmod +x "$WIN_AD/windapsearch.py" 2>/dev/null || true

# SharpCollection — raw master branch, always latest Flangvik build
SC="https://raw.githubusercontent.com/Flangvik/SharpCollection/master/NetFramework_4.7_x64"
for tool in Rubeus.exe Certify.exe SharpUp.exe SharpGPOAbuse.exe \
            SharpSCCM.exe SharpShares.exe KrbRelayUp.exe GMSAPasswordReader.exe; do
    force_fetch "$SC/$tool" "$WIN_AD/$tool"
done

# SpoolSample (jakobfriedl precompiled — master branch)
force_fetch \
    "https://github.com/jakobfriedl/precompiled-binaries/raw/main/LateralMovement/SpoolSample.exe" \
    "$WIN_AD/SpoolSample.exe"

# Linux enum scripts
force_fetch "https://raw.githubusercontent.com/diego-treitos/linux-smart-enumeration/master/lse.sh"       "$LIN_TOOLS/lse.sh"
force_fetch "https://raw.githubusercontent.com/pentestmonkey/unix-privesc-check/1_x/unix-privesc-check"  "$LIN_TOOLS/unix-privesc-check"
force_fetch "https://raw.githubusercontent.com/xct/hashgrab/main/hashgrab.py"                             "$LIN_TOOLS/hashgrab.py"
chmod +x "$LIN_TOOLS/lse.sh" "$LIN_TOOLS/unix-privesc-check" "$LIN_TOOLS/hashgrab.py" 2>/dev/null || true

if [ -f /opt/.toolkit-airgapped ]; then

# ---- 6. CyberChef (docker pull, restart only if new image) ------------------
log "Checking CyberChef..."
PULL_OUT=$(docker pull ghcr.io/gchq/cyberchef:latest 2>&1)
if echo "$PULL_OUT" | grep -q "Downloaded newer image"; then
    # New image — recreate container so it uses the updated image
    docker rm -f cyberchef 2>/dev/null || true
    docker run -d \
        --name cyberchef \
        --restart unless-stopped \
        -p 3339:8080 \
        ghcr.io/gchq/cyberchef:latest \
        && ok "CyberChef updated to latest image" \
        || warn "CyberChef container restart failed"
elif echo "$PULL_OUT" | grep -q "Image is up to date"; then
    ok "CyberChef is current"
else
    warn "CyberChef pull unexpected output: $PULL_OUT"
fi

# ---- 7. HackTricks (git pull + Docker restart if changed) -------------------
log "Updating HackTricks..."

update_hacktricks() {
    local repo="$1" container="$2" port="$3"
    if [ ! -d "$repo" ]; then
        warn "$repo not found — run KaliSetUpforOSCP.sh first"; return
    fi
    PULL=$(git -C "$repo" pull --ff-only 2>&1)
    if echo "$PULL" | grep -q "Already up to date"; then
        ok "$repo is current"
    else
        ok "$repo updated"
        if docker inspect "$container" >/dev/null 2>&1; then
            docker restart "$container" >/dev/null \
                && ok "$container restarted (http://localhost:${port})" \
                || warn "Failed to restart $container"
        else
            warn "$container container not found — run KaliSetUpforOSCP.sh to create it"
        fi
    fi
}

update_hacktricks /opt/hacktricks       hacktricks       3337
update_hacktricks /opt/hacktricks-cloud hacktricks-cloud 3338

else
    skip "CyberChef / HackTricks (not air-gapped — /opt/.toolkit-airgapped absent)"
fi

log "update-toolkit complete."
UPDATE_SCRIPT

$SUDO chmod +x /usr/local/bin/update-toolkit

# Systemd service unit
$SUDO tee /etc/systemd/system/update-toolkit.service > /dev/null << 'SERVICE'
[Unit]
Description=Update CyberChef and HackTricks
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/update-toolkit
StandardOutput=journal
StandardError=journal
# Don't fail the timer if a transient network error occurs
SuccessExitStatus=0 1
SERVICE

# Systemd timer unit — runs weekly, Persistent=true means it catches up if the
# machine was off when the timer was due (e.g. VM not running on Sunday night)
$SUDO tee /etc/systemd/system/update-toolkit.timer > /dev/null << 'TIMER'
[Unit]
Description=Weekly update for CyberChef and HackTricks

[Timer]
OnCalendar=weekly
Persistent=true
RandomizedDelaySec=1h

[Install]
WantedBy=timers.target
TIMER

# Enable and start the timer
$SUDO systemctl daemon-reload
$SUDO systemctl enable --now update-toolkit.timer 2>/dev/null \
    && log "update-toolkit timer enabled (weekly, persistent)" \
    || warn "Could not enable systemd timer (non-systemd env?)"

if [ "$AIRGAPPED" = true ]; then

# ---- CyberChef (Docker, pre-built image) ------------------------------------
# Uses the official GHCR image — no build step needed.
# Persistent via --restart unless-stopped (same pattern as HackTricks).
# http://localhost:3339
log "Installing CyberChef (Docker)..."
$SUDO docker pull ghcr.io/gchq/cyberchef:latest \
    || warn "CyberChef image pull failed"

if ! $SUDO docker inspect cyberchef >/dev/null 2>&1; then
    $SUDO docker run -d \
        --name cyberchef \
        --restart unless-stopped \
        -p 3339:8080 \
        ghcr.io/gchq/cyberchef:latest \
        && log "CyberChef running → http://localhost:3339" \
        || warn "Failed to start CyberChef container"
else
    echo "    [skip] CyberChef container already exists"
fi

# ---- Firefox bookmarks (enterprise policy) ----------------------------------
# Uses Firefox's built-in policy engine — no profile hacking needed.
# Bookmarks appear in the toolbar on next Firefox launch.
# Both policy paths are written for compatibility across Kali/Debian variants.
log "Adding Firefox bookmarks (HackTricks + CyberChef)..."

FF_POLICY='{
  "policies": {
    "Bookmarks": [
      {
        "Title": "HackTricks",
        "URL": "http://localhost:3337",
        "Placement": "toolbar"
      },
      {
        "Title": "HackTricks Cloud",
        "URL": "http://localhost:3338",
        "Placement": "toolbar"
      },
      {
        "Title": "CyberChef",
        "URL": "http://localhost:3339",
        "Placement": "toolbar"
      }
    ]
  }
}'

# Primary path: firefox-esr install dir (works on all Linux)
for FF_DIR in /usr/lib/firefox-esr /usr/lib/firefox; do
    if [ -d "$FF_DIR" ]; then
        $SUDO mkdir -p "$FF_DIR/distribution"
        echo "$FF_POLICY" | $SUDO tee "$FF_DIR/distribution/policies.json" > /dev/null \
            && echo "    [ok] $FF_DIR/distribution/policies.json"
    fi
done

# Fallback path: /etc/firefox/policies (supported since Firefox 78)
$SUDO mkdir -p /etc/firefox/policies
echo "$FF_POLICY" | $SUDO tee /etc/firefox/policies/policies.json > /dev/null \
    && echo "    [ok] /etc/firefox/policies/policies.json"
#
# Ports:
#   http://localhost:3337 — HackTricks (main)
#   http://localhost:3338 — HackTricks Cloud
#
# Re-running this script:
#   - git pull on both repos (picks up new content)
#   - docker restart on both containers (reloads updated volume content)
#
HT_IMAGE="ghcr.io/hacktricks-wiki/hacktricks-cloud/translator-image"

log "Setting up HackTricks (full build, persistent)..."

# Clone / update content repos
if [ ! -d /opt/hacktricks ]; then
    $SUDO git clone https://github.com/HackTricks-wiki/hacktricks /opt/hacktricks \
        || warn "HackTricks clone failed"
else
    $SUDO git -C /opt/hacktricks pull --ff-only >/dev/null 2>&1 \
        && echo "    [updated] /opt/hacktricks" \
        || warn "/opt/hacktricks pull failed (continuing)"
fi

if [ ! -d /opt/hacktricks-cloud ]; then
    $SUDO git clone https://github.com/HackTricks-wiki/hacktricks-cloud /opt/hacktricks-cloud \
        || warn "HackTricks Cloud clone failed"
else
    $SUDO git -C /opt/hacktricks-cloud pull --ff-only >/dev/null 2>&1 \
        && echo "    [updated] /opt/hacktricks-cloud" \
        || warn "/opt/hacktricks-cloud pull failed (continuing)"
fi

# Pull the Docker image once (translator-image includes mdbook + preprocessors)
log "Pulling HackTricks Docker image (first run takes a few minutes)..."
$SUDO docker pull "$HT_IMAGE" || warn "Docker image pull failed — containers may not start"

# De-duplicate SUMMARY.md entries — upstream occasionally ships a duplicate
# file reference which makes mdbook panic (exit 101) and the container
# restart-loops. This drops any line linking to a .md path already linked
# earlier in the file, leaving all other lines (headers, blanks) untouched.
# Uses portable awk (no gawk extensions) so it runs on mawk (Kali default).
dedup_summary() {
    local dir="$1" summary="$1/src/SUMMARY.md"
    [ -f "$summary" ] || return
    local before after
    before=$(wc -l < "$summary")
    $SUDO awk '
        {
            line = $0
            # Extract text between the last "(" and the following ")"
            key = ""
            if (index(line, ".md)") > 0) {
                n = split(line, parts, "(")
                cand = parts[n]                    # text after last (
                sub(/\).*/, "", cand)              # strip from ) onward
                if (cand ~ /\.md$/) key = cand
            }
            if (key != "") {
                if (key in seen) next
                seen[key] = 1
            }
            print
        }
    ' "$summary" > /tmp/SUMMARY.dedup 2>/dev/null \
        && $SUDO cp /tmp/SUMMARY.dedup "$summary" && rm -f /tmp/SUMMARY.dedup
    after=$(wc -l < "$summary")
    [ "$before" != "$after" ] && echo "    [fixed] removed $((before-after)) duplicate entry(s) from $(basename "$dir")/SUMMARY.md"
    # Keep the container's git from reverting our edit
    $SUDO git -C "$dir" update-index --assume-unchanged src/SUMMARY.md 2>/dev/null || true
}
dedup_summary /opt/hacktricks
dedup_summary /opt/hacktricks-cloud

# Helper: launch or restart a HackTricks container
# Usage: hacktricks_container <name> <host_port> <volume_path>
# Command mirrors the official docs exactly, with --restart unless-stopped
# instead of --rm for persistence.
hacktricks_container() {
    local name="$1" port="$2" vol="$3"
    if $SUDO docker inspect "$name" >/dev/null 2>&1; then
        # Container exists — restart so it picks up updated volume content
        $SUDO docker restart "$name" >/dev/null \
            && echo "    [restarted] $name at http://localhost:${port}" \
            || warn "  Failed to restart $name"
    else
        $SUDO docker run -d \
            --name "$name" \
            --restart unless-stopped \
            --platform linux/amd64 \
            -p "${port}:3000" \
            -v "${vol}:/app" \
            "$HT_IMAGE" \
            bash -c "cd /app \
                && git config --global --add safe.directory /app \
                && MDBOOK_PREPROCESSOR__HACKTRICKS__ENV=dev mdbook serve --hostname 0.0.0.0" \
            && echo "    [started]  $name at http://localhost:${port} (building — allow ~5 min)" \
            || warn "  Failed to start $name"
    fi
}

hacktricks_container hacktricks       3337 /opt/hacktricks
hacktricks_container hacktricks-cloud 3338 /opt/hacktricks-cloud

else
    log "Not air-gapped — skipping CyberChef, HackTricks and their Firefox bookmarks."
fi

# ---- Toolkit (Windows + Linux pentest tools) --------------------------------
# Stages binaries/scripts under ~/Toolkit so they're ready to serve to targets
# (HTTP server, SMB share, whatever). Idempotent: existing files are skipped.
# A failed download warns but doesn't abort the whole script.

TOOLKIT="$HOME/Toolkit"
WIN_ROOT="$TOOLKIT/Windows"
WIN_AD="$TOOLKIT/Windows/AD"
WIN_EXES="$TOOLKIT/Windows/EXEs"
LIN_TOOLS="$TOOLKIT/LinuxTools"

mkdir -p "$WIN_AD" "$WIN_EXES/GodPotato" "$WIN_EXES/Procmon" "$LIN_TOOLS"

# Write config so update-toolkit can find the toolkit path when run as root
$SUDO tee /opt/.toolkit-config > /dev/null << TKCFG
TOOLKIT_PATH=$TOOLKIT
TKCFG

# Relax strict mode for this section — individual download failures are OK
set +e

fetch() {
    # fetch <url> <dest> — skip if dest already exists
    local url="$1" dest="$2"
    if [ -e "$dest" ]; then
        printf '    [skip] %s\n' "${dest#$TOOLKIT/}"
        return 0
    fi
    mkdir -p "$(dirname "$dest")"
    if wget -q -O "$dest.tmp" "$url"; then
        mv "$dest.tmp" "$dest"
        printf '    [ok]   %s\n' "${dest#$TOOLKIT/}"
    else
        rm -f "$dest.tmp"
        printf '    [FAIL] %s  (%s)\n' "${dest#$TOOLKIT/}" "$url" >&2
    fi
}

log "Staging toolkit at $TOOLKIT ..."

# ---- PowerShell scripts (raw GitHub) ----------------------------------------
echo "  PowerShell scripts..."
PS_BASE="https://raw.githubusercontent.com/PowerShellMafia/PowerSploit/master"
fetch "$PS_BASE/Recon/PowerView.ps1"             "$WIN_AD/PowerView.ps1"
fetch "$PS_BASE/Privesc/PowerUp.ps1"             "$WIN_AD/PowerUp.ps1"
# Get-SPN.ps1 and Invoke-Kerberoast aren't standalone files in PowerSploit —
# they're functions inside PowerView.ps1. Empire still ships the standalone
# Invoke-Kerberoast.ps1, which is what most write-ups link to.
fetch "https://raw.githubusercontent.com/EmpireProject/Empire/master/data/module_source/credentials/Invoke-Kerberoast.ps1" "$WIN_AD/Invoke-Kerberoast.ps1"
fetch "https://raw.githubusercontent.com/61106960/adPEAS/main/adPEAS.ps1"                              "$WIN_AD/adPEAS.ps1"
fetch "https://raw.githubusercontent.com/dafthack/DomainPasswordSpray/master/DomainPasswordSpray.ps1"  "$WIN_AD/DomainPasswordSpray.ps1"
fetch "https://raw.githubusercontent.com/Kevin-Robertson/Powermad/master/Powermad.ps1"                 "$WIN_AD/Powermad.ps1"
fetch "https://raw.githubusercontent.com/NetSPI/PowerUpSQL/master/PowerUpSQL.ps1"                      "$WIN_AD/PowerUpSQL.ps1"

# ---- Pre-compiled .NET tools (Flangvik's SharpCollection) -------------------
echo "  SharpCollection (pre-compiled .NET)..."
SC="https://raw.githubusercontent.com/Flangvik/SharpCollection/master/NetFramework_4.7_x64"
# Ghostpack-CompiledBinaries is a defensive fallback for GhostPack-family tools
# (Rubeus, Certify, SharpUp, ...) in case Flangvik ever drops the build.
# Note: SeManageVolumeExploit.exe and SpoolSample.exe are NOT in either — they
# come from dedicated sources below.
GP="https://raw.githubusercontent.com/r3motecontrol/Ghostpack-CompiledBinaries/master"
for tool in Rubeus.exe Certify.exe SharpUp.exe SharpGPOAbuse.exe \
            SharpSCCM.exe SharpShares.exe \
            KrbRelayUp.exe GMSAPasswordReader.exe; do
    fetch "$SC/$tool" "$WIN_AD/$tool"
    # If SharpCollection didn't deliver a usable file, try Ghostpack as backup
    # (only for the GhostPack-family tools it actually carries).
    if [ ! -s "$WIN_AD/$tool" ]; then
        case "$tool" in
            Rubeus.exe|Certify.exe|SharpUp.exe|SharpDPAPI.exe|SharpDump.exe|SafetyKatz.exe|Seatbelt.exe)
                echo "    [fallback] trying Ghostpack-CompiledBinaries for $tool"
                fetch "$GP/$tool" "$WIN_AD/$tool"
                ;;
        esac
    fi
done

# ---- SpoolSample (not in SharpCollection — use jakobfriedl's prebuilds) -----
echo "  SpoolSample..."
fetch "https://github.com/jakobfriedl/precompiled-binaries/raw/main/LateralMovement/SpoolSample.exe" "$WIN_AD/SpoolSample.exe"

# ---- SeManageVolumeExploit (CsEnox's own release, tag 'public') -------------
echo "  SeManageVolumeExploit..."
fetch "https://github.com/CsEnox/SeManageVolumeExploit/releases/download/public/SeManageVolumeExploit.exe" "$WIN_AD/SeManageVolumeExploit.exe"

# ---- RunasCs ----------------------------------------------------------------
# Invoke-RunasCs.ps1 lives in the master branch, not in release assets.
echo "  RunasCs..."
fetch "https://raw.githubusercontent.com/antonioCoco/RunasCs/master/Invoke-RunasCs.ps1" "$WIN_AD/Invoke-RunasCs.ps1"

# ---- kerbrute (multi-platform) ----------------------------------------------
echo "  kerbrute..."
TAG=$(gh_latest_tag "ropnop/kerbrute")
if [ -n "$TAG" ]; then
    KB="https://github.com/ropnop/kerbrute/releases/download/${TAG}"
    fetch "$KB/kerbrute_linux_amd64"       "$WIN_AD/kerbrute_linux_amd64"
    fetch "$KB/kerbrute_darwin_amd64"      "$WIN_AD/kerbrute_darwin_amd64"
    fetch "$KB/kerbrute_windows_amd64.exe" "$WIN_AD/kerbrute_windows_amd64.exe"
    chmod +x "$WIN_AD/kerbrute_linux_amd64" "$WIN_AD/kerbrute_darwin_amd64" 2>/dev/null
fi

# ---- windapsearch (multi-platform + Python) ---------------------------------
echo "  windapsearch..."
TAG=$(gh_latest_tag "ropnop/go-windapsearch")
if [ -n "$TAG" ]; then
    WP="https://github.com/ropnop/go-windapsearch/releases/download/${TAG}"
    fetch "$WP/windapsearch-linux-amd64"       "$WIN_AD/windapsearch-linux-amd64"
    fetch "$WP/windapsearch-darwin-amd64"      "$WIN_AD/windapsearch-darwin-amd64"
    fetch "$WP/windapsearch-windows-amd64.exe" "$WIN_AD/windapsearch-windows-amd64.exe"
    chmod +x "$WIN_AD/windapsearch-linux-amd64" "$WIN_AD/windapsearch-darwin-amd64" 2>/dev/null
fi
# Original Python windapsearch (ropnop/windapsearch) — useful when Python is
# available but the static binary isn't the right fit. Deps installed above.
fetch "https://raw.githubusercontent.com/ropnop/windapsearch/master/windapsearch.py" "$WIN_AD/windapsearch.py"
chmod +x "$WIN_AD/windapsearch.py" 2>/dev/null

# ---- ldapsearch-ad (yaap7) --------------------------------------------------
# Similar to windapsearch but supports NTLM hash auth (-H :NTLM) which is
# very handy in OSCP-style workflows when you have a hash but no cleartext pw.
# Installed via pipx — exposes 'ldapsearch-ad.py' globally on PATH.
echo "  ldapsearch-ad..."
if ! command -v ldapsearch-ad.py >/dev/null 2>&1; then
    pipx install ldapsearchad || warn "pipx install ldapsearchad failed"
fi

# ---- ldeep (franc-pentest) --------------------------------------------------
# In-depth LDAP enumeration — more thorough than windapsearch/ldapsearch-ad
# (auth policies, bitlocker keys, silos, delegations, SCCM, LAPS, etc.).
# Builds a native Kerberos extension (needs libkrb5-dev, installed above).
echo "  ldeep..."
if ! command -v ldeep >/dev/null 2>&1; then
    pipx install ldeep || warn "pipx install ldeep failed"
fi

# ---- bloodyAD (CravateRouge) ------------------------------------------------
# AD write-side privilege abuse — WriteOwner, WriteDACL, GenericAll, GenericWrite,
# AddSelf, shadow credentials, RBCD, DCsync, password change, gMSA read.
# Complements ldeep (which is read-only enumeration).
echo "  bloodyAD..."
if ! command -v bloodyAD >/dev/null 2>&1; then
    pipx install bloodyAD || warn "pipx install bloodyAD failed"
fi

# ---- wenum (WebFuzzForge fork of wfuzz) -------------------------------------
# Actively-maintained wfuzz fork. No PyPI release — installed from git.
# Exposes 'wenum' globally on PATH via pipx.
echo "  wenum..."
if ! command -v wenum >/dev/null 2>&1; then
    pipx install git+https://github.com/WebFuzzForge/wenum || warn "pipx install wenum failed"
fi

# ---- Gopherus (Esonhugh/Gopherus3 — Python 3 fork of tarunkant/Gopherus) ----
# The original tarunkant/Gopherus is unmaintained (Python 2, PR#18 open since
# 2022). Esonhugh/Gopherus3 is the active Python 3 refactor with argparse CLI
# and adds SMTP/expanded memcache modules. Exposes 'gopherus3' on PATH.
echo "  gopherus (Gopherus3)..."
if ! command -v gopherus3 >/dev/null 2>&1; then
    pipx install git+https://github.com/Esonhugh/Gopherus3.git || warn "pipx install Gopherus3 failed"
fi

# ---- droopescan (CMS scanner: Drupal, Silverstripe, WordPress, Joomla) ------
# PyPI package, not in Kali's apt repo. Exposes 'droopescan' on PATH.
# droopescan's dependency 'cement' (old release) imports the Python 2-era
# 'imp' module, removed in Python 3.12+ — breaks on Kali's current Python.
# Fix: pin cement to 2.10.14, which dropped that import.
echo "  droopescan..."
if ! command -v droopescan >/dev/null 2>&1; then
    pipx install droopescan || warn "pipx install droopescan failed"
fi
pipx inject droopescan "cement==2.10.14" setuptools --force >/dev/null 2>&1 \
    || warn "droopescan: cement pin failed (may not run on this Python version)"

# ---- pywhisker (Shadow Credentials attack: msDS-KeyCredentialLink) ----------
# Proper setup.py with a console_scripts entry point, so pipx handles its own
# deps (impacket, ldap3, ldapdomaindump, dsinternals, rich) in an isolated venv.
# Exposes 'pywhisker' on PATH.
echo "  pywhisker..."
if ! command -v pywhisker >/dev/null 2>&1; then
    pipx install git+https://github.com/ShutdownRepo/pywhisker || warn "pipx install pywhisker failed"
fi

# ---- XSStrike (XSS scanner) -------------------------------------------------
# Full repo (imports from core/, db/, plugins/ — not single-file). Not on PyPI,
# so pipx is unsuitable. Cloned to /opt/XSStrike with a wrapper on PATH.
echo "  XSStrike..."
if [ ! -d /opt/XSStrike ]; then
    $SUDO git clone --depth 1 https://github.com/s0md3v/XSStrike /opt/XSStrike \
        && $SUDO pip install --break-system-packages -r /opt/XSStrike/requirements.txt >/dev/null \
        || warn "  XSStrike clone/install failed"
else
    $SUDO git -C /opt/XSStrike pull --ff-only >/dev/null 2>&1 || true
fi
# /usr/local/bin/xsstrike wrapper — invokes python on the repo's entry point
if [ ! -f /usr/local/bin/xsstrike ]; then
    printf '#!/bin/bash\nexec python3 /opt/XSStrike/xsstrike.py "$@"\n' \
        | $SUDO tee /usr/local/bin/xsstrike >/dev/null
    $SUDO chmod +x /usr/local/bin/xsstrike
fi

# ---- XXEinjector (Ruby, XXE exploitation) -----------------------------------
# No maintained fork exists — every "fork" is a verbatim mirror of enjoiz's
# original (checked: micxu, MichaelWayneLIU, pekita1, CyberScions,
# The-Cracker-Technology). Kali doesn't package it. Single .rb file, needs
# only Ruby (installed above via apt).
echo "  XXEinjector..."
if [ ! -d /opt/XXEinjector ]; then
    $SUDO git clone --depth 1 https://github.com/enjoiz/XXEinjector /opt/XXEinjector \
        || warn "  XXEinjector clone failed"
else
    $SUDO git -C /opt/XXEinjector pull --ff-only >/dev/null 2>&1 || true
fi
# /usr/local/bin/xxeinjector wrapper
if [ ! -f /usr/local/bin/xxeinjector ]; then
    printf '#!/bin/bash\nexec ruby /opt/XXEinjector/XXEinjector.rb "$@"\n' \
        | $SUDO tee /usr/local/bin/xxeinjector >/dev/null
    $SUDO chmod +x /usr/local/bin/xxeinjector
fi

# ---- Joomla-Bruteforce (ajnik) -----------------------------------------------
# Joomla admin login brute force. Not on PyPI, no requirements.txt — needs
# requests + beautifulsoup4, installed directly. Single .py file.
echo "  Joomla-Bruteforce..."
if [ ! -d /opt/joomla-bruteforce ]; then
    $SUDO git clone --depth 1 https://github.com/ajnik/joomla-bruteforce /opt/joomla-bruteforce \
        && $SUDO pip install --break-system-packages requests beautifulsoup4 >/dev/null \
        || warn "  Joomla-Bruteforce clone/install failed"
else
    $SUDO git -C /opt/joomla-bruteforce pull --ff-only >/dev/null 2>&1 || true
fi
# Upstream bug: opens the wordlist 'rb+' (read+write) instead of 'rb' (read-only),
# so it fails on any wordlist the user can't write to (e.g. root-owned rockyou.txt).
$SUDO sed -i "s/'rb+'/'rb'/" /opt/joomla-bruteforce/joomla-brute.py 2>/dev/null
# /usr/local/bin/joomla-bruteforce wrapper
if [ ! -f /usr/local/bin/joomla-bruteforce ]; then
    printf '#!/bin/bash\nexec python3 /opt/joomla-bruteforce/joomla-brute.py "$@"\n' \
        | $SUDO tee /usr/local/bin/joomla-bruteforce >/dev/null
    $SUDO chmod +x /usr/local/bin/joomla-bruteforce
fi

# ---- targetedKerberoast (ShutdownRepo) ---------------------------------------
# Kerberoasts every user with an SPN it can authenticate as, without needing a
# domain account's TGT first (AS-REP-style asktgt + roast in one pass). Single
# .py file, no setup.py — deps: ldap3/pyasn1/pycryptodome (already pip-installed
# above), impacket (apt: python3-impacket), rich (pip, added above).
echo "  targetedKerberoast..."
if [ ! -d /opt/targetedKerberoast ]; then
    $SUDO git clone --depth 1 https://github.com/ShutdownRepo/targetedKerberoast /opt/targetedKerberoast \
        || warn "  targetedKerberoast clone failed"
else
    $SUDO git -C /opt/targetedKerberoast pull --ff-only >/dev/null 2>&1 || true
fi
# /usr/local/bin/targetedKerberoast wrapper
if [ -f /opt/targetedKerberoast/targetedKerberoast.py ] && [ ! -f /usr/local/bin/targetedKerberoast ]; then
    printf '#!/bin/bash\nexec python3 /opt/targetedKerberoast/targetedKerberoast.py "$@"\n' \
        | $SUDO tee /usr/local/bin/targetedKerberoast >/dev/null
    $SUDO chmod +x /usr/local/bin/targetedKerberoast
fi

# ---- BloodHound Legacy (frozen at v4.3.1, FOSS GUI) --------------------------
# BloodHound CE comes from apt (package 'bloodhound', installed above — it pulls
# in neo4j + postgresql). This is the classic standalone Electron GUI, which is
# what most OSCP/HTB walkthroughs and Bloodhound_Cyphers.md still assume. Final
# community release, frozen upstream — no newer tag will ever appear.
# Shares the same apt-installed Neo4j backend (bolt://localhost:7687) as CE;
# run only one of the two GUIs against it at a time.
echo "  BloodHound Legacy..."
if [ ! -d /opt/BloodHound-Legacy ]; then
    fetch "https://github.com/SpecterOps/BloodHound-Legacy/releases/download/v4.3.1/BloodHound-linux-x64.zip" \
        "$TOOLKIT/BloodHound-linux-x64.zip"
    if [ -f "$TOOLKIT/BloodHound-linux-x64.zip" ]; then
        $SUDO unzip -o -q "$TOOLKIT/BloodHound-linux-x64.zip" -d /opt/ >/dev/null 2>&1
        [ -d "/opt/BloodHound-linux-x64" ] && $SUDO mv /opt/BloodHound-linux-x64 /opt/BloodHound-Legacy
        rm -f "$TOOLKIT/BloodHound-linux-x64.zip"
    fi
fi
# /usr/local/bin/bloodhound-legacy wrapper
if [ -f /opt/BloodHound-Legacy/BloodHound ] && [ ! -f /usr/local/bin/bloodhound-legacy ]; then
    printf '#!/bin/bash\nexec /opt/BloodHound-Legacy/BloodHound --no-sandbox "$@"\n' \
        | $SUDO tee /usr/local/bin/bloodhound-legacy >/dev/null
    $SUDO chmod +x /usr/local/bin/bloodhound-legacy
fi

# SharpHound — resolve actual zip asset via GitHub API (filename changes between releases)
echo "  SharpHound..."
TAG=$(gh_latest_tag "SpecterOps/SharpHound")
if [ -n "$TAG" ]; then
    SH_URL=$(curl -sL "https://api.github.com/repos/SpecterOps/SharpHound/releases/latest" \
        | grep '"browser_download_url"' \
        | grep '\.zip"' \
        | grep -vi "source\|Source" \
        | head -1 \
        | cut -d'"' -f4)
    if [ -n "$SH_URL" ]; then
        fetch "$SH_URL" "$WIN_AD/SharpHound.zip"
        # Re-download if the existing zip is corrupt (e.g. a saved 404 page from an earlier run)
        if [ -f "$WIN_AD/SharpHound.zip" ] && ! unzip -t "$WIN_AD/SharpHound.zip" >/dev/null 2>&1; then
            warn "  SharpHound.zip is corrupt — re-downloading"
            rm -f "$WIN_AD/SharpHound.zip"
            wget -q -O "$WIN_AD/SharpHound.zip" "$SH_URL"
        fi
        if [ -f "$WIN_AD/SharpHound.zip" ] && [ ! -f "$WIN_AD/SharpHound.exe" ]; then
            SH_TMP=$(mktemp -d)
            if unzip -o "$WIN_AD/SharpHound.zip" -d "$SH_TMP/" >/dev/null 2>&1; then
                find "$SH_TMP" -name "SharpHound.exe" -exec cp {} "$WIN_AD/" \; 2>/dev/null
                find "$SH_TMP" -name "SharpHound.ps1" -exec cp {} "$WIN_AD/" \; 2>/dev/null
                [ -f "$WIN_AD/SharpHound.exe" ] \
                    && echo "    [ok]   Windows/AD/SharpHound.exe extracted" \
                    || warn "  SharpHound.exe not found inside zip"
            else
                warn "  SharpHound.zip could not be extracted"
            fi
            rm -rf "$SH_TMP"
        fi
    else
        warn "  SharpHound: could not resolve asset URL from GitHub API"
    fi
fi

# ---- Snaffler ---------------------------------------------------------------
echo "  Snaffler..."
TAG=$(gh_latest_tag "SnaffCon/Snaffler")
[ -n "$TAG" ] && fetch "https://github.com/SnaffCon/Snaffler/releases/download/${TAG}/Snaffler.exe" "$WIN_AD/Snaffler.exe"

# ---- mimikatz ---------------------------------------------------------------
echo "  mimikatz..."
TAG=$(gh_latest_tag "gentilkiwi/mimikatz")
if [ -n "$TAG" ]; then
    fetch "https://github.com/gentilkiwi/mimikatz/releases/download/${TAG}/mimikatz_trunk.zip" "$WIN_AD/mimikatz_trunk.zip"
    if [ -f "$WIN_AD/mimikatz_trunk.zip" ] && [ ! -f "$WIN_AD/mimikatz.exe" ]; then
        unzip -o -j "$WIN_AD/mimikatz_trunk.zip" "x64/mimikatz.exe" -d "$WIN_AD/" >/dev/null 2>&1
    fi
fi

# ---- KvcForensic (modern lsass.dmp parser, replaces pypykatz on 24H2+) ------
# Password-protected 7z archive (password: github.com). The KvcForensic.json
# offset templates MUST live next to the binary, so we extract to a subdir.
# Linux-only — parse dumps locally on Kali instead of spinning up Windows.
echo "  KvcForensic (Linux)..."
fetch "https://github.com/wesmar/KvcForensic/releases/download/latest/KvcForensic_Linux.7z" "$LIN_TOOLS/KvcForensic_Linux.7z"
if [ -f "$LIN_TOOLS/KvcForensic_Linux.7z" ] && [ ! -f "$LIN_TOOLS/KvcForensic/KvcForensic_static" ]; then
    mkdir -p "$LIN_TOOLS/KvcForensic"
    7z x -y -p"github.com" "$LIN_TOOLS/KvcForensic_Linux.7z" -o"$LIN_TOOLS/KvcForensic" >/dev/null 2>&1 \
        && chmod +x "$LIN_TOOLS/KvcForensic/KvcForensic" "$LIN_TOOLS/KvcForensic/KvcForensic_static" 2>/dev/null \
        || warn "  7z extract of KvcForensic_Linux.7z failed"
fi

# ---- Sysinternals (PsExec, Procdump, ADExplorer, Procmon) -------------------
echo "  Sysinternals..."
fetch "https://download.sysinternals.com/files/PSTools.zip"        "$WIN_AD/PSTools.zip"
fetch "https://download.sysinternals.com/files/Procdump.zip"       "$WIN_AD/Procdump.zip"
fetch "https://download.sysinternals.com/files/AdExplorer.zip"     "$WIN_AD/AdExplorer.zip"
fetch "https://download.sysinternals.com/files/ProcessMonitor.zip" "$WIN_EXES/Procmon/ProcessMonitor.zip"

[ -f "$WIN_AD/PSTools.zip"    ] && [ ! -f "$WIN_AD/PsExec64.exe"    ] && unzip -o -j "$WIN_AD/PSTools.zip" "PsExec64.exe" -d "$WIN_AD/" >/dev/null 2>&1
[ -f "$WIN_AD/Procdump.zip"   ] && [ ! -f "$WIN_AD/procdump64.exe"  ] && unzip -o -j "$WIN_AD/Procdump.zip" "procdump64.exe" -d "$WIN_AD/" >/dev/null 2>&1
[ -f "$WIN_AD/AdExplorer.zip" ] && [ ! -f "$WIN_AD/ADExplorer64.exe" ] && unzip -o -j "$WIN_AD/AdExplorer.zip" "ADExplorer64.exe" -d "$WIN_AD/" >/dev/null 2>&1
[ -f "$WIN_EXES/Procmon/ProcessMonitor.zip" ] && [ ! -f "$WIN_EXES/Procmon/Procmon64.exe" ] && unzip -o "$WIN_EXES/Procmon/ProcessMonitor.zip" -d "$WIN_EXES/Procmon/" >/dev/null 2>&1

# ---- aquatone ---------------------------------------------------------------
echo "  aquatone..."
TAG=$(gh_latest_tag "michenriksen/aquatone")
if [ -n "$TAG" ]; then
    fetch "https://github.com/michenriksen/aquatone/releases/download/${TAG}/aquatone_linux_amd64_${TAG#v}.zip" "$WIN_AD/aquatone.zip"
    if [ -f "$WIN_AD/aquatone.zip" ] && [ ! -f "$WIN_AD/aquatone" ]; then
        unzip -o -j "$WIN_AD/aquatone.zip" "aquatone" -d "$WIN_AD/" >/dev/null 2>&1
        chmod +x "$WIN_AD/aquatone" 2>/dev/null
    fi
    # Also put it on PATH so it's usable directly on Kali, not just staged for targets
    [ -f "$WIN_AD/aquatone" ] && $SUDO ln -sf "$WIN_AD/aquatone" /usr/local/bin/aquatone
fi

# ---- azurehound -------------------------------------------------------------
echo "  azurehound..."
TAG=$(gh_latest_tag "SpecterOps/AzureHound")
if [ -n "$TAG" ]; then
    # Asset filename: AzureHound_vX.Y.Z_linux_amd64.zip (capital A, underscores)
    fetch "https://github.com/SpecterOps/AzureHound/releases/download/${TAG}/AzureHound_${TAG}_linux_amd64.zip" "$WIN_AD/azurehound.zip"
    if [ -f "$WIN_AD/azurehound.zip" ] && [ ! -f "$WIN_AD/azurehound" ]; then
        unzip -o -j "$WIN_AD/azurehound.zip" "azurehound" -d "$WIN_AD/" >/dev/null 2>&1
        chmod +x "$WIN_AD/azurehound" 2>/dev/null
    fi
fi

# ---- netcat for Windows -----------------------------------------------------
echo "  netcat (windows)..."
fetch "https://raw.githubusercontent.com/int0x33/nc.exe/master/nc64.exe" "$WIN_AD/nc64.exe"
fetch "https://raw.githubusercontent.com/int0x33/nc.exe/master/nc.exe"   "$WIN_EXES/nc.exe"
cp -n "$WIN_AD/nc64.exe" "$WIN_EXES/nc64.exe" 2>/dev/null

# ---- Ligolo binaries (cp from earlier install) ------------------------------
echo "  ligolo agent/proxy (copy from /opt/ligolo-ng)..."
if [ -f /opt/ligolo-ng/agents/windows/agent.exe ]; then
    cp -n /opt/ligolo-ng/agents/windows/agent.exe "$WIN_AD/agent.exe"
    cp -n /opt/ligolo-ng/agents/windows/agent.exe "$WIN_EXES/agent.exe"
fi
[ -f /opt/ligolo-ng/proxy ] && cp -n /opt/ligolo-ng/proxy "$WIN_AD/proxy"

# ---- EXEs folder ------------------------------------------------------------
echo "  chisel (linux + windows from chisel-common-binaries)..."
# Kali's chisel-common-binaries package ships prebuilt linux+windows binaries
# in /usr/share/chisel-common-binaries/. Cleaner than chasing GitHub assets.
CHISEL_DIR="/usr/share/chisel-common-binaries"
if [ -d "$CHISEL_DIR" ]; then
    # Pick highest version present (handles multiple versions cleanly)
    LIN_BIN=$(ls "$CHISEL_DIR"/chisel_*_linux_amd64 2>/dev/null | sort -V | tail -n1)
    WIN_BIN=$(ls "$CHISEL_DIR"/chisel_*_windows_amd64.exe 2>/dev/null | sort -V | tail -n1)
    [ -n "$LIN_BIN" ] && [ ! -f "$WIN_EXES/chisel" ]        && cp "$LIN_BIN" "$WIN_EXES/chisel"        && chmod +x "$WIN_EXES/chisel"
    [ -n "$WIN_BIN" ] && [ ! -f "$WIN_EXES/chiselx64.exe" ] && cp "$WIN_BIN" "$WIN_EXES/chiselx64.exe"
    echo "    [ok]   chisel from $(basename "${LIN_BIN:-?}")"
else
    warn "  $CHISEL_DIR not found — is chisel-common-binaries installed?"
fi

echo "  GodPotato..."
TAG=$(gh_latest_tag "BeichenDream/GodPotato")
if [ -n "$TAG" ]; then
    for net in NET2 NET35 NET4; do
        fetch "https://github.com/BeichenDream/GodPotato/releases/download/${TAG}/GodPotato-${net}.exe" "$WIN_EXES/GodPotato/GodPotato-${net}.exe"
    done
fi

echo "  JuicyPotato..."
TAG=$(gh_latest_tag "ohpe/juicy-potato")
[ -n "$TAG" ] && fetch "https://github.com/ohpe/juicy-potato/releases/download/${TAG}/JuicyPotato.exe" "$WIN_EXES/JuicyPotato.exe"

echo "  PrintSpoofer..."
TAG=$(gh_latest_tag "itm4n/PrintSpoofer")
if [ -n "$TAG" ]; then
    fetch "https://github.com/itm4n/PrintSpoofer/releases/download/${TAG}/PrintSpoofer64.exe" "$WIN_EXES/PrintSpoofer64.exe"
    fetch "https://github.com/itm4n/PrintSpoofer/releases/download/${TAG}/PrintSpoofer32.exe" "$WIN_EXES/printspoofer32.exe"
fi

echo "  plink (PuTTY)..."
fetch "https://the.earth.li/~sgtatham/putty/latest/w64/plink.exe" "$WIN_EXES/plink.exe"

# Copy PowerUp.ps1 to EXEs too (it appears in both folders in your tree)
cp -n "$WIN_AD/PowerUp.ps1" "$WIN_EXES/PowerUp.ps1" 2>/dev/null

# ---- Windows top-level ------------------------------------------------------
echo "  pspy64..."
TAG=$(gh_latest_tag "DominicBreuker/pspy")
if [ -n "$TAG" ]; then
    fetch "https://github.com/DominicBreuker/pspy/releases/download/${TAG}/pspy64" "$WIN_ROOT/pspy64"
    chmod +x "$WIN_ROOT/pspy64" 2>/dev/null
fi

echo "  winPEAS / linPEAS..."
TAG=$(gh_latest_tag "peass-ng/PEASS-ng")
if [ -n "$TAG" ]; then
    PEASS_BASE="https://github.com/peass-ng/PEASS-ng/releases/download/${TAG}"
    fetch "$PEASS_BASE/winPEASx64.exe" "$WIN_ROOT/winPEASx64.exe"
    fetch "$PEASS_BASE/linpeas.sh"     "$LIN_TOOLS/linpeas.sh"
    chmod +x "$LIN_TOOLS/linpeas.sh" 2>/dev/null
fi

# Top-level duplicates (SharpHound, kerbrute) — cp from AD/
cp -n "$WIN_AD/SharpHound.exe"              "$WIN_ROOT/SharpHound.exe"  2>/dev/null
cp -n "$WIN_AD/SharpHound.ps1"              "$WIN_ROOT/SharpHound.ps1"  2>/dev/null
cp -n "$WIN_AD/kerbrute_linux_amd64"        "$WIN_ROOT/kerbrute"        2>/dev/null
cp -n "$WIN_AD/kerbrute_windows_amd64.exe"  "$WIN_ROOT/kerbrute.exe"    2>/dev/null

# ---- Linux tools ------------------------------------------------------------
echo "  lse, unix-privesc-check, hashgrab..."
fetch "https://raw.githubusercontent.com/diego-treitos/linux-smart-enumeration/master/lse.sh"          "$LIN_TOOLS/lse.sh"
fetch "https://raw.githubusercontent.com/pentestmonkey/unix-privesc-check/1_x/unix-privesc-check"       "$LIN_TOOLS/unix-privesc-check"
fetch "https://raw.githubusercontent.com/xct/hashgrab/main/hashgrab.py"                                "$LIN_TOOLS/hashgrab.py"
chmod +x "$LIN_TOOLS/lse.sh" "$LIN_TOOLS/unix-privesc-check" "$LIN_TOOLS/hashgrab.py" 2>/dev/null

# chisel (linux binary, same as Windows/EXEs/chisel)
cp -n "$WIN_EXES/chisel" "$LIN_TOOLS/chisel" 2>/dev/null

# nc (system binary)
if command -v nc >/dev/null && [ ! -f "$LIN_TOOLS/nc" ]; then
    cp "$(command -v nc)" "$LIN_TOOLS/nc"
fi

# Items with no canonical online source — keep your existing copies
cat <<'TODO'

  [!] Not auto-fetched (no canonical source / custom / Windows-only artifact):
      Windows/AD:
        - ADenum.ps1                              (multiple forks; pick one)
        - chrome_online.paf.exe                   (PortableApps.com)
        - Get-SPN.ps1                             (not a standalone file — functionality
                                                   is inside PowerView.ps1's Get-DomainSPNTicket;
                                                   alt: nidem/kerberoast/GetUserSPNs.ps1)
        - ldapdomaindump.exe                      (python: pipx install ldapdomaindump)
        - Microsoft.ActiveDirectory.Management.dll (from RSAT on a Windows host)
        - vncpwd.exe                              (legacy — keep your copy)
        - watch_processes.ps1                     (your custom script)
      Windows/EXEs:
        - adduser.c / adduser.exe                 (your custom code)
        - base64.ps1                              (your custom script)
        - dirty_pipe_*.c                          (CVE-2022-0847 POCs — pick a fork)
        - Juicy.Potato.x86.exe                    (older juicy-potato variant)
        - socat / socatx64.exe                    (no official prebuilt — use 3ndG4me/socat)
      Windows top-level:
        - powershell_reverse_base64.ps1           (your custom script)

      Drop these into the relevant folders from your previous VM/backup.

TODO

# ---- Seed toolkit version state file ----------------------------------------
# Populate /opt/.toolkit-versions with current installed versions so
# update-toolkit doesn't re-download every GitHub release asset on its first run.
VERSIONS_FILE="/opt/.toolkit-versions"
$SUDO touch "$VERSIONS_FILE"

seed_ver() {
    # seed_ver <key> <owner/repo> — resolve latest tag and store it
    local key="$1" repo="$2" tag
    tag=$(gh_latest_tag "$repo")
    [ -z "$tag" ] && return
    if $SUDO grep -q "^${key}=" "$VERSIONS_FILE" 2>/dev/null; then
        $SUDO sed -i "s|^${key}=.*|${key}=${tag}|" "$VERSIONS_FILE"
    else
        echo "${key}=${tag}" | $SUDO tee -a "$VERSIONS_FILE" > /dev/null
    fi
}

log "Seeding toolkit version state (prevents re-downloads on first update run)..."
seed_ver "rustscan"     "bee-san/RustScan"
seed_ver "ligolo-ng"    "nicocha30/ligolo-ng"
seed_ver "peass-ng"     "peass-ng/PEASS-ng"
seed_ver "kerbrute"     "ropnop/kerbrute"
seed_ver "windapsearch" "ropnop/go-windapsearch"
seed_ver "sharphound"   "SpecterOps/SharpHound"
seed_ver "snaffler"     "SnaffCon/Snaffler"
seed_ver "mimikatz"     "gentilkiwi/mimikatz"
seed_ver "pspy"         "DominicBreuker/pspy"
seed_ver "godpotato"    "BeichenDream/GodPotato"
seed_ver "printspoofer" "itm4n/PrintSpoofer"
seed_ver "juicypotato"  "ohpe/juicy-potato"
seed_ver "aquatone"     "michenriksen/aquatone"
seed_ver "azurehound"   "SpecterOps/AzureHound"
seed_ver "obsidian"     "obsidianmd/obsidian-releases"

# Re-enable strict mode for the rest of the script
set -e

# ---- Cleanup ----------------------------------------------------------------

log "Cleaning up apt..."
$SUDO apt-get autoremove -y
$SUDO apt-get autoclean -y

cat <<EOF

[+] Setup complete.

    Ligolo-ng staged at /opt/ligolo-ng:
      - Run the proxy with:   ligolo-proxy -selfcert -laddr 0.0.0.0:443
      - Linux agent:          /opt/ligolo-ng/agents/linux/agent
      - Windows agent:        /opt/ligolo-ng/agents/windows/agent.exe

    Ligolo binaries also copied into the toolkit for serving to targets:
      - $WIN_AD/agent.exe
      - $WIN_EXES/agent.exe
      - $WIN_AD/proxy

    BloodHound — one-time setup required (CE and Legacy share the same
    apt-installed Neo4j backend; run only one GUI at a time):
      CE (apt package 'bloodhound'):
        1. sudo bloodhound-setup
        2. Browser: http://localhost:7474 — log in neo4j/neo4j, set a new password
        3. sudo vim /etc/bhapi/bhapi.json  — put the new Neo4j password in
        4. sudo bloodhound-start
        5. Browser: http://localhost:8080/ui/login
           Default login: admin — the generated password prints to the terminal
           on first 'bloodhound-start', or recover it with:
           journalctl -u bloodhound 2>/dev/null | grep "Initial Password Set To:"
           Reset it anytime:  sudo env bhe_recreate_default_admin=true bloodhound-start
      Legacy (frozen v4.3.1, staged at /opt/BloodHound-Legacy):
        1. Ensure Neo4j is running: sudo neo4j start
        2. Browser once: http://localhost:7474 — set the neo4j password if not done above
        3. bloodhound-legacy   (connects to bolt://localhost:7687)

EOF

if [ "$AIRGAPPED" = true ]; then
cat <<EOF
    CyberChef (Docker):
      - http://localhost:3339  (restarts automatically on reboot)
      - sudo docker ps | grep cyberchef
      - sudo docker logs cyberchef

    Firefox bookmarks:
      - Added to toolbar via enterprise policy (restart Firefox to see them)
      - HackTricks, HackTricks Cloud, CyberChef
      - Policy files: /usr/lib/firefox-esr/distribution/policies.json
                      /etc/firefox/policies/policies.json

    HackTricks (persistent Docker):
      - Main book:  http://localhost:3337  (building ~5 min on first boot)
      - Cloud book: http://localhost:3338
      - Containers restart automatically on reboot (--restart unless-stopped)
      - To stop:    sudo docker stop hacktricks hacktricks-cloud
      - To check:   sudo docker ps | grep hacktricks

    Updates (CyberChef + HackTricks):
      - Auto:       weekly systemd timer (sudo systemctl status update-toolkit.timer)
      - Manual:     sudo update-toolkit
      - Next run:   sudo systemctl list-timers update-toolkit.timer

EOF
else
    echo "    Not air-gapped — CyberChef and HackTricks were skipped (no Docker containers installed)."
    echo
fi

cat <<EOF
    Toolkit staged at $TOOLKIT:
      - Windows/{AD,EXEs}, top-level Windows, LinuxTools
      - Re-run the script anytime to refill missing tools (existing files are skipped)

EOF
