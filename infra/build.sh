#!/bin/bash

set -e

# Update Packages
apt-get update

# Install .NET Runtime
echo "Installing .NET Runtime..."

apt-get install -y aspnetcore-runtime-6.0

echo ".NET Runtime is installed"

# Install CodeDeploy Agent Dependencies
echo "Installing CodeDeploy Agent dependencies..."

apt-get install -y ruby-full wget

# Download CodeDeploy Agent
cd /tmp

wget -O install \
    https://aws-codedeploy-{region}.s3.{region}.amazonaws.com/latest/install

# Install CodeDeploy Agent
chmod +x ./install

./install auto

# Enable and Start CodeDeploy Agent
systemctl enable codedeploy-agent
systemctl start codedeploy-agent

# Check CodeDeploy Agent
systemctl is-active codedeploy-agent

echo "EC2 Configuration Completed Successfully"