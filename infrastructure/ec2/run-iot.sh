#!/usr/bin/env bash
# Runs on the EC2 instance (called by deploy-iot.sh). Builds the gateway and
# simulator images and (re)starts the three containers on a private Docker
# network: no port is opened, the broker is reachable only by the two others.
# --restart always brings them back when the instance starts.
set -euo pipefail
cd ~/voltcare-iot

sudo docker network inspect voltcare >/dev/null 2>&1 || sudo docker network create voltcare >/dev/null
sudo docker build -q -t voltcare-gateway src/gateway >/dev/null
sudo docker build -q -t voltcare-simulator src/iot-simulator >/dev/null

for name in voltcare-simulator voltcare-gateway voltcare-mosquitto; do
    sudo docker rm -f "$name" >/dev/null 2>&1 || true
done

sudo docker run -d --name voltcare-mosquitto --network voltcare --restart always \
    -v "$PWD/src/infrastructure/mosquitto/mosquitto.conf:/mosquitto/config/mosquitto.conf:ro" \
    eclipse-mosquitto:2 >/dev/null
sudo docker run -d --name voltcare-gateway --network voltcare --restart always \
    --env-file gateway.env -e MQTT_HOST=voltcare-mosquitto -e MQTT_PORT=1883 -e DRY_RUN=false \
    voltcare-gateway >/dev/null
sudo docker run -d --name voltcare-simulator --network voltcare --restart always \
    -e MQTT_HOST=voltcare-mosquitto -e MQTT_PORT=1883 -e CHARGER_COUNT=12 \
    voltcare-simulator >/dev/null

sudo docker ps --filter name=voltcare --format '{{.Names}}: {{.Status}}'
