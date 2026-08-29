#!/bin/bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

################################################################################
#                                                                              #
#  DARBS - Gentoo Linux                                                        #
#                                                                              #
#  Source-based port of darbs-artix.sh. Two big differences from Artix:        #
#                                                                              #
#   1. Package manager is Portage (emerge), atoms are category/name, and       #
#      many features are gated behind USE flags. Getting a USE flag wrong      #
#      here silently breaks things at runtime, not at install time.            #
#                                                                              #
#   2. WiFi/network ownership. Gentoo ships netifrc + dhcpcd by default and    #
#      lets wpa_supplicant / iwd / systemd-networkd all coexist. If more than  #
#      one of them touches the same interface you get a dead or flapping       #
#      connection. This script makes NetworkManager the SOLE owner and         #
#      disables every competitor -- see the NETWORK STACK section. The         #
#      switchover happens at the END so we never kill the connection that      #
#      the emerges themselves depend on.                                       #
#                                                                              #
#  Repo analogs:  AUR      -> GURU overlay                                     #
#                 BlackArch-> Pentoo overlay                                   #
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
echo "=== DARBS (Gentoo Linux) ==="

# not using set -e so one failed package doesn't kill the whole script

LOGFILE="$HOME/darbs.log"
exec > >(tee -a "$LOGFILE") 2>&1

# -----------------------------
# CONFIG
# -----------------------------
DOTFILES_REPO="https://github.com/CyberDiary2/dotfiles"
DOT_DIR="$HOME/.dotfiles"

# Optional behaviour, override from env:
#   FULL_WORLD_UPDATE=1  -> run a full `emerge -uDN @world` (can take hours)
#   USE_BINPKG=1         -> pull binary packages from the Gentoo binhost (much faster)
#   SKIP_OVERLAYS=1      -> don't add GURU/Pentoo overlays
#   SKIP_DWM=1           -> skip the suckless suite
FULL_WORLD_UPDATE="${FULL_WORLD_UPDATE:-0}"
USE_BINPKG="${USE_BINPKG:-1}"
SKIP_OVERLAYS="${SKIP_OVERLAYS:-0}"

# -----------------------------
# COLORS
# -----------------------------
GREEN="\e[32m"
BLUE="\e[34m"
RESET="\e[0m"

log() { echo -e "${GREEN}==>${RESET} $1"; }

# -----------------------------
# EMERGE OPTS
# -----------------------------
# --noreplace makes installs idempotent: an atom already at the selected version
#   is skipped instead of rebuilt, so reruns are cheap.
# --getbinpkg (optional) grabs prebuilt binaries from the official binhost.
EMERGE_OPTS=(--quiet-build=y --noreplace)
if [ "$USE_BINPKG" = "1" ]; then
    EMERGE_OPTS+=(--getbinpkg --binpkg-respect-use=y)
fi

# emerge_install: batch install, then retry individually on failure so one bad
# atom (missing keyword, blocked USE) doesn't sink the rest. Mirrors pacman_install.
emerge_install() {
    local to_install=("$@")
    [ ${#to_install[@]} -eq 0 ] && return 0
    if ! sudo emerge "${EMERGE_OPTS[@]}" "${to_install[@]}"; then
        log "Batch emerge failed, retrying atoms individually..."
        for atom in "${to_install[@]}"; do
            sudo emerge "${EMERGE_OPTS[@]}" "$atom" 2>/dev/null \
                || log "WARNING: failed to emerge $atom (skipping)"
        done
    fi
}

go_install() {
    local pkg="$1" bin
    bin="$(basename "${pkg%%@*}")"
    if command -v "$bin" &>/dev/null; then
        log "Skipping $bin (already installed)"
    else
        go install "$pkg"
    fi
}

pip_install() {
    local pkg="$1"
    if command -v pipx &>/dev/null; then
        pipx list 2>/dev/null | grep -q "$pkg" && { log "Skipping $pkg (pipx)"; return; }
        pipx install "$pkg" 2>/dev/null && return
    fi
    pip show "$pkg" &>/dev/null 2>&1 && { log "Skipping $pkg (pip)"; return; }
    pip install --user "$pkg" 2>/dev/null \
        || pip install --break-system-packages "$pkg" 2>/dev/null \
        || log "WARNING: failed to pip install $pkg"
}

# -----------------------------
# VERIFY GENTOO
# -----------------------------
if ! grep -qi 'gentoo' /etc/os-release 2>/dev/null; then
    echo "This script is for Gentoo Linux only. Use darbs-artix.sh for Artix."
    exit 1
fi

if ! command -v emerge &>/dev/null; then
    echo "ERROR: emerge not found. Is this a working Gentoo install?"
    exit 1
fi

# clock sanity (a wrong clock breaks TLS on rsync/https mirrors)
NOW_YEAR="$(date +%Y)"
if [ "$NOW_YEAR" -lt 2024 ] || [ "$NOW_YEAR" -gt 2100 ]; then
    echo "ERROR: system clock looks wrong: $(date)"
    exit 1
fi

# -----------------------------
# DETECT INIT SYSTEM (Gentoo = openrc or systemd)
# -----------------------------
INIT_SYS=""
if [ -d /run/systemd/system ] || [ "$(cat /proc/1/comm 2>/dev/null)" = "systemd" ]; then
    INIT_SYS="systemd"
elif command -v openrc &>/dev/null || command -v rc-update &>/dev/null || [ -d /run/openrc ]; then
    INIT_SYS="openrc"
else
    INIT_SYS="openrc"
    log "WARNING: could not detect init system, defaulting to openrc"
fi
echo -e "${BLUE}==> Detected init system: $INIT_SYS${RESET}"

# service helpers (openrc + systemd)
service_enable() {
    local svc="$1"
    case "$INIT_SYS" in
        openrc)  sudo rc-update add "$svc" default 2>/dev/null || true ;;
        systemd) sudo systemctl enable "$svc" 2>/dev/null || true ;;
    esac
}
service_start() {
    local svc="$1"
    case "$INIT_SYS" in
        openrc)  sudo rc-service "$svc" start 2>/dev/null || true ;;
        systemd) sudo systemctl start "$svc" 2>/dev/null || true ;;
    esac
}
service_disable() {
    # disable AND stop, so a competing daemon is gone now, not just next boot
    local svc="$1"
    case "$INIT_SYS" in
        openrc)
            sudo rc-update del "$svc" default 2>/dev/null || true
            sudo rc-service "$svc" stop 2>/dev/null || true
            ;;
        systemd)
            sudo systemctl disable --now "$svc" 2>/dev/null || true
            ;;
    esac
}
service_mask() {
    # systemd-only hard mask; on openrc just fall back to disable
    local svc="$1"
    case "$INIT_SYS" in
        systemd) sudo systemctl mask "$svc" 2>/dev/null || true ;;
        openrc)  service_disable "$svc" ;;
    esac
}

