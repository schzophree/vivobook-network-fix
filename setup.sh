#!/usr/bin/env bash
#
# setup.sh -- one command install for the mt76 driver in this repo.
#
#   sudo ./setup.sh          # check the card, install, verify
#   sudo ./setup.sh --yes    # same, but no questions
#   ./setup.sh --dry-run     # show the plan, change nothing
#
# The card is detected by PCI/USB ID, not by laptop model.

set -u

NC='\033[0m'; BOLD='\033[1m'; GREEN='\033[0;32m'
YELLOW='\033[0;33m'; RED='\033[0;31m'; DIM='\033[2m'

say()  { printf '%b\n' "$*"; }
ok()   { printf '%b[OK]%b   %s\n' "${GREEN}" "${NC}" "$*"; }
warn() { printf '%b[WARN]%b %s\n' "${YELLOW}" "${NC}" "$*"; }
die()  { printf '%b[FAIL]%b %s\n' "${RED}" "${NC}" "$*" >&2; exit 1; }

DRY_RUN=0
ASSUME_YES=0
for arg in "$@"; do
	case "${arg}" in
		--dry-run) DRY_RUN=1 ;;
		--yes|-y)  ASSUME_YES=1 ;;
		-h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*) die "Unknown option: ${arg}. Try --help." ;;
	esac
done

HERE=$(cd -- "$(dirname -- "$0")" && pwd)
cd "${HERE}" || die "Cannot enter the repo folder."

# Clear the terminal so old output does not mix with this run.
if [ -t 1 ]; then printf '\033[2J\033[3J\033[H'; fi

say ""
say "======================================================"
say "${BOLD} MediaTek mt76 WiFi Driver Setup${NC}"
say " ASUS Vivobook / MT7902"
say " Check the card, install the driver, verify the result"
say "======================================================"
say ""

# ---------------------------------------------------------------- card check
# Chips this repo builds drivers for. Key is the PCI or USB id.
supported() {
	case "$1" in
		14c3:7902) echo "MT7902" ;;
		14c3:7961|14c3:7920) echo "MT7920/MT7921" ;;
		14c3:0616|14c3:7922|0b48:7922|14c3:0608) echo "MT7922" ;;
		14c3:7925|14c3:0717) echo "MT7925" ;;
		14c3:7927) echo "MT7927" ;;
		14c3:7928) echo "MT7928" ;;
		14c3:7615|14c3:7663) echo "MT7615/MT7663" ;;
		14c3:7612|14c3:7662) echo "MT76x2" ;;
		14c3:7610|14c3:7630|14c3:7650) echo "MT76x0" ;;
		0e8d:7612) echo "MT76x2 (USB)" ;;
		0e8d:7663) echo "MT7663 (USB)" ;;
		0e8d:7961) echo "MT7921 (USB)" ;;
		0e8d:7925) echo "MT7925 (USB)" ;;
		*) return 1 ;;
	esac
}

command -v lspci >/dev/null 2>&1 || die "lspci is missing. Install pciutils and run again."

found=0
chip=""
while IFS= read -r line; do
	[ -n "${line}" ] || continue
	id=$(printf '%s' "${line}" | grep -oE '[0-9a-f]{4}:[0-9a-f]{4}' | head -1)
	[ -n "${id}" ] || continue
	if name=$(supported "${id}"); then
		ok "WiFi card found: ${name} (${id})"
		found=1
		chip="${name}"
	else
		warn "MediaTek card found: ${id}, not in this repo's list"
	fi
done <<EOF2
$(lspci -nn 2>/dev/null | grep -i 'network\|wireless')
EOF2

if [ "${found}" -eq 0 ]; then
	say ""
	say "No supported card found. Adapter in this machine:"
	lspci -nn 2>/dev/null | grep -i 'network\|wireless' | sed 's/^/  /' || say "  none"
	say ""
	die "This driver is not for this machine. Nothing was changed."
fi

# ---------------------------------------------------------------- already on?
installed=0
if lsmod 2>/dev/null | grep -q '^mt79[0-9][0-9].*_git'; then
	installed=1
elif command -v dkms >/dev/null 2>&1 && dkms status 2>/dev/null | grep -q '^mt76'; then
	installed=1
fi

if [ "${installed}" -eq 1 ]; then
	say ""
	ok "The driver is already installed on this machine."
	say ""
	if [ "${DRY_RUN}" -eq 1 ]; then
		ok "Dry run. Nothing was changed."
		exit 0
	fi
	if [ "${ASSUME_YES}" -eq 0 ]; then
		printf 'Install again? [y/N] '
		read -r again
		case "${again}" in
			y|Y|yes|YES) ;;
			*) say ""; say "Running the check only."; say ""
			   ./check-driver.sh; exit $? ;;
		esac
	fi
	say ""
	say "Use the uninstall step first if the old install is broken."
fi

say ""
say "What this will do:"
say "  1. Install the build tools, if any are missing"
say "  2. Install the WiFi driver"
say "  3. Check the result"
say ""

if [ "${DRY_RUN}" -eq 1 ]; then
	ok "Dry run. Nothing was changed."
	exit 0
fi

[ "$(id -u)" -eq 0 ] || die "Run this with root: sudo ./setup.sh"

if [ "${ASSUME_YES}" -eq 0 ]; then
	printf 'Continue with %s? [y/N] ' "${chip}"
	read -r answer
	case "${answer}" in
		y|Y|yes|YES) ;;
		*) say ""; say "Stopped. Nothing was changed."; exit 0 ;;
	esac
fi

# ---------------------------------------------------------------- tools
missing=""
for cmd in gcc make; do
	command -v "${cmd}" >/dev/null 2>&1 || missing="${missing} build-essential"
done
command -v iw   >/dev/null 2>&1 || missing="${missing} iw"
command -v dkms >/dev/null 2>&1 || missing="${missing} dkms"
command -v git  >/dev/null 2>&1 || missing="${missing} git"
missing=$(printf '%s\n' ${missing} | sort -u | tr '\n' ' ')

if [ -n "${missing}" ]; then
	say ""
	say "Installing the build tools..."
	if command -v apt-get >/dev/null 2>&1; then
		apt-get update -qq && apt-get install -y ${missing} || die "Package install failed."
	else
		die "Not an apt system. Install these yourself: ${missing}"
	fi
fi

say ""
say "${BOLD} Installing the WiFi driver${NC}"
./install-driver.sh || die "The driver install failed. Read the message above."

say ""
say "${BOLD} Checking the result${NC}"
./check-driver.sh || warn "The check reported a problem."

say ""
ok "Done. Reboot, then connect to WiFi."
say "${DIM}   sudo reboot${NC}"
