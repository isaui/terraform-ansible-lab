#!/bin/bash
set -euxo pipefail

install -d -m 0755 /opt/webapp

instance_hostname="$(hostname)"

cat > /opt/webapp/index.html <<HTML
<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Terraform Web App Demo</title>
  </head>
  <body>
    <h1>Terraform Web App Demo</h1>
    <p>Served by <strong>${instance_hostname}</strong></p>
  </body>
</html>
HTML

cat > /etc/systemd/system/webapp.service <<'UNIT'
[Unit]
Description=Terraform demo web server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 -m http.server 80 --bind 0.0.0.0 --directory /opt/webapp
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now webapp.service