# -----------------------------
# EARLY CONNECTIVITY CHECK
# -----------------------------
# We do NOT touch the network stack yet -- whatever is currently working
# (netifrc + dhcpcd on the install medium, most likely) must stay up so the
# emerges below can run. The NetworkManager switchover is deferred to the end.
log "Checking network connectivity..."
if ! ping -c 1 -W 5 gentoo.org &>/dev/null; then
    echo ""
    echo "ERROR: no internet. Bring a connection up with your CURRENT tools, then rerun."
    echo "  Wired (netifrc):   sudo rc-service net.eth0 start   (or dhcpcd eth0)"
    echo "  WiFi (wpa_supp):   wpa_supplicant -B -i wlan0 -c <(wpa_passphrase SSID PASS); dhcpcd wlan0"
    echo "  WiFi (iwd):        iwctl station wlan0 connect SSID"
    echo ""
    echo "NetworkManager isn't installed yet, so nmtui isn't available on this first run."
    exit 1
fi
log "Internet connection confirmed."

# -----------------------------
# PORTAGE CONFIG: USE FLAGS + LICENSES (must be set BEFORE building)
# -----------------------------
# These are the flags that, if missing, cause the classic Gentoo "everything
# installed but WiFi is dead" situation. Written as additive drop-ins so we
# never clobber the user's make.conf or existing package.use.
log "Writing Portage USE/license drop-ins for a working NetworkManager+WiFi stack..."
sudo mkdir -p /etc/portage/package.use /etc/portage/package.license /etc/portage/package.accept_keywords

# wpa_supplicant WITHOUT dbus cannot be driven by NetworkManager -> silent WiFi
# failure. This single flag is the #1 Gentoo NM/WiFi gotcha.
sudo tee /etc/portage/package.use/darbs-network > /dev/null <<'EOF'
# darbs: NetworkManager needs a dbus-enabled wpa_supplicant to drive WiFi
net-wireless/wpa_supplicant dbus
# darbs: make sure NetworkManager itself is built with WiFi + a working config plugin
net-misc/networkmanager wifi -connection-sharing
EOF

# linux-firmware carries the WiFi chip firmware (Intel iwlwifi, realtek, brcm...).
# Without it most cards never even show up. It's license-gated.
sudo tee /etc/portage/package.license/darbs-firmware > /dev/null <<'EOF'
# darbs: allow redistributable firmware blobs (WiFi/GPU) and CPU microcode
sys-kernel/linux-firmware linux-fw-redistributable
sys-firmware/intel-microcode intel-ucode
EOF

# -----------------------------
# CPU MICROCODE + WIFI/GPU FIRMWARE
# -----------------------------
log "Installing firmware (WiFi depends on this) and CPU microcode..."
emerge_install sys-kernel/linux-firmware
CPU_VENDOR="$(grep -m1 '^vendor_id' /proc/cpuinfo | awk '{print $3}')"
case "$CPU_VENDOR" in
    GenuineIntel) emerge_install sys-firmware/intel-microcode ;;
    AuthenticAMD) log "AMD microcode ships inside linux-firmware (already installed)" ;;
    *)            log "Unknown CPU vendor ($CPU_VENDOR), skipping microcode" ;;
esac

# -----------------------------
# SYNC PORTAGE TREE (+ optional full world update)
# -----------------------------
log "Syncing Portage tree..."
sudo emerge --sync --quiet || sudo emerge-webrsync

if [ "$FULL_WORLD_UPDATE" = "1" ]; then
    log "Full @world update (this can take a long time on source builds)..."
    sudo emerge "${EMERGE_OPTS[@]}" -uDN @world || log "WARNING: @world update had failures"
else
    log "Skipping full @world update (set FULL_WORLD_UPDATE=1 to enable)."
fi

