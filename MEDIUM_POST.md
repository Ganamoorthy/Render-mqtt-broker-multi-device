# 🚀 How I Built a Free, Production-Ready Multi-Device MQTT Broker on Render Using WebSockets & ESP32

### Bypassing raw TCP cloud limitations, embedding real-time web dashboards directly into Mosquitto, and streaming hardware telemetry via native ESP-IDF v5 WebSockets.

---

## 🧩 1. The Dilemma: Why Most Cloud MQTT Tutorials Fail

If you have ever tried to deploy an Eclipse Mosquitto MQTT broker on modern PaaS cloud platforms like Render, Railway, Heroku, or Cloud Run, you likely hit a brick wall.

Standard MQTT operates over raw TCP on ports:
* **1883** → Unencrypted MQTT
* **8883** → MQTT over TLS

However, free and standard cloud container services **strictly block raw TCP ports**. They only expose HTTP/HTTPS traffic on ports 80 and 443.

The standard advice you find online is frustrating:
> 💬 *"You have to pay $6–$20/month for a full Linux VPS (AWS EC2, DigitalOcean) or pay for a metered commercial broker."*

I wanted a 100% free, production-grade, highly secure multi-tenant MQTT gateway that could run on Render’s free tier, serve an embedded web control dashboard, enforce strict per-device security, and connect physical ESP32 microcontrollers seamlessly.

So, I engineered an end-to-end architecture to achieve exactly that.

---

## 🏗️ 2. The Architectural Blueprint

Instead of fighting cloud container restrictions, we can lean into them using **MQTT over Secure WebSockets (`wss://`)**.

### 🔄 The basic communication flow

```text
ESP32
│
│ MQTT over Secure WebSockets
│ WSS / Port 443
▼
Render
│
▼
Mosquitto MQTT Broker
│
├── Web Dashboard
│
├── Authentication
│
└── ACL Security
```

---

## ⚡ 3. The 5 Core Engineering Breakthroughs

### ① ☁️ Zero-Cost Cloud Hosting with Free SSL & Firewall Bypass
By binding Eclipse Mosquitto to listen strictly as a WebSocket listener on the port assigned by Render (`$PORT` / `10000`), Render’s edge proxy automatically handles HTTPS/WSS termination on standard port 443.

#### 🔐 What this gives us:
* **Zero SSL maintenance:** No manual Certbot scripts or expiring local `.crt`/`.key` files inside the container.
* **Firewall traversal:** Because traffic runs over standard WebSocket port 443, devices can connect even from behind strict enterprise, university, or cellular firewalls that block port 1883.

---

### ② 🖥️ Single-Container Dual Duty: Broker & Web UI on the Same Port
Normally, developers deploy two separate services:
```text
MQTT Broker + Web Server (Nginx / Node.js)
```

Using Mosquitto 2.x’s `http_dir` directive, our single container serves the static HTML/JS dashboard on the exact same port:

```text
🌍 Browser
https://your-service.onrender.com/
↓
Device Dashboard

📡 MQTT Client
wss://your-service.onrender.com:443
↓
MQTT Broker
```

**Result:** Zero extra RAM, zero extra containers, zero extra cost.

---

### ③ 🔑 Dynamic In-Memory Credential Provisioning
Cloud containers are ephemeral: local files are wiped on restarts.
Traditional Mosquitto setups rely on manual `mosquitto_passwd` terminal commands, which don't survive restarts.

I built a custom `docker-entrypoint.sh` startup script that parses an environment variable at boot time:
```bash
MQTT_DEVICES="admin:MyPassword,esp32_01:devicePass123,esp32_02:devicePass456"
```
Every time the container boots, it hashes passwords in memory and configures access rules on the fly.

#### ⚙️ Device management
You can provision or revoke devices directly from the **Render Cloud Dashboard** without touching code or redeploying.

---

### ④ 🔒 Strict Multi-Tenant Topic Sandboxing
Security is paramount in multi-device systems.
Using dynamic Mosquitto ACL patterns:
```text
pattern readwrite devices/%u/#
```

#### 🛡️ Device isolation
* Device `esp32_device_01` can only publish and subscribe to `devices/esp32_device_01/#`.
* It is mathematically blocked from intercepting or tampering with other devices.
* The `admin` user retains root authority (`#`) to monitor telemetry and dispatch commands to all devices.

This creates a clean separation between devices while maintaining centralized administrative control.

---

### ⑤ ⚡ Native ESP32 Hardware Integration — No Flaky Third-Party Libraries
99% of Arduino tutorials use `PubSubClient`, which cannot handle WebSockets.
Typical workarounds wrap third-party WebSocket libraries around an MQTT parser, leading to heap fragmentation, memory leaks, and spontaneous crashes.

Instead, we tapped into the **native ESP-IDF `esp-mqtt` client** built directly into the ESP32 silicon.

#### 🚀 Key implementation features
* **True C-level WSS transport:** Blazing fast, rock-solid stability.
* **Modern ESP32 Core 3.x / ESP-IDF v5 nested struct support:** Fully compatible with the newest Arduino ESP32 core release.
* **Zero hardcoded certificates:** Uses `esp_crt_bundle_attach` to validate Render’s public SSL certificate using the ESP32’s built-in Mozilla root CA bundle.

