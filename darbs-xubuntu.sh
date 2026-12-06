#!/bin/bash

################################################################################
#                                                                              #
#  DARBS (Xubuntu / XFCE)                                                       #
#                                                                              #
#  Applies the darbs aesthetic + a large pentest / bug-bounty toolset to a      #
#  fresh Xubuntu install. Xubuntu is Ubuntu + XFCE, so this uses apt for        #
#  packages and xfconf-query for theming (NOT Cinnamon gsettings like the       #
#  Mint variant).                                                               #
#                                                                              #
#  Tools come from every channel that works on Ubuntu: apt (universe), pipx,    #
#  go install, cargo, gem, GitHub release binaries, and source clones. No       #
#  BlackArch/AUR -- those are Arch-only. For a Kali-style mega toolset see      #
#  darbs-xubuntu-kali.sh.                                                        #
#                                                                              #
#  Run on a fresh Xubuntu install. Log out/in (or reboot) when it finishes.    #
#  Re-running is safe: installed packages and cloned tools are detected and     #
#  skipped. NO set -e: a single failed tool is logged to ~/darbs-failed.log    #
#  and the run continues.                                                       #
#                                                                              #
################################################################################

echo -e "\e[38;5;22m
██████╗  █████╗ ██████╗ ██████╗ ███████╗
██╔══██╗██╔══██╗██╔══██╗██╔══██╗██╔════╝
██║  ██║███████║██████╔╝██████╔╝███████╗
██║  ██║██╔══██║██╔══██╗██╔══██╗╚════██║
██████╔╝██║  ██║██║  ██║██████╔╝███████║
╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝╚═════╝ ╚══════╝
\e[0m"
echo "=== DARBS Xubuntu (XFCE) ==="

# NOTE: intentionally NOT using 'set -e'. The install helpers log failures to
# $FAILLOG and keep going, so one missing package never aborts the whole run.

export DEBIAN_FRONTEND=noninteractive

LOGFILE="$HOME/darbs-xubuntu.log"
exec > >(tee -a "$LOGFILE") 2>&1

DOTFILES_REPO="https://github.com/CyberDiary2/dotfiles"
DOT_DIR="$HOME/.dotfiles"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILLOG="${FAILLOG:-$HOME/darbs-failed.log}"
TOOLS="$HOME/tools"
LBIN="$HOME/.local/bin"

GREEN="\e[32m"
BLUE="\e[34m"
YELLOW="\e[33m"
RESET="\e[0m"

log()  { echo -e "${GREEN}==>${RESET} $1"; }
warn() { echo -e "${YELLOW}==>${RESET} $1"; }

mkdir -p "$TOOLS" "$LBIN"
export PATH="$PATH:$LBIN:/usr/local/go/bin:$HOME/go/bin"

# -----------------------------
# INSTALL HELPERS (all log-and-continue)
# -----------------------------

# Robust apt install: batch, then retry individually on failure. Already-installed
# packages are skipped; misses are logged to $FAILLOG.
apt_install() {
    local to_install=()
    for pkg in "$@"; do
        if dpkg -s "$pkg" &>/dev/null; then
            log "Skipping $pkg (already installed)"
        else
            to_install+=("$pkg")
        fi
    done
    [ ${#to_install[@]} -eq 0 ] && return 0
    if sudo apt-get install -y "${to_install[@]}" 2>/dev/null; then
        return 0
    fi
    warn "batch apt install failed, retrying one by one..."
    for pkg in "${to_install[@]}"; do
        if ! sudo apt-get install -y "$pkg" 2>/dev/null; then
            echo "apt: $pkg" >> "$FAILLOG"
            warn "could not install $pkg (logged to $FAILLOG)"
        fi
    done
}

# pipx_install <pypi-spec-or-git-url> [binname]
pipx_install() {
    local spec="$1" name="${2:-$1}"
    if pipx list 2>/dev/null | grep -qi -- "$name"; then
        log "Skipping $name (already installed)"
    else
        pipx install "$spec" 2>/dev/null \
            || pipx install --include-deps "$spec" 2>/dev/null \
            || { echo "pipx: $spec" >> "$FAILLOG"; warn "pipx $name failed (logged)"; }
    fi
}

# go_install <module@version>  (handles trailing /vN in the module path)
go_install() {
    local pkg="$1" bin
    bin="$(basename "${pkg%%@*}")"
    [[ "$bin" =~ ^v[0-9]+$ ]] && bin="$(basename "$(dirname "${pkg%%@*}")")"
    if command -v "$bin" &>/dev/null; then
        log "Skipping $bin (already installed)"
    else
        go install "$pkg" 2>/dev/null || { echo "go: $pkg" >> "$FAILLOG"; warn "go $bin failed (logged)"; }
    fi
}

# cargo_install <crate> [binname]
cargo_install() {
    local crate="$1" bin="${2:-$1}"
    if command -v "$bin" &>/dev/null; then
        log "Skipping $bin (already installed)"
    else
        cargo install "$crate" 2>/dev/null || { echo "cargo: $crate" >> "$FAILLOG"; warn "cargo $crate failed (logged)"; }
    fi
}

# gem_install <gem> [binname]
gem_install() {
    local g="$1" bin="${2:-$1}"
    if command -v "$bin" &>/dev/null; then
        log "Skipping $bin (already installed)"
    else
        sudo gem install --no-document "$g" 2>/dev/null || { echo "gem: $g" >> "$FAILLOG"; warn "gem $g failed (logged)"; }
    fi
}

# gh_dl <url> <dest>   download a single release binary/script, make executable
gh_dl() {
    local url="$1" dest="$2"
    if [ -e "$dest" ]; then
        log "Skipping $(basename "$dest") (present)"
        return 0
    fi
    if curl -fsSL "$url" -o "$dest"; then
        chmod +x "$dest" 2>/dev/null || true
        log "Downloaded $(basename "$dest")"
    else
        echo "dl: $url" >> "$FAILLOG"
        warn "failed to download $(basename "$dest") (logged)"
    fi
}

# git_clone <url> <dir>  shallow clone if absent
git_clone() {
    local url="$1" dir="$2"
    if [ -d "$dir" ]; then
        log "Skipping $(basename "$dir") (already cloned)"
    else
        git clone --depth 1 "$url" "$dir" 2>/dev/null || { echo "git: $url" >> "$FAILLOG"; warn "clone $(basename "$dir") failed (logged)"; }
    fi
}

# -----------------------------
# SANITY CHECK
# -----------------------------
if ! command -v apt-get &>/dev/null; then
    warn "No apt found -- this script is for Xubuntu/Ubuntu. Aborting."
    exit 1
fi
if ! command -v xfconf-query &>/dev/null; then
    warn "xfconf-query not found -- this does not look like an XFCE/Xubuntu session."
    warn "Theming steps will be skipped, but packages will still install."
fi

# -----------------------------
# APT UPDATE + PREREQS + UNIVERSE
# -----------------------------
log "Updating apt and installing prerequisites..."
sudo apt-get update -qq || warn "initial apt update had warnings (continuing)"
apt_install git curl wget unzip zip ca-certificates gnupg lsb-release software-properties-common \
            build-essential pkg-config libpcap-dev libssl-dev libffi-dev python3-dev
log "Enabling the 'universe' component (most tools live there)..."
sudo add-apt-repository -y universe 2>/dev/null || true
sudo apt-get update -qq || warn "apt update after universe had warnings (continuing)"

# -----------------------------
# DOTFILES
# -----------------------------
if [ ! -d "$DOT_DIR" ]; then
    log "Cloning dotfiles to $DOT_DIR..."
    git clone "$DOTFILES_REPO" "$DOT_DIR" || warn "dotfiles clone failed -- theming may be incomplete"
else
    log "Dotfiles already present at $DOT_DIR"
fi

# -----------------------------
# BASHRC / NANORC / TMUX
# -----------------------------
[ -f "$DOT_DIR/bashrc" ]        && { log "bashrc...";  cp "$DOT_DIR/bashrc" "$HOME/.bashrc"; }
[ -f "$DOT_DIR/nanorc.nanorc" ] && { log "nanorc...";  cp "$DOT_DIR/nanorc.nanorc" "$HOME/.nanorc"; }
log "tmux config..."
[ -f "$DOT_DIR/tmux-help.txt" ] && cp "$DOT_DIR/tmux-help.txt" "$HOME/.tmux-help.txt"
[ -f "$SCRIPT_DIR/.tmux.conf" ] && cp "$SCRIPT_DIR/.tmux.conf" "$HOME/.tmux.conf"

# -----------------------------
# WALLPAPERS
# -----------------------------
log "Copying wallpapers..."
mkdir -p "$HOME/wallpapers"
[ -d "$DOT_DIR/wallpapers" ] && cp -r "$DOT_DIR/wallpapers/." "$HOME/wallpapers/"
WALL="$HOME/wallpapers/0327.jpg"

# -----------------------------
# GTK THEME (Everforest)
# -----------------------------
log "Installing Everforest GTK theme..."
mkdir -p "$HOME/.themes"
rm -rf /tmp/everforest
if git clone --depth 1 https://github.com/Fausto-Korpsvart/Everforest-GTK-Theme.git /tmp/everforest 2>/dev/null; then
    /tmp/everforest/themes/install.sh -c dark -t green -d "$HOME/.themes" || warn "Everforest install.sh failed"
    rm -rf /tmp/everforest
else
    warn "could not clone Everforest theme (logged)"; echo "git: Everforest-GTK-Theme" >> "$FAILLOG"
fi
# detect the actual installed theme dir name (fall back to the expected name)
THEME_NAME="$(basename "$(find "$HOME/.themes" -maxdepth 1 -type d -iname 'Everforest*Dark*' | head -1)" 2>/dev/null)"
[ -z "$THEME_NAME" ] && THEME_NAME="Everforest-Green-Dark"

# -----------------------------
# GTK / PICOM / ROFI CONFIG FILES
# -----------------------------
log "Setting up GTK/picom/rofi config files..."
mkdir -p "$HOME/.config/gtk-3.0" "$HOME/.config/picom" "$HOME/.config/rofi" "$HOME/.config/autostart"
[ -f "$DOT_DIR/gtk-3.0/settings.ini" ] && cp "$DOT_DIR/gtk-3.0/settings.ini" "$HOME/.config/gtk-3.0/settings.ini"
[ -f "$DOT_DIR/gtk-2.0/gtkrc-2.0" ]    && cp "$DOT_DIR/gtk-2.0/gtkrc-2.0" "$HOME/.gtkrc-2.0"
[ -f "$DOT_DIR/picom/picom.conf" ]     && cp "$DOT_DIR/picom/picom.conf" "$HOME/.config/picom/picom.conf"
[ -f "$DOT_DIR/rofi/config.rasi" ]     && cp "$DOT_DIR/rofi/config.rasi" "$HOME/.config/rofi/config.rasi"
[ -d "$DOT_DIR/autostart" ]            && cp "$DOT_DIR/autostart/"*.desktop "$HOME/.config/autostart/" 2>/dev/null || true

# -----------------------------
# BASE PACKAGES
# -----------------------------
log "Installing base packages..."
apt_install \
    tmux neovim htop btop tree rsync flameshot fastfetch ranger \
    picom papirus-icon-theme rofi conky-all fonts-jetbrains-mono \
    ncdu ripgrep fd-find bat jq fzf lsof strace dnsutils \
    python3 python3-pip python3-full pipx \
    golang-go cargo rustc ruby-full ruby-dev

# -----------------------------
# SECURITY TOOLS (apt) -- recon, web, network, wireless, passwords, RE/forensics
# -----------------------------
log "Installing security tools from apt..."
echo "macchanger macchanger/automatically_run boolean false" | sudo debconf-set-selections 2>/dev/null || true
echo "kismet kismet/install-setuid boolean true"             | sudo debconf-set-selections 2>/dev/null || true
echo "wireshark-common/install-setuid boolean true"          | sudo debconf-set-selections 2>/dev/null || true
apt_install \
    nmap masscan zmap netdiscover arp-scan nbtscan onesixtyone \
    hping3 fping mtr-tiny netcat-openbsd socat ncat tcpdump tshark \
    ngrep tcpflow dsniff ettercap-text-only ettercap-graphical bettercap \
    macchanger proxychains4 tor torsocks whois dnsutils dnsrecon dnsenum fierce \
    nikto whatweb wapiti skipfish dirb gobuster ffuf wfuzz sqlmap \
    wireshark hydra medusa patator ncrack john john-data hashcat \
    crunch cewl wordlists cupp seclists \
    aircrack-ng reaver wifite mdk3 pixiewps bully \
    hcxtools hcxdumptool macchanger \
    binwalk foremost scalpel sleuthkit exiftool steghide outguess \
    fcrackzip pdfcrack bruteforce-salted-openssl \
    radare2 gdb ltrace checksec apktool \
    python3-impacket smbclient smbmap enum4linux ldap-utils snmp \
    mitmproxy wfuzz nuclei \
    git-lfs vim-gtk3

# -----------------------------
# SECURITY TOOLS (pipx)
# -----------------------------
log "Installing Python security tools (pipx)..."
pipx ensurepath >/dev/null 2>&1 || true

pipx_install dirsearch
pipx_install impacket
pipx_install wafw00f
pipx_install sslyze
pipx_install arjun
pipx_install dnsgen
pipx_install droopescan
pipx_install ghauri
pipx_install xsrfprobe
pipx_install smbmap
pipx_install bloodhound bloodhound-python
pipx_install certipy-ad certipy
pipx_install ldapdomaindump
pipx_install mitm6
pipx_install pwntools pwn
pipx_install ropper
pipx_install volatility3 vol
pipx_install sherlock-project sherlock
pipx_install holehe
pipx_install dnstwist
pipx_install sublist3r
pipx_install uro
pipx_install name-that-hash nth
pipx_install "git+https://github.com/devanshbatham/paramspider" paramspider

# netexec (was crackmapexec), not on PyPI
if ! pipx list 2>/dev/null | grep -qi netexec; then
    pipx install git+https://github.com/Pennyw0rth/NetExec 2>/dev/null \
        || { echo "pipx: netexec" >> "$FAILLOG"; warn "netexec failed (logged)"; }
else
    log "Skipping netexec (already installed)"
fi

# theHarvester (pyproject-based local install)
log "Installing theHarvester..."
if ! pipx list 2>/dev/null | grep -qi theHarvester; then
    git_clone https://github.com/laramies/theHarvester.git "$TOOLS/theHarvester"
    [ -d "$TOOLS/theHarvester" ] && { pipx install "$TOOLS/theHarvester" 2>/dev/null || { echo "pipx: theHarvester" >> "$FAILLOG"; warn "theHarvester failed (logged)"; }; }
else
    log "Skipping theHarvester (already installed)"
fi

# recon-ng (git + venv shim)
log "Installing recon-ng..."
if [ ! -d "$TOOLS/recon-ng" ]; then
    if git clone --depth 1 https://github.com/lanmaster53/recon-ng.git "$TOOLS/recon-ng" 2>/dev/null; then
        python3 -m venv "$TOOLS/recon-ng/.venv"
        "$TOOLS/recon-ng/.venv/bin/pip" install -r "$TOOLS/recon-ng/REQUIREMENTS" 2>/dev/null || true
        cat > "$LBIN/recon-ng" <<'EOF'
#!/bin/bash
exec "$HOME/tools/recon-ng/.venv/bin/python" "$HOME/tools/recon-ng/recon-ng" "$@"
EOF
        chmod +x "$LBIN/recon-ng"
    else
        echo "git: recon-ng" >> "$FAILLOG"; warn "recon-ng clone failed (logged)"
    fi
else
    log "Skipping recon-ng (already cloned)"
fi

# -----------------------------
# SECURITY TOOLS (git clones + shims)
# -----------------------------
log "Cloning git-based tools..."
git_clone https://github.com/danielmiessler/SecLists.git            "$TOOLS/SecLists"
git_clone https://github.com/swisskyrepo/PayloadsAllTheThings.git   "$TOOLS/PayloadsAllTheThings"
git_clone https://github.com/lgandx/Responder.git                   "$TOOLS/Responder"
git_clone https://github.com/trustedsec/social-engineer-toolkit.git "$TOOLS/setoolkit"
git_clone https://github.com/Tuhinshubhra/CMSeeK.git                "$TOOLS/CMSeeK"

# enum4linux-ng (venv shim)
if [ ! -d "$TOOLS/enum4linux-ng" ]; then
    if git clone --depth 1 https://github.com/cddmp/enum4linux-ng.git "$TOOLS/enum4linux-ng" 2>/dev/null; then
        python3 -m venv "$TOOLS/enum4linux-ng/.venv"
        "$TOOLS/enum4linux-ng/.venv/bin/pip" install -r "$TOOLS/enum4linux-ng/requirements.txt" 2>/dev/null || true
        cat > "$LBIN/enum4linux-ng" <<'EOF'
#!/bin/bash
exec "$HOME/tools/enum4linux-ng/.venv/bin/python" "$HOME/tools/enum4linux-ng/enum4linux-ng.py" "$@"
EOF
        chmod +x "$LBIN/enum4linux-ng"
    fi
fi

# commix (shim)
if [ ! -d "$TOOLS/commix" ]; then
    if git clone --depth 1 https://github.com/commixproject/commix.git "$TOOLS/commix" 2>/dev/null; then
        cat > "$LBIN/commix" <<'EOF'
#!/bin/bash
exec python3 "$HOME/tools/commix/commix.py" "$@"
EOF
        chmod +x "$LBIN/commix"
    fi
fi

# XSStrike (shim)
if [ ! -d "$TOOLS/XSStrike" ]; then
    if git clone --depth 1 https://github.com/s0md3v/XSStrike.git "$TOOLS/XSStrike" 2>/dev/null; then
        python3 -m venv "$TOOLS/XSStrike/.venv"
        "$TOOLS/XSStrike/.venv/bin/pip" install -r "$TOOLS/XSStrike/requirements.txt" 2>/dev/null || true
        cat > "$LBIN/xsstrike" <<'EOF'
#!/bin/bash
exec "$HOME/tools/XSStrike/.venv/bin/python" "$HOME/tools/XSStrike/xsstrike.py" "$@"
EOF
        chmod +x "$LBIN/xsstrike"
    fi
fi

# jwt_tool (shim)
if [ ! -d "$TOOLS/jwt_tool" ]; then
    if git clone --depth 1 https://github.com/ticarpi/jwt_tool.git "$TOOLS/jwt_tool" 2>/dev/null; then
        python3 -m venv "$TOOLS/jwt_tool/.venv"
        "$TOOLS/jwt_tool/.venv/bin/pip" install -r "$TOOLS/jwt_tool/requirements.txt" 2>/dev/null || true
        cat > "$LBIN/jwt_tool" <<'EOF'
#!/bin/bash
exec "$HOME/tools/jwt_tool/.venv/bin/python" "$HOME/tools/jwt_tool/jwt_tool.py" "$@"
EOF
        chmod +x "$LBIN/jwt_tool"
    fi
fi

# massdns (build)
if ! command -v massdns &>/dev/null; then
    log "Building massdns..."
    if git clone --depth 1 https://github.com/blechschmidt/massdns.git /tmp/massdns 2>/dev/null; then
        make -C /tmp/massdns 2>/dev/null && sudo cp /tmp/massdns/bin/massdns /usr/local/bin/ || { echo "build: massdns" >> "$FAILLOG"; warn "massdns build failed (logged)"; }
        rm -rf /tmp/massdns
    fi
else
    log "Skipping massdns (already installed)"
fi

# -----------------------------
# RELEASE BINARIES (GitHub)
# -----------------------------
log "Fetching release binaries..."
gh_dl https://github.com/ropnop/kerbrute/releases/latest/download/kerbrute_linux_amd64 "$LBIN/kerbrute"
gh_dl https://github.com/DominicBreuker/pspy/releases/latest/download/pspy64            "$TOOLS/pspy64"
gh_dl https://github.com/peass-ng/PEASS-ng/releases/latest/download/linpeas.sh          "$TOOLS/linpeas.sh"
gh_dl https://github.com/peass-ng/PEASS-ng/releases/latest/download/winPEASx64.exe      "$TOOLS/winPEASx64.exe"

# findomain (zipped)
if ! command -v findomain &>/dev/null; then
    if curl -fsSL https://github.com/Findomain/Findomain/releases/latest/download/findomain-linux.zip -o /tmp/findomain.zip 2>/dev/null; then
        unzip -o /tmp/findomain.zip -d /tmp/findomain-dl >/dev/null 2>&1 && \
            { install -m755 /tmp/findomain-dl/findomain "$LBIN/findomain" && log "Installed findomain"; }
        rm -rf /tmp/findomain.zip /tmp/findomain-dl
    else
        echo "dl: findomain" >> "$FAILLOG"; warn "findomain download failed (logged)"
    fi
fi

# -----------------------------
# KISMET (upstream repo if supported, else Ubuntu universe)  [resilient]
# -----------------------------
# Kismet is no longer in the Ubuntu archive on recent releases, so install it
# from kismet's upstream apt repo. If that repo has no build for the running
# codename (e.g. a non-LTS release), fall back to the nearest supported LTS.
log "Installing kismet..."
if command -v kismet &>/dev/null; then
    log "Skipping kismet (already installed)"
else
    DET="$(. /etc/os-release 2>/dev/null && echo "$UBUNTU_CODENAME")"
    [ -z "$DET" ] && DET="$(lsb_release -cs 2>/dev/null)"
    # drop any stale list from a previous run before deciding
    sudo rm -f /etc/apt/sources.list.d/kismet.list
    KCODE=""
    for c in "$DET" noble jammy focal; do
        [ -z "$c" ] && continue
        if curl -fsI "https://www.kismetwireless.net/repos/apt/release/$c/dists/$c/InRelease" >/dev/null 2>&1; then
            KCODE="$c"; break
        fi
    done
    if [ -n "$KCODE" ]; then
        [ "$KCODE" != "$DET" ] && warn "no kismet build for '$DET'; using nearest supported LTS '$KCODE'"
        log "Adding kismet upstream repo ($KCODE)..."
        wget -qO - https://www.kismetwireless.net/repos/kismet-release.gpg.key \
            | sudo gpg --dearmor -o /usr/share/keyrings/kismet-archive-keyring.gpg 2>/dev/null
        echo "deb [signed-by=/usr/share/keyrings/kismet-archive-keyring.gpg] https://www.kismetwireless.net/repos/apt/release/$KCODE $KCODE main" \
            | sudo tee /etc/apt/sources.list.d/kismet.list > /dev/null
        if sudo apt-get update -qq 2>/dev/null; then
            apt_install kismet
        else
            warn "kismet repo update failed; removing it"
            sudo rm -f /etc/apt/sources.list.d/kismet.list
            sudo apt-get update -qq 2>/dev/null || true
            echo "skip: kismet (upstream repo update failed)" >> "$FAILLOG"
        fi
    else
        warn "No kismet build found for your release, and it's not in the Ubuntu archive."
        warn "Skipping. To build from source see:"
        warn "  https://www.kismetwireless.net/docs/readme/installing/linux/"
        echo "skip: kismet (no repo/package for this release)" >> "$FAILLOG"
    fi
fi

# -----------------------------
# METASPLOIT
# -----------------------------
log "Installing Metasploit..."
if ! command -v msfconsole &>/dev/null; then
    if curl -sL https://raw.githubusercontent.com/rapid7/metasploit-omnibus/master/config/templates/metasploit-framework-wrappers/msfupdate.erb > /tmp/msfinstall 2>/dev/null; then
        chmod +x /tmp/msfinstall
        sudo /tmp/msfinstall || { echo "install: metasploit" >> "$FAILLOG"; warn "metasploit install failed (logged)"; }
        rm -f /tmp/msfinstall
    fi
else
    log "Skipping Metasploit (already installed)"
fi

# -----------------------------
# GO (prefer a current toolchain from upstream; fall back to apt's golang-go)
# -----------------------------
if ! command -v go &>/dev/null && [ ! -x /usr/local/go/bin/go ]; then
    log "Installing Go toolchain..."
    GO_VER=$(curl -s https://go.dev/VERSION?m=text | head -1)
    if [ -n "$GO_VER" ] && curl -sL "https://go.dev/dl/${GO_VER}.linux-amd64.tar.gz" -o /tmp/go.tar.gz; then
        sudo rm -rf /usr/local/go
        sudo tar -C /usr/local -xzf /tmp/go.tar.gz
        rm -f /tmp/go.tar.gz
    else
        warn "go.dev download failed; relying on apt golang-go if present"
    fi
fi
export GOPATH="$HOME/go"
export PATH="$PATH:/usr/local/go/bin:$HOME/go/bin"
if ! grep -q '/usr/local/go/bin' "$HOME/.bashrc" 2>/dev/null; then
    echo 'export PATH=$PATH:/usr/local/go/bin:$HOME/go/bin:$HOME/.local/bin' >> "$HOME/.bashrc"
fi

# -----------------------------
# GO SECURITY TOOLS
# -----------------------------
if command -v go &>/dev/null || [ -x /usr/local/go/bin/go ]; then
    log "Installing Go security tools..."
    # recon / subdomains
    go_install github.com/owasp-amass/amass/v4/cmd/amass@master
    go_install github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest
    go_install github.com/projectdiscovery/shuffledns/cmd/shuffledns@latest
    go_install github.com/projectdiscovery/chaos-client/cmd/chaos@latest
    go_install github.com/d3mondev/puredns/v2@latest
    go_install github.com/tomnomnom/assetfinder@latest
    go_install github.com/projectdiscovery/asnmap/cmd/asnmap@latest
    go_install github.com/projectdiscovery/mapcidr/cmd/mapcidr@latest
    go_install github.com/projectdiscovery/uncover/cmd/uncover@latest
    # urls / crawling
    go_install github.com/lc/gau/v2/cmd/gau@latest
    go_install github.com/tomnomnom/waybackurls@latest
    go_install github.com/hakluke/hakrawler@latest
    go_install github.com/jaeles-project/gospider@latest
    go_install github.com/projectdiscovery/katana/cmd/katana@latest
    # probing / http
    go_install github.com/tomnomnom/httprobe@latest
    go_install github.com/projectdiscovery/httpx/cmd/httpx@latest
    go_install github.com/projectdiscovery/dnsx/cmd/dnsx@latest
    go_install github.com/projectdiscovery/naabu/v2/cmd/naabu@latest
    go_install github.com/projectdiscovery/tlsx/cmd/tlsx@latest
    go_install github.com/projectdiscovery/cdncheck/cmd/cdncheck@latest
    go_install github.com/sensepost/gowitness@latest
    go_install github.com/s0md3v/smap/cmd/smap@latest
    # vuln / fuzzing
    go_install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest
    go_install github.com/hahwul/dalfox/v2@latest
    go_install github.com/Emoe/kxss@latest
    go_install github.com/dwisiswant0/crlfuzz/cmd/crlfuzz@latest
    # takeover / secrets
    go_install github.com/haccer/subjack@latest
    go_install github.com/PentestPad/subzy@latest
    go_install github.com/gitleaks/gitleaks/v8@latest
    go_install github.com/trufflesecurity/trufflehog/v3@latest
    # utility / pipeline glue
    go_install github.com/tomnomnom/gf@latest
    go_install github.com/tomnomnom/anew@latest
    go_install github.com/tomnomnom/unfurl@latest
    go_install github.com/tomnomnom/qsreplace@latest
    go_install github.com/tomnomnom/meg@latest
    go_install github.com/projectdiscovery/interactsh/cmd/interactsh-client@latest
    go_install github.com/projectdiscovery/notify/cmd/notify@latest

    # gf patterns
    mkdir -p "$HOME/.gf"
    if [ ! "$(ls -A "$HOME/.gf" 2>/dev/null)" ]; then
        git clone --depth 1 https://github.com/1ndianl33t/Gf-Patterns /tmp/gf-patterns 2>/dev/null && \
            cp /tmp/gf-patterns/*.json "$HOME/.gf/" && rm -rf /tmp/gf-patterns
    fi
else
    warn "Go not available; skipping Go tools"
fi

# -----------------------------
# RUST / CARGO TOOLS
# -----------------------------
if command -v cargo &>/dev/null; then
    log "Installing Rust security tools (cargo build -- can be slow)..."
    cargo_install rustscan
    cargo_install feroxbuster
else
    warn "cargo not available; skipping Rust tools"
fi

# -----------------------------
# RUBY / GEM TOOLS
# -----------------------------
if command -v gem &>/dev/null; then
    log "Installing Ruby security tools (gem)..."
    gem_install wpscan
    gem_install evil-winrm
else
    warn "gem not available; skipping Ruby tools"
fi

# -----------------------------
# XFCE THEMING (xfconf-query)
# -----------------------------
if command -v xfconf-query &>/dev/null; then
    log "Applying $THEME_NAME + Papirus to XFCE..."
    xfconf-query -c xsettings -p /Net/ThemeName     -s "$THEME_NAME"   --create -t string 2>/dev/null || true
    xfconf-query -c xsettings -p /Net/IconThemeName -s "Papirus-Dark"  --create -t string 2>/dev/null || true
    xfconf-query -c xfwm4    -p /general/theme      -s "$THEME_NAME"   --create -t string 2>/dev/null || true

    if [ -f "$WALL" ]; then
        log "Setting wallpaper..."
        xfconf-query -c xfce4-desktop -l | grep last-image | while read -r path; do
            xfconf-query -c xfce4-desktop -p "$path" -s "$WALL"
        done
        xfconf-query -c xfce4-desktop -l | grep image-style | while read -r path; do
            xfconf-query -c xfce4-desktop -p "$path" -s 3
        done
    else
        warn "wallpaper $WALL not found, skipping"
    fi
else
    warn "xfconf-query not available, skipping XFCE theming (apply the theme manually)"
fi

# -----------------------------
# LIGHTDM GREETER THEME
# -----------------------------
if [ -f "$DOT_DIR/lightdm-gtk-greeter.conf" ]; then
    log "Configuring LightDM greeter..."
    sudo cp "$DOT_DIR/lightdm-gtk-greeter.conf" /etc/lightdm/lightdm-gtk-greeter.conf 2>/dev/null || true
    sudo mkdir -p /usr/share/themes
    sudo cp -r "$HOME/.themes/$THEME_NAME" /usr/share/themes/ 2>/dev/null || true
fi

# -----------------------------
# FINISH
# -----------------------------
log "Done!"
echo -e "${BLUE}"
echo "====================================="
echo " darbs-xubuntu complete."
echo " Tools: apt + pipx + go + cargo + gem + git + releases"
echo " CLI tools are on PATH; cloned repos live in ~/tools"
echo " Open a new shell (or 'source ~/.bashrc') for PATH changes."
echo " Log out/in (or reboot) for the theme to fully apply."
if [ -f "$FAILLOG" ]; then
    echo
    echo " Some items could not be installed. Review:"
    echo "   $FAILLOG"
fi
echo "====================================="
echo -e "${RESET}"
