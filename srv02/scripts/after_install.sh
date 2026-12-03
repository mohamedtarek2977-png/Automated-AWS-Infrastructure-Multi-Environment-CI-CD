#!/bin/bash

set -e

echo "Creating Application Service..."

cat > /etc/systemd/system/srv02.service << EOF
[Unit]
Description=SRV02 Application Service
After=network.target

[Service]
Type=simple
User=ubuntu
WorkingDirectory=/home/ubuntu/srv02
ExecStart=/usr/bin/dotnet /home/ubuntu/srv02/srv02.dll
Restart=on-failure
RestartSec=5
Environment=DOTNET_CLI_HOME=/home/ubuntu

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload

systemctl enable srv02

echo "After Install Completed"