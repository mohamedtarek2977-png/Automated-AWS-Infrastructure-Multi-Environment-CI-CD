
#!/bin/bash

set -e

source ./output.sh

env="$1"

# Load Environment Configurations

case "$env" in

    qc)
        source ./conf-qc.sh
        ;;

    prod)
        source ./conf-prod.sh
        ;;

    *)
        error "Unknown Environment"
        echo "Usage: bash deploy.sh [qc|prod]"
        exit 1
        ;;

esac

# Application Ports
listener_port=80
app_port=8002

# Deployment Information
section "DEPLOYMENT"

echo "Project     : $project_name"
echo "Environment : $env"
echo "Region      : $region"

# Create Infrastructure
section "IAM"
source ./iam.sh

section "NETWORK"
source ./vpc.sh
section "SECURITY"
source ./security.sh
section "AUTO SCALING"
source ./autoscalinggroup.sh
section "DNS"
source ./dns.sh

# Deployment Completed
section "COMPLETED"
success "Deployment completed successfully"