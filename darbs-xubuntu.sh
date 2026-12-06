#!/bin/bash

################################################################################
#                                                                              #
#  DARBS (Xubuntu / XFCE)                                                       #
#                                                                              #
#  Applies the darbs aesthetic + bug bounty tools to a fresh Xubuntu install.  #
#  Xubuntu is Ubuntu + XFCE, so this uses apt for packages and xfconf-query    #
#  for theming (NOT Cinnamon gsettings like the Mint variant).                 #
#                                                                              #
#  Run on a fresh Xubuntu install. Reboot (or log out/in) when it finishes.    #
#  Re-running is safe: installed packages and cloned tools are detected and     #
#  skipped, and a failed batch install retries each package individually.       #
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

set -e

export DEBIAN_FRONTEND=noninteractive

LOGFILE="$HOME/darbs-xubuntu.log"
exec > >(tee -a "$LOGFILE") 2>&1

DOTFILES_REPO="https://github.com/CyberDiary2/dotfiles"
DOT_DIR="$HOME/.dotfiles"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILLOG="${FAILLOG:-$HOME/darbs-failed.log}"

GREEN="\e[32m"
BLUE="\e[34m"
YELLOW="\e[33m"
RESET="\e[0m"

log()  { echo -e "${GREEN}==>${RESET} $1"; }
warn() { echo -e "${YELLOW}==>${RESET} $1"; }

# Robust apt install: try the batch, and on failure (usually one package absent
# on this Ubuntu release) retry each individually so the run never aborts.
# Already-installed packages are skipped. Misses are logged to $FAILLOG.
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

# -----------------------------
# SANITY CHECK
# -----------------------------
if ! command -v xfconf-query &>/dev/null; then
    warn "xfconf-query not found -- this does not look like an XFCE/Xubuntu session."
    warn "Theming steps will be skipped, but packages will still install."
fi

# -----------------------------
# APT UPDATE + PREREQS
# -----------------------------
log "Updating apt and installing prerequisites..."
sudo apt-get update -qq
apt_install git curl wget unzip zip ca-certificates gnupg lsb-release software-properties-common

# -----------------------------
# DOTFILES
# -----------------------------
if [ ! -d "$DOT_DIR" ]; then
    log "Cloning dotfiles to $DOT_DIR..."
    git clone "$DOTFILES_REPO" "$DOT_DIR"
else
    log "Dotfiles already present at $DOT_DIR"
fi

# -----------------------------
# BASHRC
# -----------------------------
if [ -f "$DOT_DIR/bashrc" ]; then
    log "Setting up bashrc..."
    cp "$DOT_DIR/bashrc" "$HOME/.bashrc"
fi

# -----------------------------
# NANORC
# -----------------------------
if [ -f "$DOT_DIR/nanorc.nanorc" ]; then
    log "Setting up nanorc..."
    cp "$DOT_DIR/nanorc.nanorc" "$HOME/.nanorc"
fi

# -----------------------------
# TMUX CONFIG
# -----------------------------
log "Setting up tmux config..."
if [ -f "$DOT_DIR/tmux-help.txt" ]; then
    cp "$DOT_DIR/tmux-help.txt" "$HOME/.tmux-help.txt"
fi
if [ -f "$SCRIPT_DIR/.tmux.conf" ]; then
    cp "$SCRIPT_DIR/.tmux.conf" "$HOME/.tmux.conf"
fi

# -----------------------------
# WALLPAPERS
# -----------------------------
log "Copying wallpapers..."
mkdir -p "$HOME/wallpapers"
if [ -d "$DOT_DIR/wallpapers" ]; then
    cp -r "$DOT_DIR/wallpapers/." "$HOME/wallpapers/"
fi
WALL="$HOME/wallpapers/0327.jpg"

# -----------------------------
# GTK THEME (Everforest)
# -----------------------------
log "Installing Everforest GTK theme..."
mkdir -p "$HOME/.themes"
rm -rf /tmp/everforest
git clone --depth 1 https://github.com/Fausto-Korpsvart/Everforest-GTK-Theme.git /tmp/everforest
/tmp/everforest/themes/install.sh -c dark -t green -d "$HOME/.themes"
rm -rf /tmp/everforest

