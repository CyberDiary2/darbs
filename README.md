# darbs


```

██████╗  █████╗ ██████╗ ██████╗ ███████╗
██╔══██╗██╔══██╗██╔══██╗██╔══██╗██╔════╝
██║  ██║███████║██████╔╝██████╔╝███████╗
██║  ██║██╔══██║██╔══██╗██╔══██╗╚════██║
██████╔╝██║  ██║██║  ██║██████╔╝███████║
╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝╚═════╝ ╚══════╝

```



### Drew's Auto-Rice Bug Bounty Bootstrapping Scripts

I stole this idea from Luke Smith's LARBS.

This is an automatic rice and bootstrapping scripts program that auto configures a fresh arch install with xfce4, some bug bounty tools, and productivity tools.

The terminal color scheme is based on the "moss" theme I like using when taking notes in obsidian. 

### How to run

```bash
git clone https://github.com/CyberDiary2/darbs.git
cd darbs
chmod +x darbs.sh
./darbs.sh
```

Run on a fresh Arch install. Reboot when it finishes.

Already-installed packages and tools are detected and skipped, so re-running the script is safe.

If the batch pacman or yay install fails (one missing package in the group), the script automatically retries each package individually and logs the ones that couldn't be installed instead of aborting.

### Xubuntu variant

`darbs-xubuntu.sh` is the Xubuntu (Ubuntu + XFCE) variant. It uses `apt` for packages and `xfconf-query` for theming, and clones the dotfiles repo automatically if it isn't already present.

```bash
git clone https://github.com/CyberDiary2/darbs.git
cd darbs
chmod +x darbs-xubuntu.sh
./darbs-xubuntu.sh
```

Run on a fresh Xubuntu install. Log out and back in (or reboot) when it finishes so the Everforest theme and wallpaper take effect. The script does **not** use `set -e`: every install goes through a helper that skips already-installed items and logs any failure to `~/darbs-failed.log` instead of aborting, so one missing package or dead download never kills the run. Re-running is safe and picks up whatever failed last time.

It installs a large pentest / bug-bounty toolset from every channel that works on Ubuntu:

- **apt (universe):** ~100 packages — nmap, masscan, netdiscover, arp-scan, nbtscan, bettercap, ettercap, proxychains4, tor, dnsrecon/dnsenum/fierce, nikto, whatweb, wapiti, skipfish, gobuster, ffuf, wfuzz, sqlmap, wireshark, hydra, medusa, patator, ncrack, john, hashcat, crunch, cewl, seclists, wordlists, aircrack-ng, reaver, wifite, kismet, hcxtools, radare2, gdb, checksec, apktool, binwalk, foremost, sleuthkit, exiftool, steghide, impacket, smbclient, smbmap, enum4linux, snmp, mitmproxy, and more.
- **pipx:** dirsearch, wafw00f, sslyze, arjun, dnsgen, droopescan, ghauri, xsrfprobe, smbmap, bloodhound-python, certipy, ldapdomaindump, mitm6, pwntools, ropper, volatility3, sherlock, holehe, dnstwist, sublist3r, uro, name-that-hash, paramspider, netexec, theHarvester.
- **go:** the full ProjectDiscovery suite (subfinder, httpx, dnsx, naabu, katana, nuclei, tlsx, cdncheck, asnmap, mapcidr, uncover, shuffledns, chaos, interactsh, notify), plus gau, waybackurls, hakrawler, gospider, assetfinder, amass, puredns, dalfox, kxss, crlfuzz, subjack, subzy, gitleaks, trufflehog, gowitness, smap, and the tomnomnom pipeline tools (gf, anew, unfurl, qsreplace, meg).
- **cargo:** rustscan, feroxbuster.
- **gem:** wpscan, evil-winrm.
- **GitHub releases:** kerbrute, findomain, pspy64, linpeas/winpeas.
- **source clones** into `~/tools` (with launcher shims in `~/.local/bin`): recon-ng, enum4linux-ng, commix, XSStrike, jwt_tool, massdns, SecLists, PayloadsAllTheThings, Responder, SET, CMSeeK. Metasploit via its official installer.