# -----------------------------
# OVERLAYS: GURU (AUR analog) + PENTOO (BlackArch analog)
# -----------------------------
if [ "$SKIP_OVERLAYS" != "1" ]; then
    log "Enabling GURU + Pentoo overlays..."
    emerge_install app-eselect/eselect-repository dev-vcs/git
    sudo eselect repository enable guru   2>/dev/null || log "WARNING: couldn't enable guru"
    sudo eselect repository enable pentoo 2>/dev/null || log "WARNING: couldn't enable pentoo (security tools limited)"
    sudo emerge --sync guru pentoo 2>/dev/null || log "WARNING: overlay sync had issues"

    # Pentoo tools are mostly ~amd64 (testing). Rather than a blanket unmask
    # (dangerous), unmask the security category paths we actually pull from.
    sudo tee /etc/portage/package.accept_keywords/darbs-pentoo > /dev/null <<'EOF'
# darbs: allow testing keywords for Pentoo/GURU security tooling
*/*::pentoo ~amd64
EOF
else
    log "SKIP_OVERLAYS=1 set -- security tool coverage will be limited to the main tree."
fi

# -----------------------------
# BASE SYSTEM + XFCE
# -----------------------------
log "Installing XFCE and core desktop packages..."
emerge_install \
    xfce-base/xfce4-meta \
    xfce-base/xfce4-session \
    x11-terms/xfce4-terminal \
    xfce-extra/xfce4-whiskermenu-plugin \
    xfce-extra/xfce4-pulseaudio-plugin \
    xfce-extra/xfce4-notifyd \
    xfce-extra/xfce4-power-manager \
    xfce-extra/xfce4-weather-plugin \
    xfce-extra/xfce4-systemload-plugin \
    x11-misc/lightdm \
    x11-misc/lightdm-gtk-greeter \
    net-misc/networkmanager \
    gnome-extra/nm-applet \
    app-shells/bash-completion \
    app-misc/tmux \
    x11-misc/wmctrl \
    net-misc/curl \
    net-misc/wget \
    app-arch/unzip \
    app-arch/zip \
    app-arch/p7zip \
    app-arch/unrar \
    app-arch/file-roller \
    dev-python/pip \
    app-editors/neovim \
    sys-process/htop \
    app-text/tree \
    net-misc/rsync \
    www-client/firefox \
    media-gfx/flameshot \
    app-misc/fastfetch \
    app-office/libreoffice \
    mail-client/thunderbird \
    app-misc/ranger \
    sci-calculators/qalculate-gtk \
    app-office/gnucash \
    media-sound/rhythmbox \
    media-gfx/inkscape \
    app-admin/keepassxc \
    x11-misc/copyq \
    x11-misc/redshift \
    x11-wm/picom \
    x11-themes/papirus-icon-theme \
    x11-misc/rofi \
    app-admin/conky \
    dev-libs/libsass \
    app-misc/calcurse \
    app-text/texmaker \
    media-video/pipewire \
    media-video/wireplumber \
    media-sound/pavucontrol \
    media-sound/alsa-utils \
    net-wireless/bluez \
    net-wireless/blueman \
    net-print/cups \
    net-print/cups-pdf \
    net-print/system-config-printer \
    app-text/ghostscript-gpl \
    app-laptop/tlp \
    media-fonts/noto \
    media-fonts/noto-emoji \
    media-fonts/noto-cjk \
    media-fonts/dejavu \
    media-fonts/liberation-fonts \
    media-video/mpv \
    media-video/vlc \
    media-gfx/imv \
    app-text/zathura \
    app-text/zathura-pdf-mupdf \
    app-containers/docker \
    app-containers/docker-compose

# Xorg. On Gentoo the drivers actually built come from VIDEO_CARDS in make.conf.
# Warn (don't silently guess) if it's unset, since that's a common "X won't start"
# cause -- but it's the user's hardware call, not ours to force.
if ! grep -q '^VIDEO_CARDS' /etc/portage/make.conf 2>/dev/null; then
    log "WARNING: VIDEO_CARDS is not set in make.conf. Set it for your GPU"
    log "         (e.g. VIDEO_CARDS=\"intel\" / \"amdgpu radeonsi\" / \"nvidia\") then re-emerge xorg-drivers."
fi
emerge_install x11-base/xorg-server x11-base/xorg-drivers x11-apps/xrandr x11-apps/xsetroot

# TeX Live is huge on a source build. Guard it hard.
if command -v tex &>/dev/null; then
    log "Skipping TeX Live (tex already present)"
else
    log "Installing TeX Live (large; set up once)..."
    emerge_install app-text/texlive
fi

# -----------------------------
# ENABLE DESKTOP SERVICES (network handled separately, at the end)
# -----------------------------
log "Enabling desktop services..."
service_enable bluetooth
service_enable cupsd 2>/dev/null || service_enable cups
service_enable tlp
service_enable docker
# add user to docker group so docker runs without sudo
getent group docker &>/dev/null && sudo usermod -aG docker "$USER" 2>/dev/null || true

# display manager: make lightdm the only one enabled
for dm in sddm gdm lxdm xdm; do service_disable "$dm"; done
# lightdm's OpenRC service is 'display-manager' with DISPLAYMANAGER set, or 'xdm';
# on systemd it's display-manager.service. Handle both.
if [ "$INIT_SYS" = "openrc" ]; then
    if [ -f /etc/conf.d/display-manager ]; then
        sudo sed -i 's/^DISPLAYMANAGER=.*/DISPLAYMANAGER="lightdm"/' /etc/conf.d/display-manager
        service_enable display-manager
    else
        # older setups use /etc/conf.d/xdm
        sudo sed -i 's/^DISPLAYMANAGER=.*/DISPLAYMANAGER="lightdm"/' /etc/conf.d/xdm 2>/dev/null || true
        service_enable xdm
    fi
