#!/bin/bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

################################################################################
#                                                                              #
#  DARBS - BlackArch Linux                                                      #
#                                                                              #
#  Author: andrew                                                              #
#  Email : andrew@cyberdiary.net                                               #
#  Based on Luke Smith's LARBS.                                                 #
#                                                                              #
#  BlackArch IS Arch with an extra repo, so this variant does NOT hand-maintain #
#  a giant package list the way darbs.sh does. Instead it rices the system     #
#  (XFCE + Everforest + productivity) and then installs tools by BlackArch     #
#  GROUP, which is the whole point of running BlackArch.                        #
#                                                                              #
#  Env vars:                                                                   #
#    BA_GROUPS   space-separated BlackArch groups to install.                  #
#                default: a sensible working set (see below).                  #
#                Set BA_GROUPS=blackarch to install EVERYTHING (tens of GB).   #
#                Set BA_GROUPS="" to skip group installs entirely.             #
#                                                                              #
#  Run on a fresh BlackArch (or Arch) install. Log out / reboot when done.     #
#  Not using `set -e`: one failed package never aborts the whole run.          #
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
echo "=== DARBS (BlackArch Linux) ==="

LOGFILE="$HOME/darbs.log"
exec > >(tee -a "$LOGFILE") 2>&1

# -----------------------------
# CONFIG
# -----------------------------
DOTFILES_REPO="https://github.com/CyberDiary2/dotfiles"
DOT_DIR="$HOME/.dotfiles"

# Default BlackArch groups. Curated to be large but not "every tool on earth".
# Override with:  BA_GROUPS="blackarch-webapp blackarch-scanner" ./darbs-blackarch.sh
# Everything:     BA_GROUPS=blackarch ./darbs-blackarch.sh   (enormous)
# Nothing:        BA_GROUPS="" ./darbs-blackarch.sh
BA_GROUPS="${BA_GROUPS-blackarch-webapp blackarch-scanner blackarch-recon \
blackarch-fuzzer blackarch-crypto blackarch-cracker blackarch-wireless \
blackarch-exploitation blackarch-forensic blackarch-reversing \
blackarch-sniffer blackarch-dos blackarch-mobile blackarch-social \
blackarch-networking blackarch-proxy blackarch-automation}"

# -----------------------------
# COLORS
# -----------------------------
GREEN="\e[32m"
BLUE="\e[34m"
YELLOW="\e[33m"
RED="\e[31m"
RESET="\e[0m"

log()  { echo -e "${GREEN}==>${RESET} $1"; }
warn() { echo -e "${YELLOW}[WARN]${RESET} $1"; }
err()  { echo -e "${RED}[ERR]${RESET} $1"; }

# -----------------------------
# SANITY: must be an Arch/pacman system
# -----------------------------
if ! command -v pacman &>/dev/null; then
    err "pacman not found. This script is for BlackArch / Arch only."
    exit 1
fi

# clock sanity (pacman signature checks hate a wrong clock)
NOW_YEAR="$(date +%Y)"
if [ "$NOW_YEAR" -lt 2024 ] || [ "$NOW_YEAR" -gt 2100 ]; then
    err "System clock looks wrong: $(date)"
    echo "Fix it (e.g. sudo timedatectl set-ntp true) and rerun."
    exit 1
fi

