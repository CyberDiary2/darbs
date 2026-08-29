#!/bin/bash
################################################################################
#                                                                              #
#  DARBS - BlackArch tools + Kali-style menu                                   #
#                                                                              #
#  Installs the BlackArch/AUR security toolset and builds the categorized      #
#  ("darbs Security" > 01..11) Whisker/Applications menu.                      #
#                                                                              #
#  Split out of darbs-blackarch.sh so it can be run on its own -- e.g. to add  #
#  the tools + menu to an existing darbs box without redoing the whole ricing. #
#  darbs-blackarch.sh calls this script; running it directly also works.       #
#                                                                              #
#  Flags:                                                                      #
#    INSTALL_ALL_BLACKARCH=1   also install the ENTIRE `blackarch` group       #
#                              (~2800+ pkgs, tens of GB) on top of the curated  #
#                              list. Off by default.                            #
#                                                                              #
################################################################################

# not using set -e so one failed package doesn't kill the whole script

# if invoked standalone, keep our own log; if sourced/called from darbs-blackarch.sh
# stdout is already tee'd there, so only start a log when run directly.
if [ -z "$DARBS_PARENT" ]; then
    LOGFILE="$HOME/darbs.log"
    exec > >(tee -a "$LOGFILE") 2>&1
fi

INSTALL_ALL_BLACKARCH="${INSTALL_ALL_BLACKARCH:-0}"

# -----------------------------
# COLORS / HELPERS
# -----------------------------
GREEN="\e[32m"
BLUE="\e[34m"
RESET="\e[0m"
log() { echo -e "${GREEN}==>${RESET} $1"; }