else
    service_enable lightdm
fi

# make lightdm use the gtk greeter
sudo mkdir -p /etc/lightdm
if [ -f /etc/lightdm/lightdm.conf ]; then
    sudo sed -i 's/^#\?greeter-session=.*/greeter-session=lightdm-gtk-greeter/' /etc/lightdm/lightdm.conf
else
    sudo tee /etc/lightdm/lightdm.conf > /dev/null <<'LIGHTDMEOF'
[Seat:*]
greeter-session=lightdm-gtk-greeter
LIGHTDMEOF
fi

# -----------------------------
# SECURITY TOOLS (main tree + Pentoo/GURU overlays)
# -----------------------------
# NOTE ON COVERAGE: Gentoo does not have a one-to-one BlackArch equivalent, so
# this list is the intersection of "useful" and "actually packaged for Gentoo".
# Tools not in any overlay are covered below via Go (go_install) and pip
# (pip_install), which are language-native and distro-agnostic. Anything still
# missing (e.g. burpsuite, ghidra) is a manual download -- noted at the end.
log "Installing security tools available in tree / overlays..."
emerge_install \
    net-analyzer/nmap \
    net-analyzer/sqlmap \
    net-analyzer/nikto \
    net-analyzer/gobuster \
    net-analyzer/masscan \
    net-analyzer/tcpdump \
    net-analyzer/wireshark \
    net-analyzer/hydra \
    net-analyzer/netcat \
    app-crypt/johntheripper \
    app-crypt/hashcat \
    net-analyzer/theharvester \
    net-analyzer/dnsenum \
    net-analyzer/dnsrecon \
    net-analyzer/fierce \
    net-wireless/aircrack-ng \
    net-analyzer/ettercap \
    net-wireless/kismet \
    net-analyzer/metasploit \
    net-analyzer/hashid \
    net-analyzer/wafw00f \
    net-analyzer/sslscan \
    net-analyzer/testssl \
    app-forensics/binwalk \
    app-forensics/foremost \
    app-forensics/sleuthkit \
    dev-debug/radare2 \
    media-gfx/steghide \
    media-libs/exiftool \
    net-proxy/mitmproxy \
    net-misc/proxychains-ng \
    www-client/chromium \
    dev-vcs/git

# -----------------------------
# DEV / LANGUAGE TOOLCHAINS
# -----------------------------
log "Installing language toolchains and dev tools..."
emerge_install \
    dev-lang/go \
    dev-lang/rust-bin \
    net-libs/nodejs \
    app-shells/zoxide \
    dev-vcs/lazygit \
    app-shells/starship \
    app-shells/fzf \
    sys-apps/ripgrep \
    sys-apps/fd \
    sys-apps/bat \
    app-misc/jq \
    sys-process/btop \
    sys-process/lsof \
    dev-debug/strace \
    net-dns/bind-tools \
    sys-apps/net-tools \
    sys-apps/inetutils \
    sys-apps/ncdu \
    app-admin/pipx

# -----------------------------
# GO TOOLS (identical to Artix -- language-native)
# -----------------------------
log "Installing Go tools..."
export GOPATH="$HOME/go"
export PATH="$PATH:$HOME/go/bin"
go_install github.com/tomnomnom/waybackurls@latest
go_install github.com/tomnomnom/httprobe@latest
go_install github.com/tomnomnom/gf@latest
go_install github.com/tomnomnom/assetfinder@latest
go_install github.com/projectdiscovery/subfinder/v2/cmd/subfinder@latest
go_install github.com/projectdiscovery/katana/cmd/katana@latest
go_install github.com/hahwul/dalfox/v2@latest
go_install github.com/projectdiscovery/naabu/v2/cmd/naabu@latest
go_install github.com/sensepost/gowitness@latest
go_install github.com/projectdiscovery/dnsx/cmd/dnsx@latest
go_install github.com/projectdiscovery/httpx/cmd/httpx@latest
go_install github.com/projectdiscovery/nuclei/v2/cmd/nuclei@latest
go_install github.com/lc/gau/v2/cmd/gau@latest
go_install github.com/hakluke/hakrawler@latest
go_install github.com/projectdiscovery/interactsh/cmd/interactsh-client@latest
go_install github.com/projectdiscovery/notify/cmd/notify@latest
go_install github.com/projectdiscovery/shuffledns/cmd/shuffledns@latest
go_install github.com/projectdiscovery/chaos-client/cmd/chaos@latest
go_install github.com/tomnomnom/anew@latest
go_install github.com/tomnomnom/qsreplace@latest
go_install github.com/tomnomnom/unfurl@latest
go_install github.com/tomnomnom/meg@latest
go_install github.com/dwisiswant0/crlfuzz/cmd/crlfuzz@latest
go_install github.com/devploit/nomore403@latest