# -----------------------------
# HELPERS
# -----------------------------
pacman_install() {
    local to_install=()
    for pkg in "$@"; do
        if pacman -Qi "$pkg" &>/dev/null; then
            log "skipping $pkg (already installed)"
        else
            to_install+=("$pkg")
        fi
    done
    if [ ${#to_install[@]} -gt 0 ]; then
        if ! sudo pacman -S --noconfirm --needed "${to_install[@]}" 2>/dev/null; then
            warn "bulk install failed, retrying one by one..."
            for pkg in "${to_install[@]}"; do
                sudo pacman -S --noconfirm --needed "$pkg" 2>/dev/null \
                    || warn "skipping $pkg (not found or failed)"
            done
        fi
    fi
}

# group_install: install a BlackArch group. Groups can hold hundreds of packages
# and a single bad one aborts the batch, so on failure fall back to installing
# each member individually and logging the ones that fail.
group_install() {
    local grp="$1"
    if ! pacman -Sg "$grp" &>/dev/null; then
        warn "group '$grp' not found in repos, skipping."
        return
    fi
    log "installing group $grp ..."
    if sudo pacman -S --noconfirm --needed "$grp" 2>/dev/null; then
        return
    fi
    warn "group $grp failed as a batch, installing members one by one (slow)..."
    local members
    members="$(pacman -Sgq "$grp" 2>/dev/null)"
    for pkg in $members; do
        pacman -Qi "$pkg" &>/dev/null && continue
        sudo pacman -S --noconfirm --needed "$pkg" 2>/dev/null \
            || warn "  skipping $pkg (failed)"
    done
}

yay_install() {
    local to_install=()
    for pkg in "$@"; do
        if pacman -Qi "$pkg" &>/dev/null; then
            log "skipping $pkg (already installed)"
        else
            to_install+=("$pkg")
        fi
    done
    if [ ${#to_install[@]} -gt 0 ]; then
        if ! yay -S --noconfirm "${to_install[@]}" 2>/dev/null; then
            warn "bulk aur install failed, retrying one by one..."
            for pkg in "${to_install[@]}"; do
                yay -S --noconfirm "$pkg" 2>/dev/null \
                    || warn "skipping $pkg (aur: not found or failed)"
            done
        fi
    fi
}

go_install() {
    local pkg="$1" bin
    bin="$(basename "${pkg%%@*}")"
    [[ "$bin" =~ ^v[0-9]+$ ]] && bin="$(basename "$(dirname "${pkg%%@*}")")"
    if command -v "$bin" &>/dev/null; then
        log "skipping $bin (already installed)"
    else
        go install -v "$pkg" 2>/dev/null || warn "skipping $bin (go install failed)"
    fi
}

# -----------------------------
# ENSURE BLACKARCH REPO
# -----------------------------
if grep -qE '^\[blackarch\]' /etc/pacman.conf 2>/dev/null; then
    log "BlackArch repo already present."
else
    warn "BlackArch repo not found — bootstrapping it with strap.sh."
    echo "   (You appear to be on vanilla Arch. strap.sh adds the blackarch repo.)"
    TMPSTRAP="$(mktemp -d)"
    if curl -fsSL -o "$TMPSTRAP/strap.sh" https://blackarch.org/strap.sh; then
        echo "   Verify this SHA1 against https://blackarch.org/downloads.html :"
        sha1sum "$TMPSTRAP/strap.sh"
        chmod +x "$TMPSTRAP/strap.sh"
        sudo "$TMPSTRAP/strap.sh" || { err "strap.sh failed."; exit 1; }
    else
        err "could not download strap.sh (no network?). Aborting."
        exit 1
    fi
    rm -rf "$TMPSTRAP"
fi

# -----------------------------
# SYSTEM UPDATE
# -----------------------------
log "updating system..."
sudo pacman -Syu --noconfirm

# -----------------------------
# EARLY NETWORK CHECK
# -----------------------------
if ! ping -c 1 -W 3 archlinux.org &>/dev/null; then
    warn "no internet detected — launching nmtui..."
    command -v nmtui &>/dev/null && nmtui connect
fi

# -----------------------------
# CPU MICROCODE
# -----------------------------
CPU_VENDOR="$(grep -m1 '^vendor_id' /proc/cpuinfo | awk '{print $3}')"
case "$CPU_VENDOR" in
    GenuineIntel) pacman_install intel-ucode ;;
    AuthenticAMD) pacman_install amd-ucode ;;
    *) warn "unknown CPU vendor ($CPU_VENDOR), skipping microcode" ;;
esac

# -----------------------------
# XFCE + CORE + PRODUCTIVITY
# -----------------------------
log "installing XFCE and core packages..."
pacman_install \
    xorg \
    xfce4 xfce4-goodies \
    xfce4-terminal \
    xfce4-whiskermenu-plugin \
    xfce4-power-manager \
    xfce4-weather-plugin \
    xfce4-systemload-plugin \
    lightdm lightdm-gtk-greeter \
    networkmanager network-manager-applet \
    bash-completion \
    tmux wmctrl \
    git curl wget \
    unzip zip p7zip unrar \
    file-roller thunar-archive-plugin \
    python python-pip \
    neovim \
    htop btop tree rsync which \
    base-devel \
    firefox chromium \
    flameshot \
    fastfetch \
    libreoffice-fresh \
    thunderbird \
    ranger \
    qalculate-gtk \
    gnucash \
    rhythmbox \
    mpv vlc imv \
    zathura zathura-pdf-mupdf \
    inkscape gimp \
    keepassxc \
    copyq \
    redshift \
    calcurse \
    picom \
    papirus-icon-theme \
    rofi \
    conky \
    sassc \
    pipewire pipewire-pulse pipewire-alsa pipewire-jack wireplumber pavucontrol alsa-utils \
    bluez bluez-utils blueman \
    noto-fonts noto-fonts-emoji noto-fonts-cjk ttf-dejavu ttf-liberation ttf-hack

# texlive guarded (several GB; group/meta makes the normal check unreliable)
if pacman -Qi texlive &>/dev/null || pacman -Qg texlive &>/dev/null || command -v tex &>/dev/null; then
    log "skipping texlive (already installed)"
else
    log "installing texlive (large download)..."
    pacman_install texlive texmaker
fi

# -----------------------------
# SERVICES
# -----------------------------
log "enabling services..."
sudo systemctl enable NetworkManager 2>/dev/null
sudo systemctl start  NetworkManager 2>/dev/null
sudo systemctl enable bluetooth 2>/dev/null

for dm in sddm gdm lxdm xdm; do
    systemctl is-enabled "$dm" &>/dev/null && { log "disabling $dm"; sudo systemctl disable "$dm"; }
done
sudo systemctl enable lightdm 2>/dev/null

# -----------------------------
# BLACKARCH TOOL GROUPS  (the main event)
# -----------------------------
if [ -z "$BA_GROUPS" ]; then
    warn "BA_GROUPS is empty — skipping BlackArch tool groups."
else
    log "installing BlackArch tool groups: $BA_GROUPS"
    warn "this is large and can take a long time. Let it run."
    for grp in $BA_GROUPS; do
        group_install "$grp"
    done
fi

# A few handy named tools that make nice menu entries / common muscle-memory.
# (Mostly already pulled by the groups above; --needed makes this cheap.)
log "installing curated security favourites..."
pacman_install \
    nmap masscan \
    burpsuite zaproxy \
    sqlmap nikto \
    gobuster ffuf feroxbuster dirb dirsearch wfuzz \
    amass whatweb wafw00f \
    metasploit \
    hydra john hashcat \
    wireshark-qt tcpdump \
    bettercap ettercap aircrack-ng wifite reaver kismet \
    bloodhound impacket crackmapexec responder evil-winrm certipy-ad \
    theharvester recon-ng sherlock spiderfoot \
    seclists exploitdb \
    radare2 binwalk ghidra \
    mitmproxy proxychains-ng socat \
    volatility3 autopsy foremost \
    frida objection

# -----------------------------
# GO + GO TOOLS
# -----------------------------
log "installing go..."
pacman_install go
export GOPATH="$HOME/go"
export PATH="/usr/lib/go/bin:$HOME/go/bin:$HOME/.local/bin:$PATH"

log "installing go-based tools..."
go_install github.com/tomnomnom/waybackurls@latest
go_install github.com/tomnomnom/httprobe@latest
go_install github.com/tomnomnom/gf@latest
go_install github.com/tomnomnom/assetfinder@latest
go_install github.com/tomnomnom/anew@latest
go_install github.com/tomnomnom/qsreplace@latest
go_install github.com/tomnomnom/unfurl@latest
go_install github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest
go_install github.com/projectdiscovery/httpx/cmd/httpx@latest
go_install github.com/projectdiscovery/dnsx/cmd/dnsx@latest
go_install github.com/projectdiscovery/naabu/v2/cmd/naabu@latest
go_install github.com/projectdiscovery/katana/cmd/katana@latest
go_install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest
go_install github.com/projectdiscovery/notify/cmd/notify@latest
go_install github.com/projectdiscovery/interactsh/cmd/interactsh-client@latest
go_install github.com/hahwul/dalfox/v2@latest
go_install github.com/lc/gau/v2/cmd/gau@latest
go_install github.com/hakluke/hakrawler@latest
go_install github.com/sensepost/gowitness@latest
go_install github.com/haccer/subjack@latest
go_install github.com/ropnop/kerbrute@latest
go_install github.com/jpillora/chisel@latest

mkdir -p "$HOME/.gf"
if [ ! "$(ls -A "$HOME/.gf" 2>/dev/null)" ]; then
    git clone --depth 1 https://github.com/1ndianl33t/Gf-Patterns /tmp/gf-patterns 2>/dev/null \
        && cp /tmp/gf-patterns/*.json "$HOME/.gf/" 2>/dev/null
    rm -rf /tmp/gf-patterns
fi

# -----------------------------
# YAY (AUR helper)
# -----------------------------
log "installing yay..."
if ! command -v yay &>/dev/null; then
    rm -rf /tmp/yay
    git clone https://aur.archlinux.org/yay.git /tmp/yay \
        && (cd /tmp/yay && makepkg -si --noconfirm)
    rm -rf /tmp/yay
fi

# -----------------------------
# AUR PACKAGES
# -----------------------------
log "installing AUR packages..."
yay_install \
    vscodium-bin \
    obsidian \
    ttf-jetbrains-mono-nerd \
    drawio-desktop-bin \
    peek \
    planify \
    eyewitness \
    scout-suite

# -----------------------------
# EXTRA CLI UTILITIES + DEV
# -----------------------------
log "installing extra utilities and dev tools..."
pacman_install \
    ncdu ripgrep fd bat jq fzf lsof strace \
    bind inetutils net-tools \
    nodejs npm rustup zoxide lazygit starship \
    docker docker-compose \
    pandoc syncthing

if command -v rustup &>/dev/null && ! rustup show active-toolchain &>/dev/null; then
    rustup default stable 2>/dev/null || warn "rustup default stable failed"
fi
getent group docker &>/dev/null && sudo usermod -aG docker "$USER" 2>/dev/null || true

# -----------------------------
# DOTFILES
# -----------------------------
log "cloning dotfiles..."
if [ ! -d "$DOT_DIR" ]; then
    git clone "$DOTFILES_REPO" "$DOT_DIR" || warn "dotfiles clone failed"
else
    log "dotfiles present, pulling latest..."
    git -C "$DOT_DIR" pull || warn "dotfiles pull failed"
fi

# bashrc
if grep -q 'DARBS_CONFIGURED' "$HOME/.bashrc" 2>/dev/null; then
    log "bashrc already configured, skipping."
else
    [ -f "$DOT_DIR/bashrc" ] && cp "$DOT_DIR/bashrc" "$HOME/.bashrc"
    {
        echo 'export GOPATH=$HOME/go'
        echo 'export PATH=/usr/lib/go/bin:$HOME/go/bin:$HOME/.local/bin:$PATH'
        echo '# DARBS_CONFIGURED'
    } >> "$HOME/.bashrc"
fi

[ -f "$DOT_DIR/nanorc.nanorc" ] && cp "$DOT_DIR/nanorc.nanorc" "$HOME/.nanorc"
[ -f "$DOT_DIR/tmux-help.txt" ] && cp "$DOT_DIR/tmux-help.txt" "$HOME/.tmux-help.txt"
if [ -f "$SCRIPT_DIR/.tmux.conf" ]; then
    cp "$SCRIPT_DIR/.tmux.conf" "$HOME/.tmux.conf"
elif [ -f "$DOT_DIR/.tmux.conf" ]; then
    cp "$DOT_DIR/.tmux.conf" "$HOME/.tmux.conf"
fi

# -----------------------------
# EVERFOREST GTK THEME
# -----------------------------
if [ -d "$HOME/.themes/Everforest-Green-Dark" ]; then
    log "Everforest theme already installed, skipping."
else
    log "installing Everforest GTK theme..."
    mkdir -p "$HOME/.themes"
    rm -rf /tmp/everforest
    git clone --depth 1 https://github.com/Fausto-Korpsvart/Everforest-GTK-Theme.git /tmp/everforest \
        && bash /tmp/everforest/themes/install.sh -c dark -t green -d "$HOME/.themes" \
        || warn "Everforest install.sh failed"
    rm -rf /tmp/everforest
fi
THEME_NAME="$(basename "$(find "$HOME/.themes" -maxdepth 1 -type d -iname 'Everforest*Dark*' | head -1)" 2>/dev/null)"
[ -z "$THEME_NAME" ] && THEME_NAME="Everforest-Green-Dark"

# -----------------------------
# THEMING (written directly so it survives without a live XFCE session)
# -----------------------------
log "applying darbs Everforest theme..."

mkdir -p "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0"
for gdir in gtk-3.0 gtk-4.0; do
cat > "$HOME/.config/$gdir/settings.ini" <<EOF
[Settings]
gtk-theme-name = $THEME_NAME
gtk-icon-theme-name = Papirus-Dark
gtk-font-name = Noto Sans 10
gtk-cursor-theme-name = Adwaita
EOF
done
cat > "$HOME/.gtkrc-2.0" <<EOF
gtk-theme-name = "$THEME_NAME"
gtk-icon-theme-name = "Papirus-Dark"
gtk-font-name = "Noto Sans 10"
gtk-cursor-theme-name = "Adwaita"
EOF

# xfce4-terminal Everforest palette
mkdir -p "$HOME/.config/xfce4/terminal"
if [ -f "$HOME/.config/xfce4/terminal/terminalrc" ] && ! grep -q '0d1210' "$HOME/.config/xfce4/terminal/terminalrc" 2>/dev/null; then
    cp "$HOME/.config/xfce4/terminal/terminalrc" "$HOME/.config/xfce4/terminal/terminalrc.pre-darbs.bak"
fi
cat > "$HOME/.config/xfce4/terminal/terminalrc" <<'EOF'
[Configuration]
FontName=JetBrainsMono Nerd Font 11
MiscCursorShape=TERMINAL_CURSOR_SHAPE_BLOCK
MiscDefaultGeometry=90x24
MiscMenubarDefault=FALSE
MiscToolbarDefault=FALSE
ScrollingBar=TERMINAL_SCROLLBAR_NONE
BackgroundDarkness=1.000000
ColorForeground=#d3c6aa
ColorBackground=#0d1210
ColorCursor=#5a9e44
ColorBold=#d3c6aa
ColorPalette=#0d1210;#e67e80;#5a9e44;#dbbc7f;#83a598;#d699b6;#83c092;#d3c6aa;#5a9e44;#e67e80;#a7c080;#dbbc7f;#7fbbb3;#d699b6;#83c092;#d3c6aa
EOF

# xfconf XML
XFCONF_DIR="$HOME/.config/xfce4/xfconf/xfce-perchannel-xml"
mkdir -p "$XFCONF_DIR"
cat > "$XFCONF_DIR/xsettings.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="$THEME_NAME"/>
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="Noto Sans 10"/>
    <property name="CursorThemeName" type="string" value="Adwaita"/>
  </property>
</channel>
EOF
cat > "$XFCONF_DIR/xfwm4.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="theme" type="string" value="$THEME_NAME"/>
    <property name="title_alignment" type="string" value="center"/>
    <property name="use_compositing" type="bool" value="true"/>
  </property>
</channel>
EOF

# apply live if inside a desktop session
if command -v xfconf-query &>/dev/null && [ -n "$DISPLAY" ]; then
    xfconf-query -c xsettings -p /Net/ThemeName     -s "$THEME_NAME"  --create -t string
    xfconf-query -c xsettings -p /Net/IconThemeName -s "Papirus-Dark" --create -t string
    xfconf-query -c xfwm4     -p /general/theme     -s "$THEME_NAME"  --create -t string
fi

cat > "$HOME/.config/xfce4/helpers.rc" <<EOF
TerminalEmulator=xfce4-terminal
EOF

# picom / rofi / autostart from dotfiles
mkdir -p "$HOME/.config/picom" "$HOME/.config/rofi" "$HOME/.config/autostart"
[ -f "$DOT_DIR/picom/picom.conf" ] && cp "$DOT_DIR/picom/picom.conf" "$HOME/.config/picom/picom.conf"
[ -f "$DOT_DIR/rofi/config.rasi" ] && cp "$DOT_DIR/rofi/config.rasi" "$HOME/.config/rofi/config.rasi"
[ -d "$DOT_DIR/autostart" ] && cp "$DOT_DIR/autostart/"*.desktop "$HOME/.config/autostart/" 2>/dev/null || true

# -----------------------------
# WALLPAPERS
# -----------------------------
log "setting up wallpapers..."
mkdir -p "$HOME/wallpapers"
[ -d "$DOT_DIR/wallpapers" ] && cp -r --no-clobber "$DOT_DIR/wallpapers/." "$HOME/wallpapers/" 2>/dev/null
WALL="$HOME/wallpapers/0327.jpg"
if command -v xfconf-query &>/dev/null && [ -n "$DISPLAY" ] && [ -f "$WALL" ]; then
    xfconf-query -c xfce4-desktop -l 2>/dev/null | grep last-image | while read -r p; do
        xfconf-query -c xfce4-desktop -p "$p" -s "$WALL" 2>/dev/null || true
    done
    xfconf-query -c xfce4-desktop -l 2>/dev/null | grep image-style | while read -r p; do
        xfconf-query -c xfce4-desktop -p "$p" -s 3 2>/dev/null || true
    done
fi
sudo cp -f "$WALL" /usr/share/backgrounds/xfce/xfce-x.svg 2>/dev/null || true

# -----------------------------
# LIGHTDM GREETER
# -----------------------------
log "configuring lightdm greeter..."
sudo mkdir -p /usr/share/themes /etc/lightdm
[ -d "$HOME/.themes/$THEME_NAME" ] && sudo cp -r "$HOME/.themes/$THEME_NAME" /usr/share/themes/ 2>/dev/null
if [ -f "$DOT_DIR/lightdm-gtk-greeter.conf" ]; then
    sudo cp "$DOT_DIR/lightdm-gtk-greeter.conf" /etc/lightdm/lightdm-gtk-greeter.conf
else
    sudo tee /etc/lightdm/lightdm-gtk-greeter.conf > /dev/null <<EOF
[greeter]
theme-name = $THEME_NAME
icon-theme-name = Papirus-Dark
font-name = JetBrainsMono Nerd Font 12
background = /usr/share/backgrounds/xfce/xfce-x.svg
position = 50%,center 50%,center
clock-format = %A, %B %d   %H:%M
indicators = ~host;~spacer;~clock;~spacer;~session;~power
EOF
fi
if [ -f /etc/lightdm/lightdm.conf ]; then
    sudo sed -i 's/^#\?greeter-session=.*/greeter-session=lightdm-gtk-greeter/' /etc/lightdm/lightdm.conf
else
    sudo tee /etc/lightdm/lightdm.conf > /dev/null <<'EOF'
[Seat:*]
greeter-session=lightdm-gtk-greeter
EOF
fi

# -----------------------------
# DONE
# -----------------------------
log "darbs (BlackArch) installation complete!"
echo ""
echo -e "${BLUE}=====================================${RESET}"
echo " done! reboot into XFCE."
echo " Any packages that failed are noted above and in $LOGFILE"
echo " Installed groups: ${BA_GROUPS:-<none>}"
echo -e "${BLUE}=====================================${RESET}"