pacman_install() {
    local to_install=()
    for pkg in "$@"; do
        if pacman -Qi "$pkg" &>/dev/null; then
            log "Skipping $pkg (already installed)"
        else
            to_install+=("$pkg")
        fi
    done
    if [ ${#to_install[@]} -gt 0 ]; then
        if ! sudo pacman -S --noconfirm "${to_install[@]}"; then
            log "Batch install failed, retrying individually..."
            for pkg in "${to_install[@]}"; do
                sudo pacman -S --noconfirm "$pkg" 2>/dev/null || log "WARNING: failed to install $pkg (skipping)"
            done
        fi
    fi
}

yay_install() {
    local to_install=()
    for pkg in "$@"; do
        if pacman -Qi "$pkg" &>/dev/null; then
            log "Skipping $pkg (already installed)"
        else
            to_install+=("$pkg")
        fi
    done
    if [ ${#to_install[@]} -gt 0 ]; then
        if ! yay -S --noconfirm "${to_install[@]}"; then
            log "Batch yay install failed, retrying individually..."
            for pkg in "${to_install[@]}"; do
                yay -S --noconfirm "$pkg" 2>/dev/null || log "WARNING: failed to install $pkg (skipping)"
            done
        fi
    fi
}

# -----------------------------
# PREREQS (so this works standalone)
# -----------------------------
if ! command -v pacman &>/dev/null; then
    echo "ERROR: pacman not found. This script requires Arch or BlackArch Linux."
    exit 1
fi

# BlackArch repo -- bootstrap if the parent script hasn't already
if ! grep -qE '^\[blackarch\]' /etc/pacman.conf 2>/dev/null; then
    log "BlackArch repo not found, bootstrapping it..."
    curl -O https://blackarch.org/strap.sh
    chmod +x strap.sh
    sudo ./strap.sh
    rm -f strap.sh
    sudo pacman -Syu --noconfirm
fi

# yay -- needed for the AUR-only security tools
if ! command -v yay &>/dev/null; then
    log "Installing yay (AUR helper)..."
    rm -rf /tmp/yay
    git clone https://aur.archlinux.org/yay.git /tmp/yay
    (cd /tmp/yay && makepkg -si --noconfirm)
    rm -rf /tmp/yay
fi

# -----------------------------
# BUG BOUNTY + SECURITY TOOLS
# -----------------------------
log "Installing bug bounty and security tools..."
# BlackArch repo has most of these natively, so pacman_install is preferred
pacman_install \
    nmap \
    sqlmap \
    nikto \
    gobuster \
    ffuf \
    amass \
    whatweb \
    dirsearch \
    wfuzz \
    tcpdump \
    wireshark-qt \
    hydra \
    masscan \
    openbsd-netcat \
    chromium \
    john \
    hashcat \
    mitmproxy \
    zaproxy \
    theharvester \
    recon-ng \
    responder \
    impacket \
    seclists \
    commix \
    enum4linux-ng \
    massdns \
    aircrack-ng \
    ettercap \
    kismet \
    binwalk \
    macchanger \
    exploitdb \
    dnsenum \
    cewl \
    wifite \
    reaver \
    foremost \
    socat \
    burpsuite \
    metasploit \
    maltego \
    bloodhound \
    bettercap \
    autopsy \
    volatility3 \
    frida \
    objection \
    crackmapexec \
    wpscan \
    feroxbuster \
    arjun \
    sublist3r \
    trufflehog \
    gitleaks \
    sherlock \
    nuclei-templates \
    proxychains-ng \
    android-tools \
    semgrep \
    apktool \
    jadx \
    beef-xss \
    ghidra \
    medusa \
    patator \
    subjack \
    eyewitness \
    nuclei

# -----------------------------
# MORE BLACKARCH TOOLS
# extra coverage: OSINT, AD/post-exploitation, wireless, forensics, MITM
# -----------------------------
log "Installing additional BlackArch tools..."
pacman_install \
    spiderfoot \
    sn0int \
    fierce \
    dnsrecon \
    netdiscover \
    arp-scan \
    nbtscan \
    onesixtyone \
    snmpcheck \
    fping \
    maigret \
    dirb \
    wafw00f \
    joomscan \
    droopescan \
    cmseek \
    xsser \
    dotdotpwn \
    skipfish \
    sslscan \
    sslyze \
    testssl.sh \
    routersploit \
    evil-winrm \
    kerbrute \
    certipy \
    powersploit \
    nishang \
    smbmap \
    ldapdomaindump \
    chisel \
    pwncat \
    crunch \
    hashid \
    hash-identifier \
    ncrack \
    cupp \
    wordlists \
    hcxtools \
    hcxdumptool \
    pixiewps \
    mdk4 \
    bully \
    radare2 \
    steghide \
    perl-image-exiftool \
    sleuthkit \
    testdisk \
    bulk-extractor \
    yara \
    dex2jar \
    pdfid \
    scapy \
    dsniff

# -----------------------------
# ALL BLACKARCH TOOLS (opt-in)
# -----------------------------
# When INSTALL_ALL_BLACKARCH=1, pull the whole `blackarch` group. Installed one
# atom at a time with --needed so a single broken/conflicting package logs a SKIP
# instead of aborting the run (a plain `pacman -S blackarch` dies on the first
# unresolved conflict). Reruns are cheap: --needed no-ops already-installed tools.
if [ "$INSTALL_ALL_BLACKARCH" = "1" ]; then
    log "INSTALL_ALL_BLACKARCH=1 -- installing the ENTIRE blackarch group."
    _ba_all=$(pacman -Sgq blackarch 2>/dev/null | sort -u)
    _ba_total=$(printf '%s\n' "$_ba_all" | grep -c .)
    if [ "$_ba_total" -eq 0 ]; then
        log "WARNING: blackarch group is empty -- is the repo configured and synced?"
    else
        log "This is ~${_ba_total} packages and can take a very long time / tens of GB."
        _ba_done=0
        _ba_failed=()
        while IFS= read -r pkg; do
            [ -z "$pkg" ] && continue
            _ba_done=$((_ba_done + 1))
            if pacman -Qi "$pkg" &>/dev/null; then
                continue  # already installed, skip quietly
            fi
            printf '  [%d/%d] %s\n' "$_ba_done" "$_ba_total" "$pkg"
            sudo pacman -S --noconfirm --needed "$pkg" 2>/dev/null || _ba_failed+=("$pkg")
        done <<< "$_ba_all"
        log "Full blackarch install pass complete. Failed/skipped: ${#_ba_failed[@]}"
        if [ "${#_ba_failed[@]}" -gt 0 ]; then
            printf '%s\n' "${_ba_failed[@]}" > "$HOME/blackarch-failed.txt"
            log "List of packages that did not install: ~/blackarch-failed.txt"
        fi
    fi
fi

# AUR-only security tools
yay_install \
    scout-suite \
    aws-cli-v2

# -----------------------------
# WHISKER MENU - SECURITY SHORTCUTS (Kali-style categories)
# -----------------------------
# Freedesktop menus don't turn a plain "Categories=Security;Foo;" tag into a
# visible submenu on their own. You need three matching pieces:
#   1. a .desktop per tool tagged with a custom category (X-darbs-<key>)
#   2. a .directory per category giving it a display name + icon
#   3. a merged .menu file that Includes each category into a named submenu
# Together these render the tools grouped like Kali's numbered menu:
# Applications > darbs Security > 01 - Information Gathering, 02 - ..., etc.
log "Building Kali-style security menu (categories + shortcuts)..."

APP_DIR="$HOME/.local/share/applications"
DESKTOP_DIR="$HOME/.local/share/desktop-directories"
MENU_DIR="$HOME/.config/menus/applications-merged"
mkdir -p "$APP_DIR" "$DESKTOP_DIR" "$MENU_DIR"

# Category table. The sub-keys are exactly the 4th argument each sec_desktop
# call already passes, so the existing tool assignments drop straight into
# these Kali-style buckets -- no per-tool edits needed.
SEC_SUBS=(Reconnaissance Scanner WebApp Password Wireless Exploitation MITM Secrets Forensics Cloud Mobile)
SEC_NAMES=(
    "01 - Information Gathering"
    "02 - Scanning & Vuln Analysis"
    "03 - Web Application Analysis"
    "04 - Password Attacks"
    "05 - Wireless Attacks"
    "06 - Exploitation Tools"
    "07 - Sniffing & Spoofing"
    "08 - Secrets & Code Analysis"
    "09 - Forensics & Reverse Eng"
    "10 - Cloud"
    "11 - Mobile & Android"
)
SEC_ICONS=(system-search security-high applications-internet dialog-password network-wireless applications-system network-wired changes-prevent drive-harddisk weather-overcast phone)

# parent directory entry ("darbs Security" top-level group)
cat > "$DESKTOP_DIR/darbs-security.directory" <<'EOF'
[Desktop Entry]
Version=1.0
Type=Directory
Name=darbs Security
Icon=security-high
EOF

# one .directory per category (the "NN - Name" prefix forces Kali-style ordering)
for i in "${!SEC_SUBS[@]}"; do
    key="$(echo "${SEC_SUBS[$i]}" | tr '[:upper:]' '[:lower:]')"
    cat > "$DESKTOP_DIR/darbs-${key}.directory" <<EOF
[Desktop Entry]
Version=1.0
Type=Directory
Name=${SEC_NAMES[$i]}
Icon=${SEC_ICONS[$i]}
EOF
done

# merged menu: nests one submenu per category under "darbs Security".
# Root <Name>Applications</Name> is a merge anchor; its children are lifted into
# the desktop's application menu, so "darbs Security" appears as a top group.
{
    echo '<!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN" "http://www.freedesktop.org/standards/menu-spec/menu-1.0.dtd">'
    echo '<Menu>'
    echo '  <Name>Applications</Name>'
    echo '  <Menu>'
    echo '    <Name>darbs Security</Name>'
    echo '    <Directory>darbs-security.directory</Directory>'
    for i in "${!SEC_SUBS[@]}"; do
        key="$(echo "${SEC_SUBS[$i]}" | tr '[:upper:]' '[:lower:]')"
        echo '    <Menu>'
        # menu node <Name> is an internal id (no special chars); the human label
        # with '&' etc. lives in the .directory file the <Directory> points to,
        # so we avoid needing XML entity-escaping here.
        echo "      <Name>${SEC_SUBS[$i]}</Name>"
        echo "      <Directory>darbs-${key}.directory</Directory>"
        echo '      <Include>'
        echo "        <Category>X-darbs-${key}</Category>"
        echo '      </Include>'
        echo '    </Menu>'
    done
    echo '  </Menu>'
    echo '</Menu>'
} > "$MENU_DIR/darbs-security.menu"

# wipe old darbs shortcuts so category retagging takes effect on rerun
rm -f "$APP_DIR/sec-"*.desktop 2>/dev/null || true

# Helper: terminal-launcher .desktop tagged with the category matching its 4th
# arg. Terminal=true makes xfce4-terminal (the default) open it.
# Usage: sec_desktop "Menu Name" "exec string" "Tooltip" "SubCategory"
sec_desktop() {
    local name="$1" exec="$2" desc="$3" sub="$4"
    local slug key
    slug="$(echo "$name" | tr '[:upper:]' '[:lower:]' | tr ' ' '-')"
    key="$(echo "$sub" | tr '[:upper:]' '[:lower:]')"
    cat > "$APP_DIR/sec-${slug}.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=$name
Comment=$desc
Exec=sh -c '$exec; \$SHELL'
Icon=utilities-terminal
Terminal=true
Categories=X-darbs-${key};
Keywords=${slug};security;pentest;hacking;
EOF
}

# Reconnaissance
sec_desktop "Amass"          "amass -h"                         "Subdomain enumeration"              "Reconnaissance"
sec_desktop "Subfinder"      "subfinder -h"                     "Passive subdomain discovery"         "Reconnaissance"
sec_desktop "Assetfinder"    "assetfinder -h"                   "Find domains and subdomains"         "Reconnaissance"
sec_desktop "TheHarvester"   "theHarvester -h"                  "Email, subdomain, IP harvester"      "Reconnaissance"
sec_desktop "Recon-ng"       "recon-ng"                         "Web reconnaissance framework"        "Reconnaissance"
sec_desktop "Sherlock"       "sherlock -h"                      "Username hunt across social media"   "Reconnaissance"
sec_desktop "Sublist3r"      "sublist3r -h"                     "Sublist3r subdomain scanner"         "Reconnaissance"
sec_desktop "Shodan CLI"     "shodan -h"                        "Shodan command-line client"          "Reconnaissance"
sec_desktop "DNSEnum"        "dnsenum -h"                       "DNS enumeration"                     "Reconnaissance"
sec_desktop "MassDNS"        "massdns -h"                       "High-performance DNS resolver"       "Reconnaissance"
sec_desktop "DNSX"           "dnsx -h"                          "Fast DNS toolkit"                    "Reconnaissance"
sec_desktop "Waybackurls"    "waybackurls -h"                   "Fetch URLs from Wayback Machine"     "Reconnaissance"
sec_desktop "GAU"            "gau -h"                           "Get all URLs (AlienVault + Wayback)" "Reconnaissance"
sec_desktop "Httprobe"       "httprobe -h"                      "Probe for live HTTP/S hosts"         "Reconnaissance"
sec_desktop "Gowitness"      "gowitness -h"                     "Web screenshot utility"              "Reconnaissance"
sec_desktop "Chaos"          "chaos -h"                         "ProjectDiscovery chaos client"       "Reconnaissance"
sec_desktop "Shuffledns"     "shuffledns -h"                    "Mass DNS resolver using massdns"     "Reconnaissance"

# Scanning
sec_desktop "Nmap"           "nmap --help 2>&1 | head -60"      "Network port scanner"                "Scanner"
sec_desktop "Masscan"        "masscan --help 2>&1 | head -40"   "Mass IP port scanner"                "Scanner"
sec_desktop "Naabu"          "naabu -h"                         "Fast port scanner"                   "Scanner"
sec_desktop "Smap"           "smap -h"                          "Shodan-powered port scanner"         "Scanner"
sec_desktop "Whatweb"        "whatweb -h"                       "Web technology fingerprinter"        "Scanner"
sec_desktop "Nuclei"         "nuclei -h"                        "Template-based vulnerability scanner" "Scanner"
sec_desktop "Nikto"          "nikto -h"                         "Web server vulnerability scanner"    "Scanner"

# Web Application
sec_desktop "Gobuster"       "gobuster -h"                      "Directory/DNS brute-forcer"          "WebApp"
sec_desktop "FFuf"           "ffuf -h"                          "Web fuzzer"                          "WebApp"
sec_desktop "Feroxbuster"    "feroxbuster -h"                   "Recursive content discovery"         "WebApp"
sec_desktop "Wfuzz"          "wfuzz -h"                         "Web application fuzzer"              "WebApp"
sec_desktop "Dirsearch"      "dirsearch -h"                     "Web path scanner"                    "WebApp"
sec_desktop "SQLMap"         "sqlmap -h"                        "SQL injection tool"                  "WebApp"
sec_desktop "WPScan"         "wpscan -h"                        "WordPress vulnerability scanner"     "WebApp"
sec_desktop "Commix"         "commix -h"                        "Command injection exploiter"         "WebApp"
sec_desktop "Arjun"          "arjun -h"                         "HTTP parameter discovery"            "WebApp"
sec_desktop "Dalfox"         "dalfox -h"                        "XSS scanning and parameter analysis" "WebApp"
sec_desktop "Katana"         "katana -h"                        "Next-gen web crawler"                "WebApp"
sec_desktop "Hakrawler"      "hakrawler -h"                     "Simple web crawler"                  "WebApp"
sec_desktop "HTTPX"          "httpx -h"                         "HTTP toolkit"                        "WebApp"
sec_desktop "GF"             "gf -h"                            "Grep with predefined patterns"       "WebApp"
sec_desktop "Mitmproxy"      "mitmproxy -h"                     "Interactive HTTPS proxy"             "WebApp"
sec_desktop "Mitmweb"        "mitmweb"                          "Mitmproxy web interface"             "WebApp"
sec_desktop "Anew"           "anew -h"                          "Append new unique lines to file"     "WebApp"
sec_desktop "Qsreplace"      "qsreplace -h"                     "Replace query string values"         "WebApp"
sec_desktop "Unfurl"         "unfurl -h"                        "Extract URL components"              "WebApp"
sec_desktop "Meg"            "meg -h"                           "Fetch many paths for many hosts"     "WebApp"
sec_desktop "URO"            "uro -h"                           "Deduplicate and clean URL lists"     "WebApp"
sec_desktop "CRLFuzz"        "crlfuzz -h"                       "CRLF injection scanner"              "WebApp"
sec_desktop "NoMore403"      "nomore403 -h"                     "403 Forbidden bypass tool"           "WebApp"
sec_desktop "CORScanner"     "corscanner -h"                    "CORS misconfiguration scanner"       "WebApp"
sec_desktop "JWT Tool"       "jwt_tool -h"                      "JWT security testing toolkit"        "WebApp"

# Password
sec_desktop "Hydra"          "hydra -h 2>&1 | head -40"         "Network login brute-forcer"          "Password"
sec_desktop "John"           "john --help 2>&1 | head -40"      "John the Ripper password cracker"    "Password"
sec_desktop "Hashcat"        "hashcat -h 2>&1 | head -40"       "GPU password cracker"                "Password"
sec_desktop "Medusa"         "medusa -h 2>&1 | head -40"        "Parallel login brute-forcer"         "Password"
sec_desktop "Patator"        "patator -h"                       "Multi-purpose brute-forcer"          "Password"
sec_desktop "CeWL"           "cewl -h"                          "Custom wordlist generator"           "Password"

# Wireless
sec_desktop "Aircrack-ng"    "aircrack-ng --help"               "WiFi security auditing suite"        "Wireless"
sec_desktop "Airodump-ng"    "airodump-ng --help"               "WiFi packet capture"                 "Wireless"
sec_desktop "Aireplay-ng"    "aireplay-ng --help"               "WiFi injection and replay"           "Wireless"
sec_desktop "Wifite"         "wifite -h"                        "Automated wireless auditor"          "Wireless"
sec_desktop "Reaver"         "reaver -h"                        "WPS brute-force attack"              "Wireless"
sec_desktop "Kismet"         "kismet --help"                    "Wireless network detector/sniffer"   "Wireless"
sec_desktop "Bettercap"      "bettercap -h"                     "Network attacks and monitoring"      "Wireless"
sec_desktop "Macchanger"     "macchanger -h"                    "MAC address changer"                 "Wireless"

# Exploitation
sec_desktop "Metasploit"     "msfconsole"                       "Penetration testing framework"       "Exploitation"
sec_desktop "CrackMapExec"   "crackmapexec -h"                  "SMB/AD exploitation"                 "Exploitation"
sec_desktop "Impacket"       "echo 'psexec.py secretsdump.py wmiexec.py smbclient.py'; ls /usr/lib/python3*/dist-packages/impacket/examples/*.py 2>/dev/null | xargs -I{} basename {} .py | sort" \
                                                                 "Impacket Windows protocol tools"     "Exploitation"
sec_desktop "Responder"      "responder -h"                     "LLMNR/NBT-NS poisoner"               "Exploitation"
sec_desktop "Enum4linux-ng"  "enum4linux-ng -h"                 "SMB/NetBIOS enumeration"             "Exploitation"
sec_desktop "Bloodhound"     "bloodhound-python -h"             "AD attack path mapper (collector)"   "Exploitation"
sec_desktop "Searchsploit"   "searchsploit -h"                  "Exploit-DB offline search"           "Exploitation"
sec_desktop "Interactsh"     "interactsh-client -h"             "OOB interaction server client"       "Exploitation"
sec_desktop "BeEF"           "beef"                             "Browser exploitation framework"      "Exploitation"

# Forensics
sec_desktop "Binwalk"        "binwalk -h"                       "Firmware analysis and extraction"    "Forensics"
sec_desktop "Foremost"       "foremost -h"                      "File recovery by header/footer"      "Forensics"
sec_desktop "Volatility3"    "vol -h"                           "Memory forensics framework"          "Forensics"
sec_desktop "Ghidra"         "ghidra"                           "NSA reverse engineering suite"       "Forensics"
sec_desktop "Strings"        "strings --help"                   "Extract printable strings"           "Forensics"
sec_desktop "Autopsy"        "autopsy"                          "Digital forensics platform"          "Forensics"

# MITM / Capture
sec_desktop "Ettercap"       "ettercap -h"                      "MITM attack suite"                   "MITM"
sec_desktop "TCPDump"        "tcpdump -h 2>&1 | head -40"       "Packet capture"                      "MITM"
sec_desktop "Socat"          "socat -h 2>&1 | head -40"         "Multipurpose relay"                  "MITM"
sec_desktop "Proxychains"    "proxychains -h 2>&1 | head -30"   "Route tools through proxy chain"     "MITM"

# Secrets & OSINT
sec_desktop "TruffleHog"     "trufflehog -h"                    "Credential scanner in git repos"     "Secrets"
sec_desktop "Gitleaks"       "gitleaks -h"                      "Detect secrets in git history"       "Secrets"
sec_desktop "Subjack"        "subjack -h"                       "Subdomain takeover detection"        "Secrets"
sec_desktop "Semgrep"        "semgrep --help"                   "SAST scanner for code review"        "Secrets"

# Cloud
sec_desktop "AWS CLI"        "aws --version && aws help"        "Amazon Web Services CLI"             "Cloud"
sec_desktop "S3Scanner"      "s3scanner -h"                     "Open S3 bucket scanner"              "Cloud"

# Mobile
sec_desktop "Apktool"        "apktool -h"                       "APK decompilation and rebuilding"    "Mobile"
sec_desktop "JADX"           "jadx --help"                      "Java decompiler for Android APKs"    "Mobile"
sec_desktop "ADB"            "adb --version && adb help"        "Android Debug Bridge"                "Mobile"

# ── Reconnaissance (added) ───────────────────────────────────────────────────
sec_desktop "SpiderFoot"     "spiderfoot -h"                    "Automated OSINT collection engine"  "Reconnaissance"
sec_desktop "Sn0int"         "sn0int --help"                    "Semi-automatic OSINT framework"     "Reconnaissance"
sec_desktop "Fierce"         "fierce -h"                        "DNS reconnaissance scanner"         "Reconnaissance"
sec_desktop "DNSRecon"       "dnsrecon -h"                      "DNS enumeration and recon"          "Reconnaissance"
sec_desktop "Netdiscover"    "netdiscover -h 2>&1 | head -30"   "ARP host discovery on the LAN"      "Reconnaissance"
sec_desktop "Arp-scan"       "arp-scan --help 2>&1 | head -30"  "Layer-2 host discovery"             "Reconnaissance"
sec_desktop "Maigret"        "maigret --help 2>&1 | head -40"   "Username OSINT across sites"         "Reconnaissance"
sec_desktop "SNMP-check"     "snmp-check -h 2>&1 | head -20"    "SNMP device enumeration"            "Reconnaissance"

# ── Web Application (added) ──────────────────────────────────────────────────
sec_desktop "Dirb"           "dirb"                             "Web content scanner"                "WebApp"
sec_desktop "Wafw00f"        "wafw00f -h"                       "WAF fingerprinting"                 "WebApp"
sec_desktop "XSSer"          "xsser --help 2>&1 | head -40"     "Automated XSS detection"            "WebApp"
sec_desktop "JoomScan"       "joomscan --help"                  "Joomla vulnerability scanner"       "WebApp"
sec_desktop "Skipfish"       "skipfish -h 2>&1 | head -30"      "Active web recon scanner"           "WebApp"

# ── Exploitation / AD (added) ────────────────────────────────────────────────
sec_desktop "RouterSploit"   "routersploit"                     "Embedded device exploit framework"  "Exploitation"
sec_desktop "Evil-WinRM"     "evil-winrm -h"                    "WinRM shell for pentesting"         "Exploitation"
sec_desktop "Kerbrute"       "kerbrute -h"                      "Kerberos pre-auth brute-forcer"     "Exploitation"
sec_desktop "Certipy"        "certipy -h"                       "AD Certificate Services abuse"      "Exploitation"
sec_desktop "SMBMap"         "smbmap -h"                        "SMB share enumeration"              "Exploitation"
sec_desktop "Pwncat"         "pwncat --help 2>&1 | head -30"    "Post-exploitation listener/shell"   "Exploitation"

# ── Wireless (added) ─────────────────────────────────────────────────────────
sec_desktop "hcxdumptool"    "hcxdumptool -h 2>&1 | head -30"   "WPA/PMKID capture tool"             "Wireless"
sec_desktop "Pixiewps"       "pixiewps -h"                      "Offline WPS pixie-dust attack"      "Wireless"
sec_desktop "mdk4"           "mdk4 --help 2>&1 | head -30"      "WiFi stress/attack tool"            "Wireless"
sec_desktop "Bully"          "bully -h 2>&1 | head -30"         "WPS brute-force (reaver alt)"        "Wireless"

# ── Forensics / RE (added) ───────────────────────────────────────────────────
sec_desktop "Radare2"        "r2 -h"                            "Reverse-engineering framework"      "Forensics"
sec_desktop "Steghide"       "steghide --help"                  "Hide/extract data in images/audio"  "Forensics"
sec_desktop "ExifTool"       "exiftool -h 2>&1 | head -40"      "Read/write file metadata"           "Forensics"
sec_desktop "Sleuthkit"      "fls -V; echo; mmls -V"            "Disk/filesystem forensics toolkit"  "Forensics"
sec_desktop "TestDisk"       "testdisk /help"                   "Partition recovery / PhotoRec"      "Forensics"
sec_desktop "YARA"           "yara --help 2>&1 | head -30"      "Pattern-matching for malware triage" "Forensics"

# ── MITM / Capture (added) ───────────────────────────────────────────────────
sec_desktop "SSLScan"        "sslscan --help 2>&1 | head -30"   "TLS/SSL cipher scanner"             "MITM"
sec_desktop "SSLyze"         "sslyze -h"                        "Fast TLS configuration analyzer"    "MITM"
sec_desktop "testssl.sh"     "testssl.sh --help 2>&1 | head -30" "Deep TLS/SSL server testing"       "MITM"
sec_desktop "dsniff"         "dsniff -h 2>&1 | head -20"        "Network password sniffer"           "MITM"

if command -v update-desktop-database &>/dev/null; then
    update-desktop-database "$APP_DIR" 2>/dev/null || true
fi
# nudge garcon/Whisker to rebuild its menu cache so the new categories show now
rm -rf "$HOME/.cache/menus" 2>/dev/null || true

log "Security menu built: Applications > 'darbs Security' > 01..11 categories."
log "If the panel hasn't refreshed, run:  xfce4-panel -r   (or log out and back in)."