# -----------------------------
# PIP SECURITY TOOLS
# -----------------------------
log "Installing pip security tools..."
pip_install uro
pip_install corscanner
pip_install jwt_tool
pip_install s3scanner
pip_install dirsearch
pip_install wfuzz
pip_install arjun

# -----------------------------
# PRODUCTIVITY EXTRAS
# -----------------------------
log "Installing productivity extras..."
emerge_install \
    app-misc/anki \
    app-office/xournalpp \
    media-gfx/gimp \
    app-misc/syncthing \
    app-text/pandoc-bin

# initialize rust default toolchain if rustup route is used
if command -v rustup &>/dev/null && ! rustup show active-toolchain &>/dev/null; then
    rustup default stable || log "WARNING: rustup default stable failed"
fi

################################################################################
#                                                                              #
#  NETWORK STACK: SINGLE OWNER (this is the WiFi-conflict fix)                  #
#                                                                              #
#  Done near the END on purpose: everything above needed the pre-existing      #
#  connection (netifrc/dhcpcd from the install) to stay up. Now we hand the    #
#  interfaces to NetworkManager and tear down every competitor so exactly ONE  #
#  daemon owns WiFi.                                                            #
#                                                                              #
################################################################################
log "Migrating to NetworkManager as the sole network owner..."

# 1) NetworkManager config: keyfile plugin, and pin the WiFi backend to
#    wpa_supplicant (the one we built with dbus). Pinning it prevents NM from
#    also probing iwd and two backends racing for the radio.
sudo mkdir -p /etc/NetworkManager/conf.d
sudo tee /etc/NetworkManager/conf.d/darbs.conf > /dev/null <<'EOF'
[main]
plugins=keyfile
# pin the WiFi backend so iwd and wpa_supplicant never fight over the radio
[device]
wifi.backend=wpa_supplicant
EOF

# 2) Kill the competitors.
if [ "$INIT_SYS" = "openrc" ]; then
    # netifrc: remove every per-interface net.* service from the default runlevel
    # EXCEPT net.lo (loopback, which must stay). These are what fight NM on WiFi.
    for svc in /etc/init.d/net.*; do
        name="$(basename "$svc")"
        [ "$name" = "net.lo" ] && continue
        [ -e "$svc" ] || continue
        log "  disabling netifrc service: $name"
        service_disable "$name"
    done
    # standalone dhcpcd: NM runs its own DHCP, a second dhcpcd flaps routes/leases
    service_disable dhcpcd
    # standalone wpa_supplicant: NM launches its own instance on demand
    service_disable wpa_supplicant
    # iwd (if it was ever enabled) -- we pinned wpa_supplicant as the backend
    service_disable iwd
else
    # systemd: NM vs systemd-networkd is the classic double-owner. Mask networkd.
    service_mask systemd-networkd.service
    service_mask systemd-networkd.socket
    # standalone wpa_supplicant@.service / iwd would double-drive the radio
    service_disable wpa_supplicant.service
    service_disable iwd.service
fi

# 3) Enable + start the one owner.
service_enable NetworkManager
service_start NetworkManager
sleep 3

# 4) Verify NM actually manages a device and we still have a route. If NM came
#    up but sees no managed WiFi, that's almost always the wpa_supplicant dbus
#    flag or missing firmware -- both handled above, so surface it loudly.
if command -v nmcli &>/dev/null; then
    log "NetworkManager device status:"
    nmcli -t -f DEVICE,TYPE,STATE device 2>/dev/null | sed 's/^/    /'
    if ! nmcli -t -f TYPE,STATE device 2>/dev/null | grep -q '^wifi:'; then
        log "NOTE: no WiFi device shown by NM. If you have a WiFi card, check:"
        log "      - net-wireless/wpa_supplicant was built with USE=dbus (this script set it)"
        log "      - sys-kernel/linux-firmware is installed and your kernel loads the driver"
        log "      - your kernel has CONFIG_CFG80211 / the right WiFi driver enabled"
    fi
    if ! ping -c 1 -W 5 gentoo.org &>/dev/null; then
        log "WARNING: no route after NM switchover. Connect with: nmtui  (or nmcli dev wifi connect SSID password PASS)"
    else
        log "Connectivity confirmed under NetworkManager."
    fi
fi

# =============================================================================
# From here down: dotfiles + theming. These are desktop-level and identical to
# the Artix darbs script (same Everforest 'darbs' identity), so they are ported
# verbatim apart from paths.
# =============================================================================

# -----------------------------
# CLONE DOTFILES
# -----------------------------
log "Cloning dotfiles..."
if [ ! -d "$DOT_DIR" ]; then
    git clone "$DOTFILES_REPO" "$DOT_DIR"
else
    log "Dotfiles already exist, pulling latest..."
    git -C "$DOT_DIR" pull
fi

# -----------------------------
# BASHRC
# -----------------------------
if grep -q 'DARBS_CONFIGURED' "$HOME/.bashrc" 2>/dev/null; then
    log "Bashrc already configured, skipping."
else
    log "Setting up bashrc..."
    [ -f "$DOT_DIR/bashrc" ] && cp "$DOT_DIR/bashrc" "$HOME/.bashrc"
    echo 'export PATH=$PATH:$HOME/go/bin:$HOME/.local/bin' >> "$HOME/.bashrc"
    echo '# DARBS_CONFIGURED' >> "$HOME/.bashrc"
