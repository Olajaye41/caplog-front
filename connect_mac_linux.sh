#!/bin/bash
echo "Connecting to Laravel Backend VM..."
# MacOS/Linux cannot use SSH private keys stored directly on NTFS external drives 
# due to mandatory strict file permission checks (chmod 600).
# This script securely copies the key to a temporary local folder, connects, and deletes it.

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
KEY_FILE="$SCRIPT_DIR/vm_key.pem"
LOCAL_KEY="/tmp/caplog_vm_key_secure.pem"

cp "$KEY_FILE" "$LOCAL_KEY"
chmod 600 "$LOCAL_KEY"

ssh -i "$LOCAL_KEY" -o StrictHostKeyChecking=no busijaye41@35.246.121.148

rm -f "$LOCAL_KEY"