# -----------------------------
# GTK CONFIG FILES
# -----------------------------
log "Setting up GTK config files..."
mkdir -p "$HOME/.config/gtk-3.0"
if [ -f "$DOT_DIR/gtk-3.0/settings.ini" ]; then
    cp "$DOT_DIR/gtk-3.0/settings.ini" "$HOME/.config/gtk-3.0/settings.ini"
fi
if [ -f "$DOT_DIR/gtk-2.0/gtkrc-2.0" ]; then
    cp "$DOT_DIR/gtk-2.0/gtkrc-2.0" "$HOME/.gtkrc-2.0"
fi

# -----------------------------
# PICOM CONFIG
# -----------------------------
log "Setting up picom config..."
mkdir -p "$HOME/.config/picom"
if [ -f "$DOT_DIR/picom/picom.conf" ]; then
    cp "$DOT_DIR/picom/picom.conf" "$HOME/.config/picom/picom.conf"
fi

# -----------------------------
# ROFI CONFIG
# -----------------------------
log "Setting up rofi config..."
mkdir -p "$HOME/.config/rofi"
if [ -f "$DOT_DIR/rofi/config.rasi" ]; then
    cp "$DOT_DIR/rofi/config.rasi" "$HOME/.config/rofi/config.rasi"
fi

# -----------------------------
# AUTOSTART
# -----------------------------
mkdir -p "$HOME/.config/autostart"
if [ -d "$DOT_DIR/autostart" ]; then
    cp "$DOT_DIR/autostart/"*.desktop "$HOME/.config/autostart/" 2>/dev/null || true
fi

# -----------------------------
# BASE PACKAGES
# -----------------------------
log "Installing base packages..."
apt_install \
    tmux \
    neovim \
    htop \
    tree \
    rsync \
    flameshot \
    fastfetch \
    ranger \
    picom \
    papirus-icon-theme \
    rofi \
    conky-all \
    fonts-jetbrains-mono \
    ncdu \
    ripgrep \
    fd-find \
    bat \
    jq \
    fzf \
    lsof \
    strace \
    dnsutils \
    btop \
    python3 \
    python3-pip \
    python3-full \
    pipx

# -----------------------------
# SECURITY TOOLS (apt)
# -----------------------------
log "Installing security tools..."
echo "macchanger macchanger/automatically_run boolean false" | sudo debconf-set-selections
echo "kismet kismet/install-setuid boolean true" | sudo debconf-set-selections
echo "wireshark-common/install-setuid boolean true" | sudo debconf-set-selections
apt_install \
    nmap \
    sqlmap \
    nikto \
    gobuster \
    ffuf \
    whatweb \
    dirb \
    wfuzz \
    tcpdump \
    wireshark \
    hydra \
    masscan \
    ncat \
    john \
    hashcat \
    mitmproxy \
    python3-impacket \
    aircrack-ng \
    ettercap-text-only \
    binwalk \
    macchanger \
    dnsenum \
    cewl \
    wifite \
    reaver \
    foremost \
    socat \
    build-essential

# -----------------------------
# SECURITY TOOLS (pipx)
# -----------------------------
log "Installing pip security tools..."
export PATH="$PATH:$HOME/.local/bin"
pipx ensurepath || true

for tool in dirsearch impacket; do
    if pipx list 2>/dev/null | grep -q "$tool"; then
        log "Skipping $tool (already installed)"
    else
        pipx install "$tool" || warn "failed to install $tool via pipx, skipping"
    fi
done

# crackmapexec was renamed to netexec -- install from GitHub (not on PyPI)
if ! pipx list 2>/dev/null | grep -q netexec; then
    pipx install git+https://github.com/Pennyw0rth/NetExec || warn "failed to install netexec, skipping"
else
    log "Skipping netexec (already installed)"
fi

# theHarvester: uses pyproject.toml, install as local package via pipx
log "Installing theHarvester..."
if ! pipx list 2>/dev/null | grep -q theHarvester; then
    mkdir -p "$HOME/tools"
    if [ ! -d "$HOME/tools/theHarvester" ]; then
        git clone --depth 1 https://github.com/laramies/theHarvester.git "$HOME/tools/theHarvester"
    fi
    pipx install "$HOME/tools/theHarvester" || warn "failed to install theHarvester, skipping"
else
    log "Skipping theHarvester (already installed)"
fi

