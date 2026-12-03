#!/bin/bash

# ==========================================
# Variables
# ==========================================
lt_name="$project_name-$env-lt"
asg_name="$project_name-$env-asg"
elb_name="$project_name-$env-nlb"
tg_name="$project_name-$env-tg"
scaling_policy_name="$project_name-$env-cpu50-policy"
ami_owner="099720109477"
instance_type="t3.micro"
min_size=2
desired_capacity=2
max_size=7
cpu_target=50

# ==========================================
# Get AMI ID
# ==========================================

get-ami-id(){
    ami_id=$(aws ec2 describe-images \
        --region "$region" \
        --owners "$ami_owner" \
        --filters \
            "Name=name,Values=ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*" \
            Name=state,Values=available \
            Name=architecture,Values=x86_64 \
        --query 'sort_by(Images, &CreationDate)[-1].ImageId' \
        --output text)
    if [ -z "$ami_id" ]; then
        error "Ubuntu AMI not found"
        exit 1
    elif [ "$ami_id" == "None" ]; then
        error "Ubuntu AMI not found"
        exit 1
    fi
    success "Ubuntu AMI | $ami_id"
}

# ==========================================
# Prepare Launch Template JSON
# ==========================================

prepare-lt-json(){
    userdata=$(cat ./build.sh)
    userdata=${userdata//\{region\}/$region}
    userdata=$(printf '%s\n' "$userdata" | base64 -w 0)
    lt_json=$(cat ./lt.json)
    lt_json=${lt_json//\{project_name\}/$project_name}
    lt_json=${lt_json//\{env\}/$env}
    lt_json=${lt_json//\{ami_id\}/$ami_id}
    lt_json=${lt_json//\{instance_type\}/$instance_type}
    lt_json=${lt_json//\{sg_id\}/$sg_id}
    lt_json=${lt_json//\{key_name\}/$key_name}
    lt_json=${lt_json//\{instance_profile_name\}/$instance_profile_name}
    lt_json=${lt_json//\{userdata\}/$userdata}
}

# ==========================================
# Create Launch Template
# ==========================================

create-lt(){
    check_lt=$(aws ec2 describe-launch-templates \
        --region "$region" \
        --filters Name=launch-template-name,Values="$lt_name" \
        --query 'LaunchTemplates[*].LaunchTemplateId' \
        --output text)
    if [ -z "$check_lt" ]; then
        prepare-lt-json
        lt_id=$(aws ec2 create-launch-template \
            --region "$region" \
            --launch-template-name "$lt_name" \
            --version-description "Initial Version" \
            --launch-template-data "$lt_json" \
            --tag-specifications ResourceType=launch-template,Tags="[{Key=Name,Value=$lt_name},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'LaunchTemplate.LaunchTemplateId' \
            --output text)
        if [ -z "$lt_id" ]; then
            error "Error in creating Launch Template"
            exit 1
        fi
        created "Launch Template $lt_name | $lt_id"
    else
        exists "Launch Template $lt_name | $check_lt"
        lt_id=$check_lt
        tag-resource "$lt_id" "$lt_name"
    fi
}

# ==========================================
# Get Public Subnet IDs
# ==========================================

get-subnets-ids(){
    subnets_ids=""
    for sub_id in "${public_subnet_ids[@]}"; do
        subnets_ids+="$sub_id,"
    done
    subnets_ids=${subnets_ids%,}
    if [ -z "$subnets_ids" ]; then
        error "Public Subnets not found"
        exit 1
    fi
}

# ==========================================
# Create Network Load Balancer
# ==========================================

create-elb(){
    check_elb=$(aws elbv2 describe-load-balancers \
        --region "$region" \
        --query "LoadBalancers[?LoadBalancerName=='$elb_name'].LoadBalancerArn" \
        --output text)
    if [ -z "$check_elb" ]; then
        elb_arn=$(aws elbv2 create-load-balancer \
            --name "$elb_name" \
            --type network \
            --scheme internet-facing \
            --ip-address-type ipv4 \
            --subnets "${public_subnet_ids[@]}" \
            --region "$region" \
            --tags Key=Name,Value="$elb_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'LoadBalancers[0].LoadBalancerArn' \
            --output text)
        if [ -z "$elb_arn" ]; then
            error "Error in creating Load Balancer"
            exit 1
        fi
        created "Network Load Balancer $elb_name"
    else
        exists "Network Load Balancer $elb_name"
        elb_arn=$check_elb
        aws elbv2 add-tags \
            --resource-arns "$elb_arn" \
            --region "$region" \
            --tags Key=Name,Value="$elb_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"
    fi
    elb_dns_name=$(aws elbv2 describe-load-balancers \
        --load-balancer-arns "$elb_arn" \
        --region "$region" \
        --query 'LoadBalancers[0].DNSName' \
        --output text)
    elb_hostedzone_id=$(aws elbv2 describe-load-balancers \
        --load-balancer-arns "$elb_arn" \
        --region "$region" \
        --query 'LoadBalancers[0].CanonicalHostedZoneId' \
        --output text)
    echo "DNS = $elb_dns_name"
}

# ==========================================
# Create Target Group
# ==========================================

create-target-group(){
    check_tg=$(aws elbv2 describe-target-groups \
        --region "$region" \
        --query "TargetGroups[?TargetGroupName=='$tg_name'].TargetGroupArn" \
        --output text)
    if [ -z "$check_tg" ]; then
        tg_arn=$(aws elbv2 create-target-group \
            --name "$tg_name" \
            --protocol TCP \
            --port "$app_port" \
            --vpc-id "$vpc_id" \
            --target-type instance \
            --health-check-protocol TCP \
            --health-check-port traffic-port \
            --health-check-interval-seconds 60 \
            --health-check-timeout-seconds 20 \
            --healthy-threshold-count 2 \
            --unhealthy-threshold-count 3 \
            --region "$region" \
            --tags Key=Name,Value="$tg_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'TargetGroups[0].TargetGroupArn' \
            --output text)
        if [ -z "$tg_arn" ]; then
            error "Error in creating Target Group"
            exit 1
        fi
        created "Target Group $tg_name | TCP $app_port"
    else
        exists "Target Group $tg_name | TCP $app_port"
        tg_arn=$check_tg
        aws elbv2 add-tags \
            --resource-arns "$tg_arn" \
            --region "$region" \
            --tags Key=Name,Value="$tg_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"
    fi
}

# ==========================================
# Create Listener
# ==========================================

create-listener(){
    local listener_name="$project_name-$env-listener"
    check_listener=$(aws elbv2 describe-listeners \
        --load-balancer-arn "$elb_arn" \
        --region "$region" \
        --query "Listeners[?Port==\`$listener_port\`].ListenerArn" \
        --output text)
    if [ -z "$check_listener" ]; then
        old_listener=$(aws elbv2 describe-listeners \
            --load-balancer-arn "$elb_arn" \
            --region "$region" \
            --query "Listeners[?Port==\`$app_port\` && Protocol=='TCP' && DefaultActions[0].TargetGroupArn=='$tg_arn'].ListenerArn" \
            --output text)
        if [ -n "$old_listener" ]; then
            aws elbv2 modify-listener \
                --listener-arn "$old_listener" \
                --port "$listener_port" \
                --region "$region" \
                --output text > /dev/null
            check_listener="$old_listener"
            success "Listener migrated | TCP $app_port -> $listener_port"
        fi
    fi
    if [ -z "$check_listener" ]; then
        listener_arn=$(aws elbv2 create-listener \
            --load-balancer-arn "$elb_arn" \
            --protocol TCP \
            --port "$listener_port" \
            --default-actions Type=forward,TargetGroupArn="$tg_arn" \
            --region "$region" \
            --tags Key=Name,Value="$listener_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'Listeners[0].ListenerArn' \
            --output text)
        if [ -z "$listener_arn" ]; then
            error "Error in creating Listener"
            exit 1
        fi
        created "Listener $listener_name | TCP $listener_port"
    else
        exists "Listener $listener_name | TCP $listener_port"
        listener_arn=$check_listener
        aws elbv2 add-tags \
            --resource-arns "$listener_arn" \
            --region "$region" \
            --tags Key=Name,Value="$listener_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"
    fi
}

# ==========================================
# Create Auto Scaling Group
# ==========================================

create-auto-scaling-group(){
    check_asg=$(aws autoscaling describe-auto-scaling-groups \
        --auto-scaling-group-names "$asg_name" \
        --region "$region" \
        --query 'AutoScalingGroups[*].AutoScalingGroupARN' \
        --output text)
    if [ -z "$check_asg" ]; then
        aws autoscaling create-auto-scaling-group \
            --auto-scaling-group-name "$asg_name" \
            --launch-template "LaunchTemplateId=$lt_id,Version=1" \
            --target-group-arns "$tg_arn" \
            --min-size "$min_size" \
            --desired-capacity "$desired_capacity" \
            --max-size "$max_size" \
            --vpc-zone-identifier "$subnets_ids" \
            --region "$region" \
            --tags \
                ResourceId="$asg_name",ResourceType=auto-scaling-group,Key=Name,Value="$project_name-$env-instance",PropagateAtLaunch=true \
                ResourceId="$asg_name",ResourceType=auto-scaling-group,Key=Environment,Value="$env",PropagateAtLaunch=true \
                ResourceId="$asg_name",ResourceType=auto-scaling-group,Key=Project,Value="$project_name",PropagateAtLaunch=true
        asg_arn=$(aws autoscaling describe-auto-scaling-groups \
            --auto-scaling-group-names "$asg_name" \
            --region "$region" \
            --query 'AutoScalingGroups[*].AutoScalingGroupARN' \
            --output text)
        if [ -z "$asg_arn" ]; then
            error "Error in creating Auto Scaling Group"
            exit 1
        fi
        created "Auto Scaling Group $asg_name"
    else
        exists "Auto Scaling Group $asg_name"
        asg_arn=$check_asg
        aws autoscaling create-or-update-tags \
            --region "$region" \
            --tags \
                ResourceId="$asg_name",ResourceType=auto-scaling-group,Key=Name,Value="$project_name-$env-instance",PropagateAtLaunch=true \
                ResourceId="$asg_name",ResourceType=auto-scaling-group,Key=Environment,Value="$env",PropagateAtLaunch=true \
                ResourceId="$asg_name",ResourceType=auto-scaling-group,Key=Project,Value="$project_name",PropagateAtLaunch=true
    fi
}

# ==========================================
# Attach Target Group
# ==========================================

attach-target-group(){
    check_tg_attachment=$(aws autoscaling describe-auto-scaling-groups \
        --auto-scaling-group-names "$asg_name" \
        --region "$region" \
        --query "AutoScalingGroups[0].TargetGroupARNs[?@=='$tg_arn']" \
        --output text)
    if [ -z "$check_tg_attachment" ]; then
        aws autoscaling attach-load-balancer-target-groups \
            --auto-scaling-group-name "$asg_name" \
            --target-group-arns "$tg_arn" \
            --region "$region"
        success "Target Group attached to $asg_name"
    else
        exists "Target Group attachment to $asg_name"
    fi
}

# ==========================================
# Attach Scaling Policy
# ==========================================

attach-scaling-policy(){
    check_policy=$(aws autoscaling describe-policies \
        --auto-scaling-group-name "$asg_name" \
        --policy-names "$scaling_policy_name" \
        --region "$region" \
        --query 'ScalingPolicies[*].PolicyARN' \
        --output text)
    if [ -z "$check_policy" ]; then
        config=$(cat << EOF
{
    "TargetValue": $cpu_target,
    "PredefinedMetricSpecification": {
        "PredefinedMetricType": "ASGAverageCPUUtilization"
    }
}
EOF
)
        scaling_policy_arn=$(aws autoscaling put-scaling-policy \
            --auto-scaling-group-name "$asg_name" \
            --policy-name "$scaling_policy_name" \
            --policy-type TargetTrackingScaling \
            --target-tracking-configuration "$config" \
            --region "$region" \
            --query 'PolicyARN' \
            --output text)
        if [ -z "$scaling_policy_arn" ]; then
            error "Error in creating Scaling Policy"
            exit 1
        fi
        created "Scaling Policy $scaling_policy_name | CPU $cpu_target%"
    else
        exists "Scaling Policy $scaling_policy_name | CPU $cpu_target%"
        scaling_policy_arn=$check_policy
    fi
}

# ==========================================
# Main Execution
# ==========================================
get-ami-id
create-lt
get-subnets-ids
create-elb
create-target-group
create-listener
create-auto-scaling-group
attach-target-group
attach-scaling-policy
success "Auto Scaling setup completed"
