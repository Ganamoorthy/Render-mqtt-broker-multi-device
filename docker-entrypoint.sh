#!/bin/sh
set -e

# ==============================================================================
# Mosquitto Docker Entrypoint for Render
# ==============================================================================

CONFIG_FILE="/mosquitto/config/mosquitto.conf"
PWFILE="/mosquitto/config/pwfile"
ACLFILE="/mosquitto/config/aclfile"

echo "======================================================================"
echo " Starting Render MQTT Broker (Multi-Device over WebSocket)"
echo "======================================================================"

# ------------------------------------------------------------------------------
# 1. Dynamic Port Configuration (Render sets $PORT, default: 10000)
# ------------------------------------------------------------------------------
TARGET_PORT="${PORT:-10000}"
echo "--> Binding WebSocket listener to port: ${TARGET_PORT}"

# Replace WebSocket listener port in mosquitto.conf
if [ -f "$CONFIG_FILE" ]; then
    sed -i -E "s/^listener 10000/listener ${TARGET_PORT}/" "$CONFIG_FILE"
fi

# ------------------------------------------------------------------------------
# 2. Authentication & Credential Management
# ------------------------------------------------------------------------------
# Case A: Password file already mounted or copied into the container
if [ -s "$PWFILE" ]; then
    echo "--> Existing pwfile detected. Loading device credentials from file."

# Case B: Credentials supplied via Render Environment Variables
elif [ -n "$MQTT_DEVICES" ] || [ -n "$MQTT_USERNAME" ]; then
    echo "--> Generating pwfile from environment variables..."
    rm -f "$PWFILE" "$PWFILE.tmp"

    # Single admin / device user via MQTT_USERNAME and MQTT_PASSWORD
    if [ -n "$MQTT_USERNAME" ] && [ -n "$MQTT_PASSWORD" ]; then
        echo "--> Registering primary user: ${MQTT_USERNAME}"
        mosquitto_passwd -b -c "$PWFILE" "$MQTT_USERNAME" "$MQTT_PASSWORD"
    fi

    # Multiple devices via MQTT_DEVICES="dev1:pass1,dev2:pass2,admin:adminpass"
    if [ -n "$MQTT_DEVICES" ]; then
        echo "--> Registering device credentials from MQTT_DEVICES list..."
        # Set comma as delimiter
        OLD_IFS="$IFS"
        IFS=","
        for device_entry in $MQTT_DEVICES; do
            # Skip entries without a colon, or the name would also become the password
            case "$device_entry" in
                *:*) ;;
                *) echo "    ! Skipped an entry that is not in user:password format" >&2; continue ;;
            esac
            # Extract username and password (split on first colon)
            u=$(echo "$device_entry" | cut -d: -f1 | tr -d '[:space:]')
            p=$(echo "$device_entry" | cut -d: -f2- | tr -d '[:space:]')
            if [ -n "$u" ] && [ -n "$p" ]; then
                echo "    + Added device: $u"
                if [ ! -f "$PWFILE" ]; then
                    mosquitto_passwd -b -c "$PWFILE" "$u" "$p"
                else
                    mosquitto_passwd -b "$PWFILE" "$u" "$p"
                fi
            fi
        done
        IFS="$OLD_IFS"
    fi

# Case C: No credentials at all. Refuse to start instead of using known defaults.
else
    echo "[ERROR] No pwfile found and no credentials in the environment." >&2
    echo "        Set MQTT_DEVICES (for example admin:<password>,esp32_01:<password>)" >&2
    echo "        in the Render Dashboard, or supply a pwfile. Broker not started." >&2
    exit 1
fi

# Credentials were supplied, but none of them was a usable user:password pair
if [ ! -s "$PWFILE" ]; then
    echo "[ERROR] No valid credentials found. Check the format of MQTT_DEVICES" >&2
    echo "        (user:password,user:password) or set both MQTT_USERNAME and" >&2
    echo "        MQTT_PASSWORD. Broker not started." >&2
    exit 1
fi

# ------------------------------------------------------------------------------
# 3. Ownership and Permissions
# ------------------------------------------------------------------------------
chmod 0600 "$PWFILE"
if [ -f "$ACLFILE" ]; then
    chmod 0700 "$ACLFILE"
fi
chown -R mosquitto:mosquitto /mosquitto

# ------------------------------------------------------------------------------
# 4. Launch Mosquitto
# ------------------------------------------------------------------------------
echo "--> Launching Eclipse Mosquitto broker..."
exec /usr/sbin/mosquitto -c "$CONFIG_FILE"