fi

# -----------------------------
# NANORC / TMUX
# -----------------------------
[ -f "$DOT_DIR/nanorc.nanorc" ] && cp "$DOT_DIR/nanorc.nanorc" "$HOME/.nanorc"
[ -f "$DOT_DIR/tmux-help.txt" ] && cp "$DOT_DIR/tmux-help.txt" "$HOME/.tmux-help.txt"
if [ -f "$SCRIPT_DIR/.tmux.conf" ]; then
    cp "$SCRIPT_DIR/.tmux.conf" "$HOME/.tmux.conf"
elif [ -f "$DOT_DIR/.tmux.conf" ]; then
    cp "$DOT_DIR/.tmux.conf" "$HOME/.tmux.conf"
fi

# -----------------------------
# GTK THEME (Everforest)
# -----------------------------
if [ -d "$HOME/.themes/Everforest-Green-Dark" ]; then
    log "Everforest theme already installed, skipping."
else
    log "Installing Everforest GTK theme..."
    emerge_install dev-libs/libsass  # provides sassc build dep on Gentoo
    mkdir -p "$HOME/.themes"
    rm -rf /tmp/everforest
    git clone --depth 1 https://github.com/Fausto-Korpsvart/Everforest-GTK-Theme.git /tmp/everforest \
        && /tmp/everforest/themes/install.sh -c dark -t green -d "$HOME/.themes" \
        || log "WARNING: Everforest install failed"
    rm -rf /tmp/everforest
fi

# -----------------------------
# THEMING / RICING (darbs Everforest -- identical to Artix)
# -----------------------------
log "Applying darbs Everforest theme..."
mkdir -p "$HOME/.config/gtk-3.0"
cat > "$HOME/.config/gtk-3.0/settings.ini" <<'EOF'
[Settings]
gtk-theme-name = Everforest-Green-Dark
gtk-icon-theme-name = Papirus-Dark
gtk-font-name = Noto Sans 10
gtk-cursor-theme-name = Adwaita
gtk-cursor-theme-size = 0
gtk-xft-antialias = 1
gtk-xft-hinting = 1
gtk-xft-hintstyle = hintslight
gtk-xft-rgba = rgb
EOF

cat > "$HOME/.gtkrc-2.0" <<'EOF'
gtk-theme-name = "Everforest-Green-Dark"
gtk-icon-theme-name = "Papirus-Dark"
gtk-font-name = "Noto Sans 10"
gtk-cursor-theme-name = "Adwaita"
gtk-cursor-theme-size = 0
EOF

mkdir -p "$HOME/.config/gtk-4.0"
cat > "$HOME/.config/gtk-4.0/settings.ini" <<'EOF'
[Settings]
gtk-theme-name = Everforest-Green-Dark
gtk-icon-theme-name = Papirus-Dark
gtk-font-name = Noto Sans 10
gtk-cursor-theme-name = Adwaita
EOF

# xfce4-terminal darbs Everforest palette
mkdir -p "$HOME/.config/xfce4/terminal"
if [ -f "$HOME/.config/xfce4/terminal/terminalrc" ] && ! grep -q '0d1210' "$HOME/.config/xfce4/terminal/terminalrc" 2>/dev/null; then
    cp "$HOME/.config/xfce4/terminal/terminalrc" "$HOME/.config/xfce4/terminal/terminalrc.pre-darbs.bak"
fi
cat > "$HOME/.config/xfce4/terminal/terminalrc" <<'EOF'
[Configuration]
FontName=JetBrainsMono Nerd Font 11
MiscAlwaysShowTabs=FALSE
MiscBell=FALSE
MiscBordersDefault=TRUE
MiscCursorBlinks=FALSE
MiscCursorShape=TERMINAL_CURSOR_SHAPE_BLOCK
MiscDefaultGeometry=90x24
MiscMenubarDefault=FALSE
MiscToolbarDefault=FALSE
MiscConfirmClose=TRUE
ScrollingBar=TERMINAL_SCROLLBAR_NONE
BackgroundDarkness=1.000000
ColorForeground=#d3c6aa
ColorBackground=#0d1210
ColorCursor=#5a9e44
ColorCursorForeground=#0d1210
ColorBold=#d3c6aa
ColorPalette=#0d1210;#e67e80;#5a9e44;#dbbc7f;#83a598;#d699b6;#83c092;#d3c6aa;#5a9e44;#e67e80;#a7c080;#dbbc7f;#7fbbb3;#d699b6;#83c092;#d3c6aa
EOF
log "xfce4-terminal Everforest color scheme written."

# xfconf XML (written directly so it survives without a live session)
XFCONF_DIR="$HOME/.config/xfce4/xfconf/xfce-perchannel-xml"
mkdir -p "$XFCONF_DIR"
cat > "$XFCONF_DIR/xsettings.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Everforest-Green-Dark"/>
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
  </property>
  <property name="Xft" type="empty">
    <property name="Antialias" type="int" value="1"/>
    <property name="Hinting" type="int" value="1"/>
    <property name="HintStyle" type="string" value="hintslight"/>
    <property name="RGBA" type="string" value="rgb"/>
    <property name="DPI" type="int" value="-1"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="Noto Sans 10"/>
    <property name="MonospaceFontName" type="string" value="Noto Sans Mono 10"/>
    <property name="CursorThemeName" type="string" value="Adwaita"/>
    <property name="CursorThemeSize" type="int" value="0"/>
    <property name="DecorationLayout" type="string" value="menu:minimize,maximize,close"/>
  </property>
