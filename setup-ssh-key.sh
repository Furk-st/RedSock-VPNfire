#!/bin/bash

# SSH Key Setup Script
# This script generates an SSH key pair and copies it to a remote host
# for passwordless authentication

set -e

echo "======================================"
echo "SSH Key Setup for Passwordless Login"
echo "======================================"
echo

# Check if ssh-copy-id is available
if ! command -v ssh-copy-id &> /dev/null; then
    echo "Error: ssh-copy-id is not installed. Please install it first."
    echo "On Debian/Ubuntu: sudo apt install openssh-client"
    exit 1
fi

# Define SSH key path
SSH_KEY_DIR="$HOME/.ssh"
SSH_KEY_PATH="$SSH_KEY_DIR/id_rsa"

# Create .ssh directory if it doesn't exist
mkdir -p "$SSH_KEY_DIR"
chmod 700 "$SSH_KEY_DIR"

# Check if SSH key already exists
if [ -f "$SSH_KEY_PATH" ]; then
    echo "An SSH key already exists at $SSH_KEY_PATH"
    read -p "Do you want to use the existing key? (y/n): " use_existing
    
    if [ "$use_existing" != "y" ] && [ "$use_existing" != "Y" ]; then
        # Generate a new key with a different name
        timestamp=$(date +%Y%m%d_%H%M%S)
        SSH_KEY_PATH="$SSH_KEY_DIR/id_rsa_$timestamp"
        echo "Generating new SSH key at $SSH_KEY_PATH..."
        ssh-keygen -t rsa -b 4096 -f "$SSH_KEY_PATH" -N "" -C "$(whoami)@$(hostname)_$timestamp"
        echo "✓ New SSH key generated successfully!"
    else
        echo "✓ Using existing SSH key"
    fi
else
    # Generate new SSH key
    echo "Generating new SSH key..."
    ssh-keygen -t rsa -b 4096 -f "$SSH_KEY_PATH" -N "" -C "$(whoami)@$(hostname)"
    echo "✓ SSH key generated successfully!"
fi

echo
echo "Your public key:"
echo "======================================"
cat "${SSH_KEY_PATH}.pub"
echo "======================================"
echo

# Get remote server details
read -p "Enter remote username: " remote_user
read -p "Enter remote host address (IP or hostname): " remote_host
read -p "Enter remote port (press Enter for default 22): " remote_port

# Set default port if not provided
if [ -z "$remote_port" ]; then
    remote_port=22
fi

echo
echo "Copying SSH key to ${remote_user}@${remote_host}:${remote_port}..."
echo "You will be prompted for the password for the remote host."
echo

# If using a custom key path, specify it
if [ "$SSH_KEY_PATH" == "$HOME/.ssh/id_rsa" ]; then
    ssh-copy-id -p "$remote_port" "${remote_user}@${remote_host}"
else
    ssh-copy-id -i "$SSH_KEY_PATH" -p "$remote_port" "${remote_user}@${remote_host}"
fi

if [ $? -eq 0 ]; then
    echo
    echo "======================================"
    echo "✓ SSH key setup completed successfully!"
    echo "======================================"
    echo
    echo "You can now connect without a password using:"
    
    if [ "$SSH_KEY_PATH" == "$HOME/.ssh/id_rsa" ]; then
        if [ "$remote_port" == "22" ]; then
            echo "  ssh ${remote_user}@${remote_host}"
        else
            echo "  ssh -p ${remote_port} ${remote_user}@${remote_host}"
        fi
    else
        if [ "$remote_port" == "22" ]; then
            echo "  ssh -i $SSH_KEY_PATH ${remote_user}@${remote_host}"
        else
            echo "  ssh -i $SSH_KEY_PATH -p ${remote_port} ${remote_user}@${remote_host}"
        fi
    fi
    echo
else
    echo
    echo "✗ Failed to copy SSH key to remote host."
    echo "Please check your credentials and try again."
    exit 1
fi
