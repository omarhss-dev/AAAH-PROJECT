#!/bin/bash
# ═══════════════════════════════════════════════════════
# Bootstrap script — AAAH PoC
# - Installe CloudWatch Agent
# - Lance une app web minimale (simule le service surveillé)
# - Configure le endpoint /health pour les health checks
# ═══════════════════════════════════════════════════════
set -euo pipefail

# ─────────────────────────────────────────
# CloudWatch Agent (métriques mémoire/disque,
# CPU est déjà natif via EC2 sans agent)
# ─────────────────────────────────────────
dnf install -y amazon-cloudwatch-agent

cat > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json << 'EOF'
{
  "metrics": {
    "namespace": "${project_name}/EC2",
    "metrics_collected": {
      "mem": { "measurement": ["mem_used_percent"] },
      "disk": { "measurement": ["used_percent"], "resources": ["/"] }
    }
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/log/aaah-app/app.log",
            "log_group_name": "/aaah/${environment}/app",
            "log_stream_name": "{instance_id}"
          }
        ]
      }
    }
  }
}
EOF

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s \
  -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

# ─────────────────────────────────────────
# App web minimale (Python http.server)
# Simule le service que l'agent va surveiller/réparer
# ─────────────────────────────────────────
mkdir -p /var/log/aaah-app
mkdir -p /opt/aaah-app

cat > /opt/aaah-app/app.py << 'PYEOF'
import http.server
import socketserver
import logging
import random
import time

logging.basicConfig(
    filename="/var/log/aaah-app/app.log",
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/health":
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"OK")
            logging.info("Health check OK")
        else:
            # Simule occasionnellement une erreur 500
            # (utile pour tester le cas "High Error Rate")
            if random.random() < 0.01:
                self.send_response(500)
                self.end_headers()
                logging.error("Internal Server Error simulated")
            else:
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"AAAH App Running")
                logging.info("Request served 200")

    def log_message(self, format, *args):
        pass  # Désactive le log stdout par défaut

with socketserver.TCPServer(("0.0.0.0", 8000), Handler) as httpd:
    httpd.serve_forever()
PYEOF

# ─────────────────────────────────────────
# Service systemd — pour pouvoir faire
# "systemctl restart aaah-app" via SSM (cas Service Down)
# ─────────────────────────────────────────
cat > /etc/systemd/system/aaah-app.service << 'EOF'
[Unit]
Description=AAAH PoC Demo App
After=network.target

[Service]
ExecStart=/usr/bin/python3 /opt/aaah-app/app.py
Restart=always
RestartSec=3
User=root

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable aaah-app.service
systemctl start aaah-app.service

echo "AAAH bootstrap terminé — app démarrée sur :8000"
