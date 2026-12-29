# ==============================================================================
# Dockerfile: Multi-Device MQTT Broker over WebSocket for Render
# Base: Eclipse Mosquitto
# ==============================================================================

# Pinned: the dashboard relies on http_dir, so test before moving to a new version
FROM eclipse-mosquitto:2.0.23

LABEL maintainer="Render MQTT Multi-Device"
LABEL description="MQTT Broker over WebSocket designed for Render Docker Web Services"

# Create standard directories (including http directory for HTTP health checks & dashboard)
RUN mkdir -p /mosquitto/config /mosquitto/data /mosquitto/log /mosquitto/ssl /mosquitto/http

# Copy web test dashboard to serve as HTTP index page (satisfies Render HTTP health check)
COPY test-client.html /mosquitto/http/index.html

# Copy Mosquitto configuration and Access Control List (ACL)
COPY mosquitto.conf aclfile /mosquitto/config/

# Copy password file example and any optional local pwfile (wildcard avoids build failure if pwfile is absent)
COPY pwfile* /mosquitto/config/


# Copy and setup entrypoint script
COPY docker-entrypoint.sh /docker-entrypoint.sh
RUN chmod +x /docker-entrypoint.sh && \
    chown -R mosquitto:mosquitto /mosquitto

# Ports: 10000 (Render WebSocket), 1883 (Standard TCP MQTT), 8883 (MQTTS TLS)
EXPOSE 10000 1883 8883

# Set entrypoint to initialize ports and credentials before starting Mosquitto
ENTRYPOINT ["/docker-entrypoint.sh"]
