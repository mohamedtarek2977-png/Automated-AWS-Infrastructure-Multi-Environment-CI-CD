#!/bin/bash

# ==========================================
# Get Hosted Zone ID
# ==========================================
get-hosted-zone-id(){
    hosted_zone_id=$(aws route53 list-hosted-zones-by-name \
        --dns-name "$dns_name" \
        --query "HostedZones[?Name=='$dns_name.' && Config.PrivateZone==\`false\`].Id" \
        --output text)

    if [ -z "$hosted_zone_id" ]; then
        error "Hosted Zone $dns_name does not exist"
        exit 1
    else
        hosted_zone_id=$(echo "$hosted_zone_id" | sed 's/\/hostedzone\///')
        exists "Hosted Zone $dns_name | $hosted_zone_id"
    fi
}

# ==========================================
# Create DNS Record
# ==========================================
create-dns-record(){
    local service_name="$1"
    full_sub_domain="$service_name.$dns_name"

    if [ "$env" != "prod" ]; then
        full_sub_domain="$env$full_sub_domain"
    fi

    if [ -z "$elb_dns_name" ]; then
        error "Load Balancer DNS Name not found"
        exit 1
    elif [ "$elb_dns_name" == "None" ]; then
        error "Load Balancer DNS Name not found"
        exit 1
    fi

    if [ -z "$elb_hostedzone_id" ]; then
        error "Load Balancer Hosted Zone ID not found"
        exit 1
    elif [ "$elb_hostedzone_id" == "None" ]; then
        error "Load Balancer Hosted Zone ID not found"
        exit 1
    fi

    check_record=$(aws route53 list-resource-record-sets \
        --hosted-zone-id "$hosted_zone_id" \
        --query "ResourceRecordSets[?Name=='$full_sub_domain.' && Type=='A'].Name" \
        --output text)

    if [ -z "$check_record" ]; then
        change=$(cat << EOF
{
    "Changes": [
        {
            "Action": "CREATE",
            "ResourceRecordSet": {
                "Name": "$full_sub_domain",
                "Type": "A",
                "AliasTarget": {
                    "HostedZoneId": "$elb_hostedzone_id",
                    "DNSName": "$elb_dns_name",
                    "EvaluateTargetHealth": false
                }
            }
        }
    ]
}
EOF
)
        record_change_id=$(aws route53 change-resource-record-sets \
            --hosted-zone-id "$hosted_zone_id" \
            --change-batch "$change" \
            --query 'ChangeInfo.Id' \
            --output text)

        if [ -z "$record_change_id" ]; then
            error "Error in creating DNS Record"
            exit 1
        fi

        created "DNS Record $full_sub_domain | A Alias"
        echo "Change ID = $record_change_id"
    else
        exists "DNS Record $full_sub_domain | A"
    fi

    echo "Expected Target = $elb_dns_name"
}

# ==========================================
# Main Execution
# ==========================================
get-hosted-zone-id
create-dns-record srv2
success "DNS setup completed"
