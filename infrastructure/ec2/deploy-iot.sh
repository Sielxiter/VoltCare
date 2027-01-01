#!/usr/bin/env bash
# Deploy Mosquitto, the gateway and the simulator to the demo EC2 instance, next to
# the AI service. Run from anywhere on the deploying machine:
#   infrastructure/ec2/deploy-iot.sh
# The gateway's secrets are read from gateway/.env and copied to the instance
# (readable only by ec2-user); they never go into an image or the repository.
set -euo pipefail

HOST="${VOLTCARE_HOST:-ec2-user@35.180.14.248}"
KEY="${VOLTCARE_KEY:-$HOME/.ssh/voltcare-ai.pem}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SSH=(ssh -i "$KEY" -o LogLevel=ERROR "$HOST")

[ -f "$ROOT/gateway/.env" ] || { echo "gateway/.env is missing" >&2; exit 1; }

echo "Copying the sources to $HOST..."
tar -C "$ROOT" -czf - \
    --exclude=.env --exclude=.venv --exclude=__pycache__ --exclude=tests \
    gateway iot-simulator infrastructure/mosquitto |
    "${SSH[@]}" 'rm -rf ~/voltcare-iot/src && mkdir -p ~/voltcare-iot/src && tar -xzf - -C ~/voltcare-iot/src'

echo "Copying the gateway settings..."
"${SSH[@]}" 'umask 077 && cat > ~/voltcare-iot/gateway.env' < "$ROOT/gateway/.env"

echo "Building and starting the containers..."
"${SSH[@]}" 'bash -s' < "$ROOT/infrastructure/ec2/run-iot.sh"
