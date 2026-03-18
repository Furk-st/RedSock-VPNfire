# SSH-Redsocks VPN

A robust, system-wide transparent SOCKS5 VPN solution using `redsocks` and `iptables` over an SSH tunnel. This project is ideal for environments where you need to route all TCP traffic through a remote server via SSH without the complexity of traditional VPN protocols.

## Features

- **System-Wide Transparent Proxying**: Routes all TCP traffic through the SSH tunnel.
- **Redsocks Integration**: Uses `redsocks` to redirect traffic from the transparent proxy to the SOCKS5 proxy.
- **SSH Dynamic Forwarding**: Automatically establishes an SSH tunnel with keep-alive settings.
- **DNS Leak Protection**: Configures custom DNS (Google/Cloudflare) while the VPN is active.
- **Passwordless Setup**: Includes a script to easily set up SSH keys for seamless connection.
- **Clean Cleanup**: Restores all `iptables` rules and network settings upon stopping.

## Prerequisites

- **OS**: Linux (Tested on Parrot OS/Debian/Ubuntu)
- **Dependencies**: `redsocks`, `iptables`, `ssh`, `curl`, `lsof`

## Installation

1. **Clone the repository**:
   ```bash
   git clone https://github.com/yourusername/ssh-redsocks-vpn.git
   cd ssh-redsocks-vpn
   ```

2. **Make scripts executable**:
   ```bash
   chmod +x redsocks-vpn.sh setup-ssh-key.sh
   ```

3. **Install dependencies**:
   ```bash
   sudo ./redsocks-vpn.sh install
   ```

## Usage

### 1. Set up SSH Key (Optional but Recommended)
Set up passwordless login to your remote server:
```bash
./setup-ssh-key.sh
```

### 2. Configure the VPN
Run the configuration wizard to set up your SSH host, username, and port:
```bash
./redsocks-vpn.sh configure
```

### 3. Start the VPN
```bash
sudo ./redsocks-vpn.sh start
```

### 4. Check Status
```bash
./redsocks-vpn.sh status
```

### 5. Stop the VPN
```bash
sudo ./redsocks-vpn.sh stop
```

## How it Works

1. **SSH Tunnel**: Starts an SSH dynamic port forward (`-D`) in the background.
2. **Redsocks**: Launches `redsocks` configured to use the local SOCKS5 port.
3. **iptables**: Creates a specialized chain to capture all outgoing TCP traffic and redirect it to the `redsocks` port (12345), while bypassing local networks and the SSH server itself to avoid routing loops.
4. **DNS**: Temporarily overrides `/etc/resolv.conf` to prevent DNS leaks and ensure resolution through the tunnel.

## Security Note

This script routes **TCP traffic only**. UDP traffic (except DNS) and ICMP (ping) may still leak through your default gateway depending on your system configuration.

## License

MIT
