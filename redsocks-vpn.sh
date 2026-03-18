#!/bin/bash
#==============================================================================
# REDSOCKS VPN - Simple Transparent Proxy (Like Proxychains but System-Wide)
# Version: 1.1.0
#==============================================================================
# Uses redsocks + iptables instead of tun2socks
# Much simpler, more reliable, works like proxychains
#==============================================================================

# Don't use set -e - we want to see errors, not silently fail

# Colors
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'

log_info() { echo -e "${GREEN}[✓]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[!]${NC} $1"; }
log_err()  { echo -e "${RED}[✗]${NC} $1"; }
log_step() { echo -e "${CYAN}[→]${NC} $1"; }

check_root() { [[ $EUID -ne 0 ]] && { log_err "Run with sudo"; exit 1; }; }

# Detect user
if [[ -n "$SUDO_USER" ]]; then
    ACTUAL_USER="$SUDO_USER"
    ACTUAL_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
else
    ACTUAL_USER="$USER"
    ACTUAL_HOME="$HOME"
fi

# Config
CONFIG_DIR="$ACTUAL_HOME/.config/redsocks-vpn"
CONFIG_FILE="$CONFIG_DIR/config"
REDSOCKS_CONF="/tmp/redsocks.conf"
REDSOCKS_PID="/tmp/redsocks.pid"

#==============================================================================
# CONFIGURE
#==============================================================================
configure() {
    mkdir -p "$CONFIG_DIR"
    
    echo -e "${CYAN}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║    REDSOCKS VPN Configuration (Like Proxychains!)         ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    read -rp "SSH Host [YOUR_SERVER_IP]: " srv
    SSH_HOST="${srv:-YOUR_SERVER_IP}"
    
    read -rp "SSH User [root]: " usr
    SSH_USER="${usr:-root}"
    
    read -rp "SOCKS Port [1434]: " prt
    SOCKS_PORT="${prt:-1434}"
    
    cat > "$CONFIG_FILE" << EOF
SSH_HOST="$SSH_HOST"
SSH_USER="$SSH_USER"
SOCKS_PORT="$SOCKS_PORT"
EOF
    
    chown "$ACTUAL_USER":"$ACTUAL_USER" "$CONFIG_FILE"
    log_info "Configuration saved!"
    echo ""
    echo "Run: sudo $0 start"
}

#==============================================================================
# INSTALL REDSOCKS
#==============================================================================
install() {
    check_root
    log_step "Installing redsocks..."
    
    # Check if already installed
    if command -v redsocks &>/dev/null; then
        log_info "redsocks already installed: $(which redsocks)"
        redsocks -h 2>&1 | head -3
        return 0
    fi
    
    # Try to install
    log_step "Updating package lists..."
    if ! apt update 2>&1 | tail -5; then
        log_err "apt update failed"
        return 1
    fi
    
    log_step "Installing redsocks package..."
    if ! apt install -y redsocks 2>&1 | tail -10; then
        log_err "apt install redsocks failed"
        log_warn "redsocks might not be available in Parrot OS repos"
        log_warn "You may need to compile from source or use an alternative"
        return 1
    fi
    
    # Verify
    if command -v redsocks &>/dev/null; then
        log_info "redsocks installed successfully"
    else
        log_err "redsocks install completed but binary not found"
        return 1
    fi
}