</channel>
EOF
cat > "$XFCONF_DIR/xfwm4.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="theme" type="string" value="Everforest-Green-Dark"/>
    <property name="title_font" type="string" value="Noto Sans Bold 9"/>
    <property name="title_alignment" type="string" value="center"/>
    <property name="button_layout" type="string" value="CMH|"/>
    <property name="use_compositing" type="bool" value="true"/>
  </property>
</channel>
EOF

# apply live if inside a session
if command -v xfconf-query &>/dev/null && [ -n "$DISPLAY" ]; then
    xfconf-query -c xsettings -p /Net/ThemeName      -s "Everforest-Green-Dark" --create -t string
    xfconf-query -c xsettings -p /Net/IconThemeName  -s "Papirus-Dark"          --create -t string
    xfconf-query -c xsettings -p /Gtk/FontName       -s "Noto Sans 10"          --create -t string
    xfconf-query -c xfwm4     -p /general/theme      -s "Everforest-Green-Dark" --create -t string
fi

# picom / rofi / autostart from dotfiles
mkdir -p "$HOME/.config/picom" "$HOME/.config/rofi" "$HOME/.config/autostart"
[ -f "$DOT_DIR/picom/picom.conf" ] && cp "$DOT_DIR/picom/picom.conf" "$HOME/.config/picom/picom.conf"
[ -f "$DOT_DIR/rofi/config.rasi" ] && cp "$DOT_DIR/rofi/config.rasi" "$HOME/.config/rofi/config.rasi"
[ -d "$DOT_DIR/autostart" ] && cp "$DOT_DIR/autostart/"*.desktop "$HOME/.config/autostart/" 2>/dev/null || true

# -----------------------------
# WALLPAPERS
# -----------------------------
log "Setting up wallpapers..."
mkdir -p "$HOME/wallpapers"
if [ -d "$DOT_DIR/wallpapers" ]; then
    cp -r --no-clobber "$DOT_DIR/wallpapers/." "$HOME/wallpapers/"
fi
WALL="$HOME/wallpapers/0327.jpg"
if command -v xfconf-query &>/dev/null && [ -n "$DISPLAY" ]; then
    xfconf-query -c xfce4-desktop -l 2>/dev/null | grep last-image | while read -r path; do
        xfconf-query -c xfce4-desktop -p "$path" -s "$WALL" 2>/dev/null || true
    done
fi
sudo mkdir -p /usr/share/backgrounds/xfce
sudo cp -f "$WALL" /usr/share/backgrounds/xfce/xfce-x.svg 2>/dev/null || true

# -----------------------------
# LIGHTDM GREETER THEME
# -----------------------------
log "Configuring LightDM greeter (Everforest)..."
sudo mkdir -p /usr/share/themes
[ -d "$HOME/.themes/Everforest-Green-Dark" ] && sudo cp -r "$HOME/.themes/Everforest-Green-Dark" /usr/share/themes/
if [ -f "$DOT_DIR/lightdm-gtk-greeter.conf" ]; then
    sudo cp "$DOT_DIR/lightdm-gtk-greeter.conf" /etc/lightdm/lightdm-gtk-greeter.conf
else
    sudo tee /etc/lightdm/lightdm-gtk-greeter.conf > /dev/null <<'GREETEREOF'
[greeter]
theme-name = Everforest-Green-Dark
icon-theme-name = Papirus-Dark
font-name = JetBrainsMono Nerd Font 12
background = /usr/share/backgrounds/xfce/xfce-x.svg
user-background = false
position = 50%,center 50%,center
clock-format = %A, %B %d   %H:%M
indicators = ~host;~spacer;~clock;~spacer;~session;~power
GREETEREOF
fi

