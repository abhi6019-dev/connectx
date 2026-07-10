#!/usr/bin/env bash
# =============================================================================
# ConnectX — Linux Setup Script
# =============================================================================
# One-shot setup for the ConnectX Virtual Gamepad server on Ubuntu/Debian
# or any systemd-based Linux distribution.
#
# What this script does:
#   1. Installs required system packages (python3-evdev, python3-venv, etc.)
#   2. Adds your user to the 'input' group for /dev/uinput access
#   3. Installs a udev rule for permanent non-sudo uinput permission
#   4. Creates a Python virtual environment inside server/
#   5. Installs Python dependencies (evdev)
#   6. Prints next steps
#
# Usage:
#   cd virtual_gamepad/
#   chmod +x setup.sh
#   ./setup.sh
#
# Requires: bash, sudo, apt-get (Ubuntu/Debian) or dnf (Fedora)
# =============================================================================

set -euo pipefail

# ── Colors ─────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'

ok()   { echo -e "${GREEN}✔${NC}  $*"; }
info() { echo -e "${CYAN}ℹ${NC}  $*"; }
warn() { echo -e "${YELLOW}⚠${NC}  $*"; }
die()  { echo -e "${RED}✘  ERROR: $*${NC}" >&2; exit 1; }

echo -e "\n${BOLD}╔════════════════════════════════════════╗"
echo    "║  ConnectX — Linux Setup  v2.0          ║"
echo -e "╚════════════════════════════════════════╝${NC}\n"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_DIR="${SCRIPT_DIR}/server"
VENV_DIR="${SERVER_DIR}/venv"

# =============================================================================
# Step 1 — Detect package manager and install system dependencies
# =============================================================================
info "Step 1/5 — Installing system packages…"

install_packages_apt() {
    sudo apt-get update -qq
    sudo apt-get install -y --no-install-recommends \
        python3 python3-pip python3-venv \
        python3-dev libudev-dev build-essential
}

install_packages_dnf() {
    sudo dnf install -y \
        python3 python3-pip python3-devel \
        systemd-devel gcc
}

if command -v apt-get &>/dev/null; then
    install_packages_apt
    ok "apt packages installed"
elif command -v dnf &>/dev/null; then
    install_packages_dnf
    ok "dnf packages installed"
else
    warn "Unknown package manager. Please install python3, python3-venv, and libudev-dev manually."
fi

# =============================================================================
# Step 2 — Add user to the 'input' group
# =============================================================================
info "Step 2/5 — Granting /dev/uinput access to '${USER}'…"

if groups "${USER}" | grep -qw "input"; then
    ok "User '${USER}' is already in the 'input' group"
else
    sudo usermod -aG input "${USER}"
    ok "Added '${USER}' to the 'input' group"
    warn "You MUST log out and back in (or reboot) for this change to take effect."
fi

# =============================================================================
# Step 3 — Install udev rule for persistent /dev/uinput permissions
# =============================================================================
info "Step 3/5 — Installing udev rule…"

UDEV_RULE_FILE="/etc/udev/rules.d/99-connectx.rules"
UDEV_RULE='KERNEL=="uinput", MODE="0660", GROUP="input", OPTIONS+="static_node=uinput"'

if [ -f "${UDEV_RULE_FILE}" ]; then
    ok "udev rule already exists at ${UDEV_RULE_FILE}"
else
    echo "${UDEV_RULE}" | sudo tee "${UDEV_RULE_FILE}" > /dev/null
    sudo udevadm control --reload-rules
    sudo udevadm trigger
    ok "udev rule installed: ${UDEV_RULE_FILE}"
fi

# Ensure uinput kernel module is loaded now (it loads automatically on use,
# but we need it for the trigger to set permissions correctly).
sudo modprobe uinput 2>/dev/null || true

# =============================================================================
# Step 4 — Create Python virtual environment
# =============================================================================
info "Step 4/5 — Setting up Python virtual environment…"

if [ -d "${VENV_DIR}" ]; then
    ok "Virtual environment already exists at ${VENV_DIR}"
else
    python3 -m venv "${VENV_DIR}"
    ok "Virtual environment created at ${VENV_DIR}"
fi

# =============================================================================
# Step 5 — Install Python dependencies
# =============================================================================
info "Step 5/5 — Installing Python dependencies…"

"${VENV_DIR}/bin/pip" install --quiet --upgrade pip
"${VENV_DIR}/bin/pip" install --quiet -r "${SERVER_DIR}/requirements.txt"
ok "Python dependencies installed (evdev)"

# =============================================================================
# Copy .env.example → .env if not already present
# =============================================================================
if [ ! -f "${SERVER_DIR}/.env" ] && [ -f "${SERVER_DIR}/.env.example" ]; then
    cp "${SERVER_DIR}/.env.example" "${SERVER_DIR}/.env"
    ok "Created ${SERVER_DIR}/.env from template"
fi

# =============================================================================
# Verification
# =============================================================================
echo ""
echo -e "${BOLD}── Verification ───────────────────────────────────────────${NC}"
echo -n "  groups      : "; groups "${USER}"
echo -n "  /dev/uinput : "; ls -la /dev/uinput 2>/dev/null || echo "(not yet visible — reboot may be needed)"
echo -n "  python3     : "; "${VENV_DIR}/bin/python3" --version
echo -n "  evdev       : "; "${VENV_DIR}/bin/python3" -c "import importlib.metadata; print(importlib.metadata.version('evdev'))"

# =============================================================================
# Next steps
# =============================================================================
echo ""
echo -e "${BOLD}╔════════════════════════════════════════════════════════════╗"
echo    "║  Setup Complete — Next Steps                               ║"
echo -e "╚════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "  ${YELLOW}⚠  If you were just added to the 'input' group, log out and"
echo -e "     back in before running the server.${NC}"
echo ""
echo "  1. Find your PC's IP address:"
echo "       ip -4 addr show | grep inet"
echo ""
echo "  2. Start the server:"
echo "       cd server && ../server/venv/bin/python3 main.py"
echo ""
echo "  3. (Optional) Run as a systemd service:"
echo "       sudo cp server/minecraft-gamepad.service \\"
echo "            /etc/systemd/system/connectx@.service"
echo "       sudo systemctl enable --now connectx@\$USER.service"
echo ""
echo "  4. Build the Flutter APK:"
echo "       cd client && flutter pub get && flutter build apk --release"
echo ""
echo "  5. Install on your Android device and enter the IP address above."
echo ""