#==============================================================================
# START
#==============================================================================
start() {
    check_root
    [[ -f "$CONFIG_FILE" ]] && source "$CONFIG_FILE" || { log_err "Run configure first"; exit 1; }
    
    echo ""
    echo -e "${CYAN}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║         Starting REDSOCKS VPN (Simple & Working!)         ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    # 1. Start SSH Tunnel
    log_step "Starting SSH tunnel..."
    
    # Kill existing
    pkill -f "ssh -D ${SOCKS_PORT}" 2>/dev/null || true
    
    # Start new
    log_info "Connecting to $SSH_USER@$SSH_HOST..."
    if ! sudo -u "$ACTUAL_USER" ssh -D "$SOCKS_PORT" -N -f \
         -o StrictHostKeyChecking=accept-new \
         -o ServerAliveInterval=30 \
         -o ServerAliveCountMax=3 \
         -o TCPKeepAlive=yes \
         "${SSH_USER}@${SSH_HOST}" 2>&1; then
        log_err "SSH command failed"
        log_warn "Check if you can manually SSH: ssh $SSH_USER@$SSH_HOST"
        exit 1
    fi
    
    sleep 2
    
    if ! pgrep -f "ssh -D $SOCKS_PORT" >/dev/null; then
        log_err "SSH tunnel process not found"
        log_warn "The SSH command may have failed silently"
        exit 1
    fi
    
    log_info "SSH tunnel running (PID: $(pgrep -f 'ssh -D $SOCKS_PORT'))"
    
    # 2. Test SOCKS proxy
    log_step "Testing SOCKS proxy..."
    if ! timeout 3 bash -c "</dev/tcp/127.0.0.1/$SOCKS_PORT" 2>/dev/null; then
        log_err "SOCKS proxy not responding on 127.0.0.1:$SOCKS_PORT"
        log_warn "SSH tunnel is running but SOCKS port not listening"
        pkill -f "ssh -D $SOCKS_PORT"
        exit 1
    fi
    log_info "SOCKS proxy listening on 127.0.0.1:$SOCKS_PORT"
    
    # 3. Create redsocks config
    log_step "Configuring redsocks..."
    cat > "$REDSOCKS_CONF" << EOF
base {
    log_debug = off;
    log_info = on;
    log = "file:/tmp/redsocks.log";
    daemon = on;
    redirector = iptables;
}

redsocks {
    local_ip = 127.0.0.1;
    local_port = 12345;
    ip = 127.0.0.1;
    port = $SOCKS_PORT;
    type = socks5;
}
EOF
    
    # 4. Start redsocks
    log_step "Starting redsocks..."
    killall redsocks 2>/dev/null || true
    
    if ! redsocks -c "$REDSOCKS_CONF" 2>&1 | tee /tmp/redsocks_start.log; then
        log_err "redsocks command failed"
        cat /tmp/redsocks_start.log
        exit 1
    fi
    
    sleep 2
    
    if ! pgrep redsocks >/dev/null; then
        log_err "redsocks failed to start"
        log_warn "Check logs: cat /tmp/redsocks.log"
        [[ -f /tmp/redsocks.log ]] && tail -20 /tmp/redsocks.log
        exit 1
    fi
    
    log_info "redsocks started (PID: $(pgrep redsocks))"
    
    # 5. Setup iptables
    log_step "Configuring iptables..."
    
    # Create REDSOCKS chain
    iptables -t nat -N REDSOCKS 2>/dev/null || iptables -t nat -F REDSOCKS
    
    # Exclude local traffic
    iptables -t nat -A REDSOCKS -d 0.0.0.0/8 -j RETURN
    iptables -t nat -A REDSOCKS -d 10.0.0.0/8 -j RETURN
    iptables -t nat -A REDSOCKS -d 127.0.0.0/8 -j RETURN
    iptables -t nat -A REDSOCKS -d 169.254.0.0/16 -j RETURN
    iptables -t nat -A REDSOCKS -d 172.16.0.0/12 -j RETURN
    iptables -t nat -A REDSOCKS -d 192.168.0.0/16 -j RETURN
    iptables -t nat -A REDSOCKS -d 224.0.0.0/4 -j RETURN
    iptables -t nat -A REDSOCKS -d 240.0.0.0/4 -j RETURN
    
    # Exclude SSH server
    iptables -t nat -A REDSOCKS -d "$SSH_HOST" -j RETURN
    
    # Redirect everything else to redsocks
    iptables -t nat -A REDSOCKS -p tcp -j REDIRECT --to-ports 12345
    
    # Apply to OUTPUT chain
    iptables -t nat -A OUTPUT -p tcp -j REDSOCKS
    
    log_info "iptables configured"
    
    # 6. Backup and set DNS
    log_step "Configuring DNS..."
    cp /etc/resolv.conf /tmp/resolv.conf.backup 2>/dev/null || true
    echo -e "nameserver 8.8.8.8\nnameserver 1.1.1.1" > /etc/resolv.conf
    log_info "DNS configured"
    
    echo ""
    echo -e "${GREEN}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║          REDSOCKS VPN is now ACTIVE!                       ║${NC}"
    echo -e "${GREEN}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "  Method:    ${CYAN}iptables + redsocks (like proxychains)${NC}"
    echo -e "  SSH:       ${CYAN}$SSH_USER@$SSH_HOST${NC}"
    echo -e "  SOCKS:     ${CYAN}127.0.0.1:$SOCKS_PORT${NC}"
    echo ""
    
    log_step "Testing connectivity..."
    sleep 2
    local ext_ip=$(timeout 10 curl -s https://api.ipify.org 2>/dev/null || echo "N/A")
    if [[ "$ext_ip" != "N/A" ]]; then
        echo -e "  ${GREEN}✓${NC} External IP: ${CYAN}$ext_ip${NC}"
        log_info "VPN is working!"
    else
        log_warn "Could not verify external IP"
    fi
    
    echo ""
}

#==============================================================================
# STOP
#==============================================================================
stop() {
    check_root
    [[ -f "$CONFIG_FILE" ]] && source "$CONFIG_FILE"
    
    log_step "Stopping REDSOCKS VPN..."
    
    # Stop redsocks
    killall redsocks 2>/dev/null || true
    log_info "redsocks stopped"
    
    # Stop SSH
    pkill -f "ssh -D ${SOCKS_PORT:-1434}" 2>/dev/null || true
    log_info "SSH tunnel stopped"
    
    # Remove iptables rules
    iptables -t nat -D OUTPUT -p tcp -j REDSOCKS 2>/dev/null || true
    iptables -t nat -F REDSOCKS 2>/dev/null || true
    iptables -t nat -X REDSOCKS 2>/dev/null || true
    log_info "iptables rules removed"
    
    # Restore DNS
    [[ -f /tmp/resolv.conf.backup ]] && cp /tmp/resolv.conf.backup /etc/resolv.conf
    log_info "DNS restored"
    
    # Cleanup
    rm -f "$REDSOCKS_CONF" /tmp/redsocks.log
    
    echo ""
    log_info "VPN stopped"
    echo ""
}

#==============================================================================
# STATUS
#==============================================================================
status() {
    echo ""
    echo -e "${CYAN}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║              REDSOCKS VPN Status                           ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    # redsocks
    if pgrep redsocks >/dev/null; then
        echo -e "  redsocks:  ${GREEN}● RUNNING${NC}"
    else
        echo -e "  redsocks:  ${RED}● STOPPED${NC}"
    fi
    
    # SSH
    if pgrep -f "ssh -D" >/dev/null; then
        echo -e "  SSH:       ${GREEN}● CONNECTED${NC}"
    else
        echo -e "  SSH:       ${RED}● DISCONNECTED${NC}"
    fi
    
    # iptables
    if iptables -t nat -L OUTPUT | grep -q REDSOCKS; then
        echo -e "  iptables:  ${GREEN}● ACTIVE${NC}"
    else
        echo -e "  iptables:  ${RED}● INACTIVE${NC}"
    fi
    
    # Test
    echo ""
    echo -e "${YELLOW}Connectivity:${NC}"
    if timeout 3 ping -c 1 8.8.8.8 &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} Internet: Connected"
        local ext_ip=$(timeout 5 curl -s https://api.ipify.org 2>/dev/null || echo "Unknown")
        echo -e "  ${GREEN}✓${NC} External IP: $ext_ip"
    else
        echo -e "  ${RED}✗${NC} Internet: No connection"
    fi
    
    echo ""
}

#==============================================================================
# MAIN
#==============================================================================
case "$1" in
    configure) configure ;;
    install) install ;;
    start) start ;;
    stop) stop ;;
    status) status ;;
    *)
        echo "REDSOCKS VPN v1.0 (Like Proxychains, System-Wide)"
        echo "Usage: $0 {configure|install|start|stop|status}"
        echo ""
        echo "Commands:"
        echo "  configure - Setup SSH tunnel details"
        echo "  install   - Install redsocks package"
        echo "  start     - Start transparent proxy"
        echo "  stop      - Stop proxy and restore network"
        echo "  status    - Show current status"
        exit 1
        ;;
esac
