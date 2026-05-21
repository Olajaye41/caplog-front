#!/bin/bash
# Portable SSH connection script for Mac/Linux
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"
ssh -i "$SCRIPT_DIR/.ssh/gcp_rsa" -o StrictHostKeyChecking=no busijaye41@35.246.121.148