Kismet is installed from its upstream apt repo **only if that repo has a build for your Ubuntu release codename** (checked with a request before the repo is added); otherwise it falls back to Ubuntu's own `kismet` package. CLI tools end up on `PATH` — open a new shell or `source ~/.bashrc` afterwards.

### Xubuntu + Kali tools

`darbs-xubuntu-kali.sh` adds the Kali rolling repository to a Xubuntu/Ubuntu system and installs a large Kali tool metapackage — the closest apt equivalent to "most of BlackArch", since BlackArch is Arch-only and can't run on Ubuntu.

```bash
chmod +x darbs-xubuntu-kali.sh
./darbs-xubuntu-kali.sh
```

**This is risky.** Mixing Kali (Debian-testing based) packages into Ubuntu can break the system if a tool pulls in newer core libraries as dependencies. The script uses APT pinning (priority 50) so Ubuntu stays the base system and Kali is only used for tools, and it makes you type `I UNDERSTAND` before touching apt — but it is still only safe to run on a VM snapshot or a box you can reinstall.

- Default metapackage is `kali-linux-large`. Override with `KALI_METAPACKAGE=kali-linux-default ./darbs-xubuntu-kali.sh` (smaller, ~600 tools) or `kali-linux-everything` (enormous).
- `FORCE=1` skips the confirmation prompt and runs apt non-interactively.
- To undo: `sudo rm /etc/apt/sources.list.d/kali.list /etc/apt/preferences.d/kali-pin && sudo apt update` (keeps already-installed tools, stops Kali affecting future upgrades).

### BlackArch variant

`darbs-blackarch.sh` is the BlackArch-native variant. BlackArch *is* Arch with an extra repo, so instead of hand-maintaining a giant package list this script rices the system (XFCE + Everforest + productivity) and then installs tools by **BlackArch group**, which is the whole point of running BlackArch.

```bash
chmod +x darbs-blackarch.sh
./darbs-blackarch.sh
```

Run on a fresh BlackArch install (if you run it on vanilla Arch it will bootstrap the BlackArch repo with `strap.sh` first). It does **not** use `set -e`: every install goes through a helper that skips already-installed items and logs failures instead of aborting, and a group that fails as a batch is retried package-by-package so one bad tool never kills the group.

Which tool groups get installed is controlled by `BA_GROUPS`:

```bash
# default: a large curated working set (webapp, scanner, recon, fuzzer, crypto,
# cracker, wireless, exploitation, forensic, reversing, sniffer, dos, mobile,
# social, networking, proxy, automation)
./darbs-blackarch.sh

# install EVERYTHING in BlackArch (tens of GB, very long):
BA_GROUPS=blackarch ./darbs-blackarch.sh

# just a couple of groups:
BA_GROUPS="blackarch-webapp blackarch-scanner" ./darbs-blackarch.sh

# rice only, no tool groups:
BA_GROUPS="" ./darbs-blackarch.sh
```

On top of the groups it also installs a curated set of named favourites (nmap, burpsuite, metasploit, bloodhound, impacket, radare2, ghidra, the ProjectDiscovery + tomnomnom Go suites, etc.), yay + a few AUR packages, and the full Everforest theme / wallpaper / lightdm greeter setup. CLI tools land on `PATH` — open a new shell or `source ~/.bashrc` afterwards.

### Artix variant

`darbs-artix.sh` is the systemd-free variant. It auto-detects whether the host runs openrc, runit, s6, or dinit and installs the matching init-specific packages (`networkmanager-$INIT`, `lightdm-$INIT`, `bluez-$INIT`, `cups-$INIT`, `tlp-$INIT`, `docker-$INIT`) and enables services through the matching tool (`rc-update`, `sv`, `s6-rc`, `dinitctl`).

```bash
chmod +x darbs-artix.sh
./darbs-artix.sh
```