# recon-ng: not on PyPI, use git clone + venv
log "Installing recon-ng..."
if [ ! -d "$HOME/tools/recon-ng" ]; then
    mkdir -p "$HOME/tools"
    git clone --depth 1 https://github.com/lanmaster53/recon-ng.git "$HOME/tools/recon-ng"
    python3 -m venv "$HOME/tools/recon-ng/.venv"
    "$HOME/tools/recon-ng/.venv/bin/pip" install -r "$HOME/tools/recon-ng/REQUIREMENTS"
    mkdir -p "$HOME/.local/bin"
    cat > "$HOME/.local/bin/recon-ng" << 'EOF'
#!/bin/bash
exec "$HOME/tools/recon-ng/.venv/bin/python" "$HOME/tools/recon-ng/recon-ng" "$@"
EOF
    chmod +x "$HOME/.local/bin/recon-ng"
else
    log "Skipping recon-ng (already cloned)"
fi

# -----------------------------
# SECURITY TOOLS (git)
# -----------------------------
log "Installing Responder..."
if [ ! -d "$HOME/tools/Responder" ]; then
    mkdir -p "$HOME/tools"
    git clone --depth 1 https://github.com/lgandx/Responder.git "$HOME/tools/Responder"
else
    log "Skipping Responder (already cloned)"
fi

log "Installing SecLists..."
if [ ! -d "$HOME/tools/SecLists" ]; then
    git clone --depth 1 https://github.com/danielmiessler/SecLists.git "$HOME/tools/SecLists"
else
    log "Skipping SecLists (already cloned)"
fi

log "Installing enum4linux-ng..."
if [ ! -d "$HOME/tools/enum4linux-ng" ]; then
    git clone --depth 1 https://github.com/cddmp/enum4linux-ng.git "$HOME/tools/enum4linux-ng"
    python3 -m venv "$HOME/tools/enum4linux-ng/.venv"
    "$HOME/tools/enum4linux-ng/.venv/bin/pip" install -r "$HOME/tools/enum4linux-ng/requirements.txt"
    mkdir -p "$HOME/.local/bin"
    cat > "$HOME/.local/bin/enum4linux-ng" << 'EOF'
#!/bin/bash
exec "$HOME/tools/enum4linux-ng/.venv/bin/python" "$HOME/tools/enum4linux-ng/enum4linux-ng.py" "$@"
EOF
    chmod +x "$HOME/.local/bin/enum4linux-ng"
else
    log "Skipping enum4linux-ng (already cloned)"
fi

log "Installing commix..."
if [ ! -d "$HOME/tools/commix" ]; then
    git clone --depth 1 https://github.com/commixproject/commix.git "$HOME/tools/commix"
    mkdir -p "$HOME/.local/bin"
    cat > "$HOME/.local/bin/commix" << 'EOF'
#!/bin/bash
exec python3 "$HOME/tools/commix/commix.py" "$@"
EOF
    chmod +x "$HOME/.local/bin/commix"
else
    log "Skipping commix (already cloned)"
fi

log "Installing massdns..."
if ! command -v massdns &>/dev/null; then
    git clone --depth 1 https://github.com/blechschmidt/massdns.git /tmp/massdns
    make -C /tmp/massdns
    sudo cp /tmp/massdns/bin/massdns /usr/local/bin/
    rm -rf /tmp/massdns
else
    log "Skipping massdns (already installed)"
fi

# -----------------------------
# KISMET (upstream apt repo, matched to this Ubuntu release)
# -----------------------------
log "Installing kismet..."
if ! command -v kismet &>/dev/null; then
    CODENAME="$(. /etc/os-release 2>/dev/null && echo "$UBUNTU_CODENAME")"
    [ -z "$CODENAME" ] && CODENAME="$(lsb_release -cs 2>/dev/null)"
    if [ -n "$CODENAME" ]; then
        wget -qO - https://www.kismetwireless.net/repos/kismet-release.gpg.key \
            | sudo gpg --dearmor -o /usr/share/keyrings/kismet-archive-keyring.gpg 2>/dev/null
        echo "deb [signed-by=/usr/share/keyrings/kismet-archive-keyring.gpg] https://www.kismetwireless.net/repos/apt/release/$CODENAME $CODENAME main" \
            | sudo tee /etc/apt/sources.list.d/kismet.list > /dev/null
        sudo apt-get update -qq
        apt_install kismet
    else
        warn "could not detect Ubuntu codename, skipping kismet repo"
    fi
else
    log "Skipping kismet (already installed)"
fi

