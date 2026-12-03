#!/bin/bash

set -e

echo "Checking Application Service..."

if systemctl cat srv02.service > /dev/null 2>&1; then

    systemctl stop srv02

    echo "Application Stopped Successfully"

else

    echo "Application Service does not exist"

fi