In addition to everything in the main list, `darbs-artix.sh` also installs:

**Audio**: pipewire, pipewire-pulse, pipewire-alsa, pipewire-jack, wireplumber, pavucontrol, alsa-utils  
**Bluetooth**: bluez, bluez-utils, blueman  
**Printing**: cups, cups-pdf, system-config-printer, ghostscript  
**Fonts**: noto-fonts, noto-fonts-emoji, noto-fonts-cjk, ttf-dejavu, ttf-liberation, ttf-hack  
**Archive**: p7zip, unrar, file-roller, thunar-archive-plugin  
**Media**: mpv, vlc, imv, zathura, zathura-pdf-mupdf  
**Power / network tray**: tlp, xfce4-power-manager, network-manager-applet  
**CPU microcode**: auto-detects intel-ucode or amd-ucode from /proc/cpuinfo  
**Dev / QoL**: nodejs, npm, rustup (auto-runs `rustup default stable`), zoxide, lazygit, starship, docker, docker-compose (user added to docker group)  
**Extra security**: wpscan, feroxbuster, arjun, sublist3r, trufflehog, gitleaks, sherlock, nuclei-templates  
**Extra Go tools**: gau, hakrawler, interactsh-client, notify, shuffledns, chaos  
**Productivity extras**: anki, xournalpp, gimp, atuin, syncthing, pandoc, gajim, espanso (AUR)



### Core
xorg  
xfce4 xfce4-goodies  
xfce4-terminal  
xfce4-whiskermenu-plugin  
lightdm lightdm-gtk-greeter  
networkmanager  
bash-completion  
tmux  
wmctrl  
git  
curl  
wget  
unzip  
zip  
neovim  
htop  
tree  
rsync  
which  
base-devel  
firefox  
fastfetch  
go  
python  
python-pip  
btop  

### Bug Bounty / Security
nmap  
burpsuite  
sqlmap  
nikto  
gobuster  
ffuf  
amass  
whatweb  
dirsearch  
wfuzz  
tcpdump  
wireshark-qt  
metasploit  
hydra  
masscan  
openbsd-netcat  
chromium  
john  
hashcat  
mitmproxy  
zaproxy  
theharvester  
recon-ng  
responder  
crackmapexec  
impacket  
seclists  
frida  
objection  
commix  
enum4linux-ng  
massdns  
aircrack-ng  
ettercap  
kismet  
binwalk  
autopsy  
volatility3  
bloodhound  
bettercap  
macchanger  
maltego  
exploitdb  
dnsenum  
searchsploit  
dirb  
cewl  
wifite  
reaver  
foremost  
socat  
ghidra  
beef-xss  

### Go Tools
waybackurls  
httprobe  
gf  
assetfinder  
subfinder  
katana  
dalfox  
smap  
naabu  
gowitness  
dnsx  
httpx  
nuclei  

### Python Tools
xsstrike  
gf-patterns  

### AUR
vscodium-bin  
obsidian  
nuclei  
medusa  
patator  
subjack  
eyewitness  
scout-suite  
planify  
peek  
ttf-jetbrains-mono-nerd  
ghidra  
drawio-desktop-bin  
beef-xss  

### Utilities
ncdu  
ripgrep  
fd  
bat  
jq  
fzf  
lsof  
strace  
bind  
inetutils  
net-tools  
simplescreenrecorder  

### Productivity
libreoffice-fresh  
obsidian  
flameshot  
planify  
peek  
thunderbird  
ranger  
qalculate-gtk  
texlive  
texmaker  
calcurse  
gnucash  
rhythmbox  
caligula  
inkscape  
keepassxc  
copyq  
redshift  
drawio-desktop-bin  

### Ricing / Theming
picom  
papirus-icon-theme  
rofi  
conky  
sassc  
everforest-gtk-theme (cloned from github)  
xfce4-weather-plugin  
xfce4-systemload-plugin  

### Other
lazys3 (nahamsec - cloned from github)  
