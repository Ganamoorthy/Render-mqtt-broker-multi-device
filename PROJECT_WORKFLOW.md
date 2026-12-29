# Project Workflow: From Start to End

This guide explains how the multi-device MQTT broker works, one step at a time. Read it from top to bottom the first time. Setup details are in [README.md](README.md).

**In one sentence:** your ESP32 devices send their data to a broker in the cloud, the broker checks who they are and what they may do, and a dashboard shows the data and sends commands back.

**Think of a post office.** The broker is the post office. A device is a person with an ID card (its login). A topic is the address on the letter. The post office checks the ID card, checks that you may use that address, and then delivers the letter.

| Part | What you will learn |
|---|---|
| [1. The big picture](#1-the-big-picture) | The parts and how they connect |
| [2. Start: from your code to a live broker](#2-start-from-your-code-to-a-live-broker) | The deploy pipeline |
| [3. Inside the start script](#3-inside-the-start-script) | What happens before the broker runs |
| [4. Middle: a device connects](#4-middle-a-device-connects) | From Wi-Fi to "online" |
| [5. Middle: messages move](#5-middle-messages-move) | Data one way, commands the other way |
| [6. The topic rules](#6-the-topic-rules) | Who may send and read what |
| [7. End: a device disconnects](#7-end-a-device-disconnects) | How "offline" works, and what is lost |
| [8. Which file does what](#8-which-file-does-what) | Where to look in the code |
| [9. Learn it step by step](#9-learn-it-step-by-step) | Small exercises on your own PC |
| [10. When something goes wrong](#10-when-something-goes-wrong) | Quick checks |
| [11. Word list](#11-word-list) | Simple meanings of technical words |

**Colours in the diagrams:** blue is the device or your PC, purple is the broker, yellow is the dashboard or a question, green is a good result or a cloud step, and red is stopped or refused.

---

## 1. The big picture

![Devices and the dashboard both connect through a secure door on Render to the Mosquitto broker](docs/workflow/1-big-picture.svg)

| Part | Its job |
|---|---|
| **ESP32 device** | Sends its data and listens for its own commands |
| **Python simulator** | Pretends to be a device, so you can test without hardware |
| **Render** | Runs the broker in the cloud and encrypts the connection |
| **Mosquitto broker** | Checks logins and topic rules, then passes messages on |
| **Dashboard** | A web page that shows messages and sends commands |

Devices never talk to each other or to the dashboard directly. Everything goes through the broker.

---

## 2. Start: from your code to a live broker

![Seven steps: edit the code, git push, Render starts a deploy, Docker builds, start script runs, broker starts, live](docs/workflow/2-deploy.svg)

1. **Edit the code** on your PC.
2. **Push it.** `git push` sends the code to GitHub.
3. **Render sees the push** and starts a new deploy. If it doesn't, click **Manual Deploy** in Render.
4. **Docker builds the image.** The `Dockerfile` takes Mosquitto 2.0.23 and adds your settings, rules and dashboard page.
5. **The start script runs.** It prepares the port and the logins. Part 3 shows this in detail.
6. **The broker starts.** The log shows `mosquitto version 2.0.23 running`.
7. **It is live.** Devices connect to `wss://<your-app>.onrender.com:443`, and the dashboard page opens at `https://<your-app>.onrender.com`.

**Before the first deploy,** set `MQTT_DEVICES` in Render's **Environment** tab. It is the list of logins:

```text
admin:<password>,esp32_01:<password>,esp32_02:<password>
```

---

## 3. Inside the start script

![Flowchart: set the port, look for a password file, otherwise create one from the Render settings, stop if there is no valid login, then start the broker](docs/workflow/3-startup.svg)

| Step | What happens | Why |
|---|---|---|
| 1. Container starts | `docker-entrypoint.sh` runs first | It prepares everything for the broker |
| 2. Set the port | The port from Render's `PORT` is written into the settings | The broker must listen where Render sends traffic |
| 3. Create the password file | Each `name:password` pair is saved in scrambled (hashed) form | The file never holds the plain passwords |
| 4. Lock the files | Only the broker's own user can read them | Protects the logins |
| 5. Broker is running | Mosquitto waits for connections | Ready for devices |

If there is no login at all, the script **stops with an error**. This is on purpose: a broker with well-known default passwords would be open to anyone.

---

## 4. Middle: a device connects

![Seven steps from joining Wi-Fi to sending data, with a rejected path for a wrong login](docs/workflow/4-connect.svg)

1. **Join Wi-Fi.** The ESP32 connects to your network.
2. **Open a secure link.** It opens `wss://` on port 443 and checks the server's certificate.
3. **Send the login.** The username is the device's name, such as `esp32_01`.
4. **Accepted.** The broker uses the username as the device's ID, so one device can't pretend to be another.
5. **Listen for commands** on its own command topic.
6. **Say "online"** on its status topic. The broker keeps this last status for anyone who connects later.
7. **Ready.** The device starts sending data.

A wrong or missing login is rejected at step 3.

**One login, one connection.** If a second connection uses the same username, the first one is disconnected. Give every device and every open dashboard its own login.

---

## 5. Middle: messages move

![Data goes from the ESP32 to the dashboard, commands go from the dashboard to the ESP32, and each is checked by the broker](docs/workflow/5-messages.svg)

### Example A: a temperature reading

| Step | What happens |
|---|---|
| 1 | `esp32_01` sends `{"temp": 24.6, "humidity": 55.1}` to `devices/esp32_01/telemetry` |
| 2 | The broker checks the rule: this is the device's own topic, so it is allowed |
| 3 | The dashboard asked for `devices/+/telemetry`, where `+` means "any device" |
| 4 | The reading appears in the **Live Message Feed** |
| 5 | The ESP32 sends the next reading after 5 seconds. The Python simulator sends every 3 seconds |

### Example B: a command

| Step | What happens |
|---|---|
| 1 | You type `devices/esp32_01/command` as the topic, write the command and press **Publish Message** |
| 2 | The broker checks that this user may send commands |
| 3 | Only `esp32_01` receives it |
| 4 | The example sketch **prints the command** on the Serial Monitor |

To make a command switch a real relay or LED, add your code at `MQTT_EVENT_DATA` in the ESP32 sketch. The example there is only a comment.

---

## 6. The topic rules

Every topic has the same shape: `devices/<device name>/<type>`.

| Type | Meaning | The device itself | Another device | `dashboard` user | `admin` user |
|---|---|---|---|---|---|
| `telemetry` | Sensor data | Send | No access | Read | Send and read |
| `status` | Online or offline | Send | No access | Read | Send and read |
| `command` | Orders for the device | Read | No access | Send | Send and read |

The rules are in `aclfile`. The key part is `%u`, which the broker replaces with the username. So `devices/%u/telemetry` becomes `devices/esp32_01/telemetry` for `esp32_01`, and one rule covers every device.

**A refused message is dropped silently.** The sender gets no error, so check the username and topic first when data is missing.

---

## 7. End: a device disconnects

![The connection is lost, the broker notices and announces offline, the dashboard sees it, and the device keeps trying to reconnect](docs/workflow/6-end.svg)

The device can't say goodbye when its power fails. So when it first connects, it leaves a message with the broker: "if I disappear, tell everyone I am offline." This is called the **last will**.

The broker may notice at once, or it may wait for missed check-in signals. For the ESP32 sketch that can take about 3 minutes.

| What ends | How it ends | What happens next |
|---|---|---|
| **One message** | It is delivered or dropped | The next reading comes a few seconds later |
| **A device's connection** | Power or Wi-Fi fails | The status becomes `offline`, and the ESP32 tries again about every 10 seconds |
| **The dashboard** | You press **Disconnect** or close the page | Devices keep sending, and you must connect and subscribe again |
| **The broker** | A new deploy, a restart, or free-plan sleep | Devices reconnect when it is back |

### What is lost?

The broker passes messages on. It is **not a database**.

- Old readings are not saved. The dashboard shows only what arrives while it is connected and subscribed.
- A command sent while a device is offline is not delivered later.
- After a broker restart, the last known statuses are gone until the devices connect again.
- Render's free plan sleeps after 15 minutes without traffic. Regular device data normally keeps it awake.

---

## 8. Which file does what

| File | Its job | Used in |
|---|---|---|
| `Dockerfile` | Recipe for the broker's container | Part 2 |
| `docker-entrypoint.sh` | Sets the port and logins, then starts the broker | Part 3 |
| `mosquitto.conf` | The broker's settings | Parts 3 and 4 |
| `aclfile` | The topic rules | Part 6 |
| `test-client.html` | The dashboard web page | Part 5 |
| `examples/esp32_websocket_client.ino` | Program for the ESP32 | Parts 4, 5 and 7 |
| `examples/python_device_simulator.py` | A pretend device | Part 9 |
| `docker-compose.yml` | Runs the broker on your own PC | Part 9 |
| `pwfile.example` | Shows what a password file looks like | Part 3 |

---

## 9. Learn it step by step

Do these on your own PC, in order. You need Docker Desktop and Python. The logins below work only on your local broker.

**1. Start the broker**

```bash
docker compose up --build
```

Look for `mosquitto version 2.0.23 running`. Compare the lines above it with the diagram in part 3.

**2. Open the dashboard**

Open `http://localhost:10000`. Keep the settings (`localhost`, `10000`, `ws`, `admin`, `admin123`) and press **Connect**, then **Subscribe**. Next, change the topic filter to `devices/+/status` and press **Subscribe** again.

**3. Start a pretend device** in a second terminal

```bash
pip install paho-mqtt
python examples/python_device_simulator.py --host localhost --port 10000 --protocol ws --device-id sensor_node_02 --username sensor_node_02 --password sensor123
```

You should see its `online` status and a new reading every 3 seconds on the dashboard.

**4. Send a command**

On the dashboard, publish to `devices/sensor_node_02/command`. The simulator prints `[COMMAND RECEIVED]`.

**5. Watch it go offline**

Close the simulator's terminal window. The dashboard shows `offline`. That is the last will from part 7.

**6. Try to break the rules**

```bash
python examples/python_device_simulator.py --host localhost --port 10000 --protocol ws --device-id sensor_node_02 --username esp32_device_01 --password device123
```

This device logs in as `esp32_device_01` but tries to send data as `sensor_node_02`. The simulator says "published", but nothing appears on the dashboard, because the broker dropped it.

**7. Try a wrong password**

Run the command from exercise 3 with a wrong password. The connection fails with `Not authorized`.

**8. Finish**

Press `Ctrl+C` in the broker's terminal, then run `docker compose down`.

**9. Now use the real thing**

Put your Wi-Fi, broker address, device name and password in the ESP32 sketch and upload it. On your Render dashboard page, use your app's address, port `443` and `wss`. Never push a sketch that contains real passwords.

### Check yourself

<details><summary>Why can't <code>esp32_01</code> read commands for <code>esp32_02</code>?</summary>

The rule uses `%u`, so each device can read only the command topic that contains its own username.
</details>

<details><summary>Who sends the "offline" message when the power fails?</summary>

The broker. The device left that message with it when it connected.
</details>

<details><summary>Why does the broker stop if <code>MQTT_DEVICES</code> is missing?</summary>

Without logins it would need default passwords, and anyone could read those on GitHub.
</details>

---

## 10. When something goes wrong

| What you see | Check this |
|---|---|
| Deploy fails with `No pwfile found` | Set `MQTT_DEVICES` in Render |
| `Skipped an entry` in the log | Each login must be `name:password`, with a comma between logins |
| `Not authorized` | The username and password must match `MQTT_DEVICES` |
| Connected, but no data on the dashboard | Did you press **Subscribe**? Is the device's username the same as the name in its topic? |
| Two clients keep disconnecting each other | They use the same username |
| The first connection is slow | A sleeping free Render service takes about a minute to wake |

---

## 11. Word list

| Word | Simple meaning |
|---|---|
| **MQTT** | A light messaging system for small devices |
| **Broker** | The program in the middle that receives and passes on messages |
| **Topic** | The address of a message, such as `devices/esp32_01/status` |
| **Publish** | Send a message to a topic |
| **Subscribe** | Ask to receive messages from a topic |
| **Telemetry** | Data that a device sends, such as temperature |
| **Payload** | The content of a message |
| **ACL** | Access control list: the rules for who may use which topic |
| **WebSocket (`ws`, `wss`)** | A connection that stays open through a web port. `wss` is encrypted |
| **TLS** | The encryption that protects the connection |
| **Last will** | The message the broker sends for a device that disappears |
| **Retained message** | The last message on a topic, kept for people who subscribe later |
| **Docker image** | A package with the program and everything it needs |
| **Container** | A running copy of a Docker image |
| **Deploy** | Put a new version online |
| **Environment variable** | A setting stored in Render instead of in the code |
