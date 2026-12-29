#!/usr/bin/env python3
"""
Multi-Device Python MQTT Simulator over WebSocket
Connects to the Render MQTT broker using WebSockets (ws or wss).
Publishes telemetry and receives targeted device commands.

Requirements:
    pip install paho-mqtt

Pass the device password with --password or the MQTT_PASSWORD environment variable.
"""

import os
import sys
import time
import json
import random
import argparse
import paho.mqtt.client as mqtt

def parse_args():
    parser = argparse.ArgumentParser(description="Simulate an IoT device over MQTT WebSocket")
    parser.add_argument("--host", default="render-mqtt-broker-multi-device.onrender.com", help="Broker host")
    parser.add_argument("--port", type=int, default=443, help="Broker port (default: 443 for wss, 10000 for local ws)")
    parser.add_argument("--protocol", choices=["ws", "wss"], default="wss", help="WebSocket protocol (ws or wss)")
    parser.add_argument("--device-id", default="esp32_device_01", help="Unique Device ID")
    parser.add_argument("--username", default="esp32_device_01", help="Device username (must match device ID)")
    parser.add_argument("--password", default=os.environ.get("MQTT_PASSWORD"), help="Device password (default: $MQTT_PASSWORD)")
    parser.add_argument("--interval", type=int, default=3, help="Telemetry publish interval in seconds")
    args = parser.parse_args()
    if not args.password:
        parser.error("a device password is required: use --password or set MQTT_PASSWORD")
    return args

def on_connect(client, userdata, flags, rc, properties=None):
    device_id = userdata["device_id"]
    # Check connection success (compatible with paho-mqtt v1 and v2)
    success = (rc == 0) if isinstance(rc, int) else (not rc.is_failure)
    if success:
        print(f"[SUCCESS] Connected to MQTT broker over WebSocket as '{device_id}'", flush=True)
        command_topic = f"devices/{device_id}/command"
        status_topic = f"devices/{device_id}/status"
        
        # Subscribe to device-specific commands
        client.subscribe(command_topic, qos=1)
        print(f"[SUBSCRIBED] Listening for commands on: {command_topic}", flush=True)

        # Publish online status
        client.publish(status_topic, json.dumps({"status": "online", "device": device_id}), qos=1, retain=True)
    else:
        print(f"[ERROR] Connection failed with return code {rc}", flush=True)

def on_message(client, userdata, msg):
    print(f"\n[COMMAND RECEIVED] Topic: {msg.topic}", flush=True)
    try:
        payload = json.loads(msg.payload.decode())
        print(f"Payload (JSON): {json.dumps(payload, indent=2)}", flush=True)
    except Exception:
        print(f"Payload: {msg.payload.decode()}", flush=True)

def main():
    args = parse_args()
    telemetry_topic = f"devices/{args.device_id}/telemetry"
    status_topic = f"devices/{args.device_id}/status"

    print("=================================================================", flush=True)
    print(f" Simulating IoT Device: {args.device_id}", flush=True)
    print(f" Broker: {args.protocol}://{args.host}:{args.port}", flush=True)
    print(f" Telemetry topic: {telemetry_topic}", flush=True)
    print("=================================================================", flush=True)

    # Initialize MQTT client with WebSockets transport
    try:
        client = mqtt.Client(
            callback_api_version=mqtt.CallbackAPIVersion.VERSION2,
            client_id=args.device_id,
            transport="websockets",
            userdata={"device_id": args.device_id}
        )
    except (AttributeError, TypeError):
        # Fallback for paho-mqtt v1.x
        client = mqtt.Client(
            client_id=args.device_id,
            transport="websockets",
            userdata={"device_id": args.device_id}
        )

    client.username_pw_set(args.username, args.password)
    client.on_connect = on_connect
    client.on_message = on_message

    # Configure Last Will and Testament (LWT)
    client.will_set(status_topic, json.dumps({"status": "offline", "device": args.device_id}), qos=1, retain=True)

    # Configure TLS for secure wss connections (Render endpoints)
    if args.protocol == "wss":
        import ssl
        client.tls_set(cert_reqs=ssl.CERT_REQUIRED, tls_version=ssl.PROTOCOL_TLS_CLIENT)

    try:
        print(f"Connecting to {args.protocol}://{args.host}:{args.port}...", flush=True)
        client.connect(args.host, args.port, keepalive=60)
        client.loop_start()

        time.sleep(2) # Give connection a moment to establish

        iteration = 1
        while True:
            # Generate simulated sensor reading
            telemetry_data = {
                "deviceId": args.device_id,
                "temperature": round(24.0 + random.uniform(-1.5, 1.5), 2),
                "humidity": round(52.0 + random.uniform(-5.0, 5.0), 1),
                "battery": round(random.uniform(3.8, 4.2), 2),
                "count": iteration,
                "timestamp": int(time.time())
            }

            client.publish(telemetry_topic, json.dumps(telemetry_data), qos=1)
            print(f"[TELEMETRY #{iteration} PUBLISHED] {telemetry_data}", flush=True)
            iteration += 1
            time.sleep(args.interval)

    except KeyboardInterrupt:
        print("\n[STOPPING] Disconnecting device...", flush=True)
        client.publish(status_topic, json.dumps({"status": "offline", "device": args.device_id}), qos=1, retain=True)
        client.loop_stop()
        client.disconnect()
        print("Disconnected cleanly.", flush=True)

if __name__ == "__main__":
    main()
