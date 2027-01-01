# IoT stack on the demo EC2 instance

The `voltcare-ai` instance (see `ai-service/README.md`) also runs the rest of the
IoT chain, so the demo works without a laptop:

| Container | What it does |
|---|---|
| `voltcare-mosquitto` | MQTT broker, on a private Docker network (no port opened) |
| `voltcare-gateway` | MQTT → Salesforce, and Salesforce state → simulator |
| `voltcare-simulator` | the 12 simulated charging points |

All three use `--restart always`: they start again with the instance. Drive the
simulator from the **Control Center** tab in Salesforce (Start, Pause, speed,
demo commands).

## Deploy or update

From the deploying machine, with the SSH key and `gateway/.env` in place:

```bash
infrastructure/ec2/deploy-iot.sh
```

It copies the sources and `gateway/.env` (readable only by `ec2-user`), builds the
images on the instance and restarts the containers. Port 22 is open only to the
deploying machine's IP; if that IP changes, update the security group first.

## Useful commands on the instance

```bash
ssh -i ~/.ssh/voltcare-ai.pem ec2-user@35.180.14.248
sudo docker ps
sudo docker logs -f voltcare-simulator     # or voltcare-gateway
sudo docker restart voltcare-simulator
```

Do not run the simulator on a laptop at the same time: two simulators driving the
same charging points undo each other's sessions.

## API budget

While the simulator runs, it uses about 5,000 of the org's 15,000 daily API calls an
hour (12 points every 10 seconds, plus the gateway's sync). Pause it in the Control
Center when the demo is over, or stop the instance.
