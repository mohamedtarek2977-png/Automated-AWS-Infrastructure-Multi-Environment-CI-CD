#!/bin/bash

set -e

echo "Starting Application..."

systemctl start srv02

systemctl is-active srv02

echo "Application Started Successfully"