# -----------------------------
# METASPLOIT
# -----------------------------
log "Installing Metasploit..."
if ! command -v msfconsole &>/dev/null; then
    curl -sL https://raw.githubusercontent.com/rapid7/metasploit-omnibus/master/config/templates/metasploit-framework-wrappers/msfupdate.erb > /tmp/msfinstall
    chmod +x /tmp/msfinstall
    sudo /tmp/msfinstall
    rm /tmp/msfinstall
else
    log "Skipping Metasploit (already installed)"
fi

# -----------------------------
# GO
# -----------------------------
log "Installing Go..."
if ! command -v go &>/dev/null && [ ! -x /usr/local/go/bin/go ]; then
    GO_VER=$(curl -s https://go.dev/VERSION?m=text | head -1)
    curl -sL "https://go.dev/dl/${GO_VER}.linux-amd64.tar.gz" -o /tmp/go.tar.gz
    sudo rm -rf /usr/local/go
    sudo tar -C /usr/local -xzf /tmp/go.tar.gz
    rm /tmp/go.tar.gz
else
    log "Skipping Go (already installed)"
fi

export PATH=$PATH:/usr/local/go/bin:$HOME/go/bin
export GOPATH="$HOME/go"

if ! grep -q '/usr/local/go/bin' "$HOME/.bashrc" 2>/dev/null; then
    echo 'export PATH=$PATH:/usr/local/go/bin:$HOME/go/bin:$HOME/.local/bin' >> "$HOME/.bashrc"
fi

# -----------------------------
# GO SECURITY TOOLS
# -----------------------------
log "Installing Go security tools..."

go_install() {
    local pkg="$1"
    local bin
    bin="$(basename "${pkg%%@*}")"
    if command -v "$bin" &>/dev/null; then
        log "Skipping $bin (already installed)"
    else
        go install "$pkg" || warn "failed to install $bin, skipping"
    fi
}

go_install github.com/owasp-amass/amass/v4/cmd/amass@master
go_install github.com/tomnomnom/waybackurls@latest
go_install github.com/tomnomnom/httprobe@latest
go_install github.com/tomnomnom/gf@latest
go_install github.com/tomnomnom/assetfinder@latest
go_install github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest
go_install github.com/projectdiscovery/katana/cmd/katana@latest
go_install github.com/hahwul/dalfox/v2@latest
go_install github.com/s0md3v/smap/cmd/smap@latest
go_install github.com/projectdiscovery/naabu/v2/cmd/naabu@latest
go_install github.com/sensepost/gowitness@latest
go_install github.com/projectdiscovery/dnsx/cmd/dnsx@latest
go_install github.com/projectdiscovery/httpx/cmd/httpx@latest
go_install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest

# gf patterns
mkdir -p "$HOME/.gf"
if [ ! "$(ls -A "$HOME/.gf" 2>/dev/null)" ]; then
    git clone --depth 1 https://github.com/1ndianl33t/Gf-Patterns /tmp/gf-patterns 2>/dev/null && \
        cp /tmp/gf-patterns/*.json "$HOME/.gf/" && \
        rm -rf /tmp/gf-patterns
fi

# -----------------------------
# XFCE THEMING (xfconf-query)
# -----------------------------
if command -v xfconf-query &>/dev/null; then
    log "Applying Everforest + Papirus to XFCE..."

    # GTK app theme, window manager theme, and icons
    xfconf-query -c xsettings -p /Net/ThemeName     -s "Everforest-Green-Dark" --create -t string 2>/dev/null || true
    xfconf-query -c xsettings -p /Net/IconThemeName -s "Papirus-Dark"          --create -t string 2>/dev/null || true
    xfconf-query -c xfwm4    -p /general/theme      -s "Everforest-Green-Dark" --create -t string 2>/dev/null || true

    # Wallpaper on every monitor/workspace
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
    sudo cp -r "$HOME/.themes/Everforest-Green-Dark" /usr/share/themes/ 2>/dev/null || true
fi

# -----------------------------
# FINISH
# -----------------------------
log "Done!"

echo -e "${BLUE}"
echo "====================================="
echo " darbs-xubuntu complete."
echo " Log out and back in (or reboot) to"
echo " see all theme changes take effect."
if [ -f "$FAILLOG" ]; then
    echo " Some packages failed -- see:"
    echo " $FAILLOG"
fi
echo "====================================="
echo -e "${RESET}"
