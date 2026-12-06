#!/bin/bash

################################################################################
#                                                                              #
#  DARBS (Xubuntu) - Kali tool repo                                            #
#                                                                              #
#  Adds the Kali rolling repository to a Xubuntu/Ubuntu system and installs a  #
#  large Kali tool metapackage -- the closest apt equivalent to "most of       #
#  BlackArch" (BlackArch itself is Arch-only and cannot run on Ubuntu).        #
#                                                                              #
#  ########################  READ THIS FIRST  ##########################       #
#  Mixing Kali (Debian-testing based) packages into Ubuntu is INHERENTLY       #
#  RISKY. If a Kali tool pulls in a newer core library (libc, etc.) as a       #
#  dependency, it can drag in a cascade that breaks your system. APT pinning    #
#  below keeps Ubuntu's own packages preferred and limits Kali to tools, but   #
#  it cannot make this 100% safe.                                              #
#                                                                              #
#  RUN THIS ON A DISPOSABLE INSTALL OR A VM SNAPSHOT YOU CAN ROLL BACK.         #
#  Do not run it on a machine you cannot afford to reinstall.                  #
#  #####################################################################       #
#                                                                              #
#  Env vars:                                                                   #
#    KALI_METAPACKAGE   which metapackage to install                           #
#                       (default: kali-linux-large)                            #
#                       others: kali-linux-default (~600 tools, smaller),      #
#                               kali-linux-everything (everything, enormous)   #
#    FORCE=1            skip the typed confirmation prompt                      #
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
echo "=== DARBS Xubuntu - Kali tool repo ==="

# not using set -e: one failed tool shouldn't abort the whole install

export DEBIAN_FRONTEND=noninteractive

LOGFILE="$HOME/darbs-xubuntu-kali.log"
exec > >(tee -a "$LOGFILE") 2>&1

KALI_METAPACKAGE="${KALI_METAPACKAGE:-kali-linux-large}"
FORCE="${FORCE:-0}"

KEYRING="/usr/share/keyrings/kali-archive-keyring.gpg"
SOURCE_LIST="/etc/apt/sources.list.d/kali.list"
PIN_FILE="/etc/apt/preferences.d/kali-pin"

GREEN="\e[32m"
BLUE="\e[34m"
YELLOW="\e[33m"
RED="\e[31m"
RESET="\e[0m"

log()  { echo -e "${GREEN}==>${RESET} $1"; }
warn() { echo -e "${YELLOW}==>${RESET} $1"; }
err()  { echo -e "${RED}==>${RESET} $1"; }

# -----------------------------
# SANITY: must be an Ubuntu/Debian apt system
# -----------------------------
if ! command -v apt-get &>/dev/null; then
    err "This system has no apt. This script is for Xubuntu/Ubuntu only."
    exit 1
fi

DISTRO_ID="$(. /etc/os-release 2>/dev/null && echo "$ID")"
log "Detected distro: ${DISTRO_ID:-unknown}"

# -----------------------------
# BIG SCARY CONFIRMATION
# -----------------------------
echo -e "${RED}"
echo "############################################################"
echo "#  WARNING                                                 #"
echo "#                                                          #"
echo "#  This adds the Kali rolling repo to your Ubuntu system   #"
echo "#  and installs: ${KALI_METAPACKAGE}"
echo "#                                                          #"
echo "#  This CAN break the system if a tool pulls Kali core     #"
echo "#  libraries. Only do this on a VM snapshot or a box you   #"
echo "#  can reinstall. It will also download many GB.           #"
echo "############################################################"
echo -e "${RESET}"

if [ "$FORCE" != "1" ]; then
    read -r -p "Type exactly 'I UNDERSTAND' to continue: " CONFIRM
    if [ "$CONFIRM" != "I UNDERSTAND" ]; then
        err "Aborted. (run with FORCE=1 to skip this prompt)"
        exit 1
    fi
fi

# -----------------------------
# PREREQS
# -----------------------------
log "Installing prerequisites..."
sudo apt-get update -qq
sudo apt-get install -y wget gnupg ca-certificates || { err "could not install prereqs"; exit 1; }

# -----------------------------
# KALI ARCHIVE KEY
# -----------------------------
log "Adding Kali archive signing key..."
if ! wget -qO - https://archive.kali.org/archive-key.asc | sudo gpg --dearmor -o "$KEYRING"; then
    err "Failed to fetch/import the Kali archive key. Aborting before touching apt sources."
    exit 1
fi
sudo chmod 0644 "$KEYRING"

# -----------------------------
# KALI SOURCE (signed-by the keyring above)
# -----------------------------
log "Adding Kali rolling source: $SOURCE_LIST"
echo "deb [signed-by=$KEYRING] http://http.kali.org/kali kali-rolling main contrib non-free non-free-firmware" \
    | sudo tee "$SOURCE_LIST" > /dev/null

# -----------------------------
# APT PINNING  (the safety net)
# -----------------------------
# Priority 50 (<100) means: Kali packages are installed ONLY when explicitly
# requested or pulled in as a dependency, and are NEVER preferred over an
# Ubuntu package for normal upgrades. Your base system keeps coming from Ubuntu.
log "Pinning Kali to low priority so Ubuntu stays the base system..."
sudo tee "$PIN_FILE" > /dev/null <<'EOF'
# Keep Ubuntu as the base. Kali packages only install when explicitly
# requested or required as a dependency, and never win a normal upgrade.
Package: *
Pin: release o=Kali
Pin-Priority: 50
EOF

# -----------------------------
# UPDATE + INSTALL METAPACKAGE
# -----------------------------
log "Updating apt (now includes Kali)..."
if ! sudo apt-get update; then
    err "apt update failed after adding Kali. Rolling back the Kali source."
    sudo rm -f "$SOURCE_LIST" "$PIN_FILE"
    sudo apt-get update -qq
    exit 1
fi

log "Installing $KALI_METAPACKAGE (this is large; grab a coffee)..."
warn "If apt proposes removing core Ubuntu packages, answer NO and stop."
echo "kismet kismet/install-setuid boolean true" | sudo debconf-set-selections 2>/dev/null || true
echo "wireshark-common/install-setuid boolean true" | sudo debconf-set-selections 2>/dev/null || true
echo "macchanger macchanger/automatically_run boolean false" | sudo debconf-set-selections 2>/dev/null || true

# Interactive by default so the user can SEE what apt wants to change and bail
# if it tries to remove base packages. Set FORCE=1 to run non-interactively.
if [ "$FORCE" = "1" ]; then
    sudo apt-get install -y "$KALI_METAPACKAGE"
else
    sudo DEBIAN_FRONTEND=dialog apt-get install "$KALI_METAPACKAGE"
fi
RC=$?

# -----------------------------
# FINISH
# -----------------------------
echo -e "${BLUE}"
echo "====================================="
if [ $RC -eq 0 ]; then
    echo " darbs-xubuntu-kali complete."
    echo " Installed: $KALI_METAPACKAGE"
    echo " Tools land in the usual PATH (/usr/bin)."
else
    echo " apt finished with errors (rc=$RC)."
    echo " Some tools may be missing. See $LOGFILE"
fi
echo
echo " To REMOVE the Kali repo later (keeps installed"
echo " tools, stops Kali from affecting future upgrades):"
echo "   sudo rm $SOURCE_LIST $PIN_FILE"
echo "   sudo apt update"
echo "====================================="
echo -e "${RESET}"