# gf patterns
mkdir -p "$HOME/.gf"
if [ ! "$(ls -A "$HOME/.gf" 2>/dev/null)" ]; then
    git clone --depth 1 https://github.com/1ndianl33t/Gf-Patterns /tmp/gf-patterns 2>/dev/null \
        && cp /tmp/gf-patterns/*.json "$HOME/.gf/" && rm -rf /tmp/gf-patterns
fi

# -----------------------------
# SUCKLESS SUITE (dwm / st / dmenu / dwmblocks) -- LARBS keybindings
# -----------------------------
if [ "${SKIP_DWM:-0}" != "1" ]; then
    log "Installing suckless suite (dwm + st + dmenu + dwmblocks)..."
    emerge_install \
        sys-devel/gcc sys-devel/make \
        x11-libs/libX11 x11-libs/libXft x11-libs/libXinerama \
        media-libs/freetype media-libs/fontconfig \
        x11-apps/xsetroot x11-apps/setxkbmap x11-apps/xrdb \
        x11-wm/picom x11-misc/dunst x11-libs/libnotify \
        media-gfx/feh x11-misc/xwallpaper x11-misc/xclip x11-misc/xdotool x11-misc/xcape \
        media-fonts/terminus-font media-fonts/nerd-fonts

    build_suckless() {
        local name="$1" url="$2" src="$DOT_DIR/$name"
        if [ -d "$src" ]; then
            log "Building $name from your dotfiles ($src)"
        else
            log "Cloning $name from Luke Smith's fork..."
            git clone --depth 1 "$url" "$src" || { log "WARNING: clone $name failed"; return 1; }
        fi
        [ -f "$src/config.def.h" ] && [ ! -f "$src/config.h" ] && cp "$src/config.def.h" "$src/config.h"
        ( cd "$src" && make clean && make && sudo make install ) \
            && log "$name installed" || log "WARNING: build/install of $name failed"
    }
    build_suckless dwm       "https://github.com/LukeSmithxyz/dwm"
    build_suckless st        "https://github.com/LukeSmithxyz/st"
    build_suckless dmenu     "https://github.com/LukeSmithxyz/dmenu"
    build_suckless dwmblocks "https://github.com/LukeSmithxyz/dwmblocks"

    log "Fetching LARBS helper scripts (voidrice)..."
    if git clone --depth 1 https://github.com/LukeSmithxyz/voidrice /tmp/voidrice 2>/dev/null; then
        mkdir -p "$HOME/.local/bin"
        [ -d /tmp/voidrice/.local/bin ] && cp -rn /tmp/voidrice/.local/bin/. "$HOME/.local/bin/" 2>/dev/null || true
        chmod -R +x "$HOME/.local/bin" 2>/dev/null || true
        rm -rf /tmp/voidrice
    fi

    # darbs Everforest X resources (dwm + st read colors from here)
    mkdir -p "$HOME/.config/x11"
    cat > "$HOME/.config/x11/xresources" <<'XRESOURCES'
! darbs Everforest (dark) -- shared by dwm and st
*.background:   #0d1210
*.foreground:   #d3c6aa
*.cursorColor:  #5a9e44
*.color0:       #0d1210
*.color8:       #5a9e44
*.color1:       #e67e80
*.color9:       #e67e80
*.color2:       #5a9e44
*.color10:      #a7c080
*.color3:       #dbbc7f
*.color11:      #dbbc7f
*.color4:       #83a598
*.color12:      #7fbbb3
*.color5:       #d699b6
*.color13:      #d699b6
*.color6:       #83c092
*.color14:      #83c092
*.color7:       #d3c6aa
*.color15:      #d3c6aa
XRESOURCES

    sudo tee /usr/local/bin/darbs-dwm-session > /dev/null <<'DWMSESSION'
#!/bin/sh
# darbs: dwm session with LARBS environment
exec >"$HOME/.dwm-session.log" 2>&1
echo "darbs dwm session start: $(date)"
export PATH="$HOME/.local/bin:$HOME/.local/bin/statusbar:$PATH"
export TERMINAL="st"
export EDITOR="${EDITOR:-nano}"
command -v firefox >/dev/null 2>&1 && export BROWSER="firefox"
[ -f "$HOME/.config/x11/xresources" ] && xrdb -merge "$HOME/.config/x11/xresources" 2>/dev/null
setxkbmap -option caps:escape 2>/dev/null &
xset r rate 300 50 2>/dev/null &
if [ -f "$HOME/wallpapers/0327.jpg" ]; then
    if command -v xwallpaper >/dev/null 2>&1; then
        xwallpaper --zoom "$HOME/wallpapers/0327.jpg" &
    else
        feh --bg-fill "$HOME/wallpapers/0327.jpg" &
    fi
fi
command -v picom     >/dev/null 2>&1 && picom &
command -v dunst     >/dev/null 2>&1 && dunst &
command -v dwmblocks >/dev/null 2>&1 && dwmblocks &
if command -v dwm >/dev/null 2>&1; then exec dwm
elif command -v st >/dev/null 2>&1; then exec st
elif command -v xterm >/dev/null 2>&1; then exec xterm
else exec sh -c 'sleep 5'; fi
DWMSESSION
    sudo chmod +x /usr/local/bin/darbs-dwm-session

    if command -v dwm >/dev/null 2>&1; then
        sudo mkdir -p /usr/share/xsessions
        sudo tee /usr/share/xsessions/dwm.desktop > /dev/null <<'DWMDESKTOP'
[Desktop Entry]
Name=dwm
Comment=Dynamic Window Manager (LARBS keybindings)
Exec=/usr/local/bin/darbs-dwm-session
Type=XSession
DWMDESKTOP
        log "dwm session installed. Pick 'dwm' from the LightDM session menu."
    else
        sudo rm -f /usr/share/xsessions/dwm.desktop 2>/dev/null || true
        log "WARNING: dwm did not build; dwm login session not registered."
    fi
fi  # end suckless

# -----------------------------
# FINISH
# -----------------------------
log "DARBS Gentoo installation complete!"
echo -e "${BLUE}"
echo "==================================================================="
echo " DONE! Reboot, then pick XFCE or dwm from the login session menu."
echo " Init system: $INIT_SYS"
echo ""
echo " NETWORK: NetworkManager is now the SOLE owner. netifrc/dhcpcd/"
echo "          standalone wpa_supplicant/iwd were disabled to avoid"
echo "          WiFi conflicts. Manage WiFi with nmtui or nm-applet."
echo ""
echo " Not packaged for Gentoo (install manually if needed): burpsuite,"
echo " ghidra, bloodhound, obsidian, vscodium. Everything else is in the"
echo " tree, the GURU/Pentoo overlays, or was installed via go/pip."
echo "==================================================================="
echo -e "${RESET}"
