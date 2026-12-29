🚀 How I Built a Free, Production-Ready Multi-Device MQTT Broker on Render Using WebSockets & ESP32

Ever tried deploying an Eclipse Mosquitto MQTT broker on modern cloud container platforms like Render, Heroku, or Cloud Run and hit a wall?

Standard MQTT relies on raw TCP ports 1883 or 8883 — which free and serverless cloud container tiers strictly block. Most people assume you must pay for a dedicated VPS (EC2/DigitalOcean) or pay for hosted brokers.

I decided to solve this differently. 💡

By configuring Mosquitto in pure Secure WebSocket (WSS) mode on port 443, I engineered an end-to-end, zero-cost cloud IoT architecture with:

🔹 Free Cloud SSL & Firewall Bypass: Automatic edge TLS termination over standard port 443.
🔹 Dual-Duty Single Container: The same container serves both the real-time Web Dashboard (via Mosquitto’s http_dir) and the MQTT broker. Zero extra cost or RAM.
🔹 Dynamic Device Provisioning: Ephemeral environment-variable authentication (`MQTT_DEVICES`) with in-memory hashing on container boot.
🔹 Multi-Tenant ACL Isolation: Devices are sandboxed (`devices/%u/#`) so they can't eavesdrop on or tamper with other devices.
🔹 Native ESP32 ESP-IDF v5 Client: Bypasses flaky Arduino libraries like PubSubClient in favor of hardware-level WSS with native root CA validation (`esp_crt_bundle`).

Both the Python simulator and ESP32 hardware client connect seamlessly, stream live telemetry, and respond to remote commands in real time.

📖 Read the full deep-dive on Medium:
👉 https://medium.com/@sivadhasganamoorthy/how-i-built-a-free-production-ready-multi-device-mqtt-broker-on-render-using-websockets-esp32-dfb6c6b7f24a

⭐ Check out the open-source code on GitHub:
👉 https://github.com/Ganamoorthy/Render-mqtt-broker-multi-device

I'd love to hear your thoughts and feedback! 💬

#IoT #ESP32 #MQTT #Docker #WebSockets #CloudComputing #EmbeddedSystems #OpenSource #DevOps #Render