---

## 🐳 4. Code Deep Dive

### Dockerfile
```dockerfile
FROM eclipse-mosquitto:latest

RUN mkdir -p /mosquitto/config /mosquitto/data /mosquitto/log /mosquitto/http

COPY mosquitto.conf /mosquitto/config/mosquitto.conf
COPY aclfile /mosquitto/config/aclfile
COPY test-client.html /mosquitto/http/index.html
COPY docker-entrypoint.sh /docker-entrypoint.sh

RUN chmod +x /docker-entrypoint.sh

EXPOSE 10000

ENTRYPOINT ["/docker-entrypoint.sh"]
```

### ⚡ The ESP32 Client (`esp32_websocket_client.ino`)
Here is how we configure native secure WebSockets with backward/forward compatibility for both ESP32 Core 2.x and Core 3.x:

```cpp
#include <WiFi.h>
#include "esp_idf_version.h"
#include "mqtt_client.h"
#include "esp_crt_bundle.h"

const char* WIFI_SSID     = "YOUR_WIFI_SSID";
const char* WIFI_PASSWORD = "YOUR_WIFI_PASSWORD";
const char* BROKER_URI    = "wss://your-service.onrender.com:443";
const char* DEVICE_ID     = "esp32_device_01";
const char* MQTT_USERNAME = "esp32_device_01";
const char* MQTT_PASSWORD = "secret_password";

esp_mqtt_client_handle_t mqtt_client = NULL;

void initMQTT() {
    esp_mqtt_client_config_t mqtt_cfg = {};

#if ESP_IDF_VERSION >= ESP_IDF_VERSION_VAL(5, 0, 0)
    // ESP32 Arduino Core 3.x+ (ESP-IDF v5.x nested struct layout)
    mqtt_cfg.broker.address.uri = BROKER_URI;
    mqtt_cfg.broker.verification.crt_bundle_attach = esp_crt_bundle_attach;
    mqtt_cfg.credentials.client_id = DEVICE_ID;
    mqtt_cfg.credentials.username = MQTT_USERNAME;
    mqtt_cfg.credentials.authentication.password = MQTT_PASSWORD;
    mqtt_cfg.session.last_will.topic = "devices/esp32_device_01/status";
    mqtt_cfg.session.last_will.msg = "{\"status\":\"offline\"}";
    mqtt_cfg.session.last_will.qos = 1;
    mqtt_cfg.session.last_will.retain = 1;
#else
    // Core 2.x fallback
    mqtt_cfg.uri = BROKER_URI;
    mqtt_cfg.crt_bundle_attach = esp_crt_bundle_attach;
    mqtt_cfg.client_id = DEVICE_ID;
    mqtt_cfg.username = MQTT_USERNAME;
    mqtt_cfg.password = MQTT_PASSWORD;
    mqtt_cfg.transport = MQTT_TRANSPORT_OVER_WSS;
#endif

    mqtt_client = esp_mqtt_client_init(&mqtt_cfg);
    esp_mqtt_client_register_event(
        mqtt_client,
        (esp_mqtt_event_id_t)ESP_EVENT_ANY_ID,
        mqtt_event_handler,
        NULL
    );
    esp_mqtt_client_start(mqtt_client);
}
```

---

## 🌍 5. The Result: A Production-Grade IoT Ecosystem

Once deployed:

### 1️⃣ ESP32
The ESP32 boots up, establishes Wi-Fi, handshakes over:
`wss://...:443`
and publishes its online status and streams live sensor telemetry every 5 seconds.

### 2️⃣ Python Simulator
The Python Simulator (`paho-mqtt` over WebSockets) allows instant multi-device testing from any computer.

### 3️⃣ Web Dashboard
The Web Dashboard provides:
* 📊 Real-time telemetry gauges
* 🟢 Connectivity status
* 🎛️ Command terminal
* 🔌 Remote relay and actuator control

---

## 🔑 6. Key Takeaways

1. 💰 **You don’t need a paid VPS for small-to-medium IoT applications**  
   Containerized WebSockets over port 443 unlock free cloud tiers with automatic SSL.

2. ⚡ **Native ESP-IDF is vastly superior to Arduino wrappers**  
   Native `esp-mqtt` avoids memory leaks and heap crashes when dealing with secure WebSockets on ESP32.

3. 🐳 **Smart container design**  
   Dual-purpose port + entrypoint-based auth generation eliminates the need for multi-container architectures.

---

## 🔗 Open-Source Repository

The complete source code, Docker configs, web UI, Python simulator, and ESP32 sketch are available on GitHub:

👉 [GitHub: Render-mqtt-broker-multi-device](https://github.com/Ganamoorthy/Render-mqtt-broker-multi-device)

⭐ **If this architecture helps your IoT projects:**  
Feel free to give the repository a star ⭐️ and drop a clap 👏 on Medium!

---

### 🚀 Built with
`ESP32` · `ESP-IDF` · `MQTT` · `Eclipse Mosquitto` · `WebSockets` · `WSS` · `Docker` · `Render` · `Python` · `HTML/JS`
