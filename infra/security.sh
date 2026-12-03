#!/bin/bash
# ==========================================
# Variables
# ==========================================
key_name="$project_name-$env-key-ec2-ssh"
secret_name="$key_name"
security_group_name="$project_name-$env-main-sg"
# Change this to your trusted public IP /32
ssh_cidr="127.0.0.1/32"
app_cidr="0.0.0.0/0"
# ==========================================
# Describe EC2 Key
# ==========================================
describe-ec2-key(){
    check_ec2_key=$(aws ec2 describe-key-pairs \
        --filters Name=key-name,Values="$key_name" \
        --region $region \
        --query 'KeyPairs[*].KeyPairId' \
        --output text)
    if [ -n "$check_ec2_key" ]; then
        key_id=$check_ec2_key
        exists "EC2 Key $key_name | $key_id"
        tag-resource "$key_id" "$key_name"
    fi
}

# ==========================================
# Create EC2 Key
# ==========================================
create-ec2-key(){
    key_file=$(mktemp)
    chmod 600 "$key_file"
    aws ec2 create-key-pair \
        --key-name "$key_name" \
        --key-type rsa \
        --key-format pem \
        --region $region \
        --tag-specifications ResourceType=key-pair,Tags="[{Key=Name,Value=$key_name},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
        --query 'KeyMaterial' \
        --output text > "$key_file"
    if [ ! -s "$key_file" ]; then
        error "Error in creating EC2 Key"
        exit 1
    fi
    key_id=$(aws ec2 describe-key-pairs \
        --filters Name=key-name,Values="$key_name" \
        --region $region \
        --query 'KeyPairs[*].KeyPairId' \
        --output text)
    created "EC2 Key $key_name | $key_id"
}

# ==========================================
# Describe Secret
# ==========================================
describe-secret(){
    secret_arn=$(aws secretsmanager list-secrets \
        --region $region \
        --query "SecretList[?Name=='$secret_name'].ARN" \
        --output text)
    if [ -n "$secret_arn" ]; then
        exists "Secret $secret_name"
        aws secretsmanager tag-resource \
            --secret-id "$secret_arn" \
            --region $region \
            --tags Key=Name,Value="$secret_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name"
    fi
}

# ==========================================
# Create or Update Secret
# ==========================================
create-secret(){
    if [ -z "$secret_arn" ]; then
        secret_arn=$(aws secretsmanager create-secret \
            --name "$secret_name" \
            --description "EC2 SSH Private Key" \
            --secret-string "file://$key_file" \
            --region $region \
            --tags Key=Name,Value="$secret_name" \
                   Key=Environment,Value="$env" \
                   Key=Project,Value="$project_name" \
            --query 'ARN' \
            --output text)
        if [ -z "$secret_arn" ]; then
            error "Error in creating Secret"
            exit 1
        fi
        created "Secret $secret_name"
    else
        secret_version=$(aws secretsmanager put-secret-value \
            --secret-id "$secret_arn" \
            --secret-string "file://$key_file" \
            --region $region \
            --query 'VersionId' \
            --output text)
        if [ -z "$secret_version" ]; then
            error "Error in updating Secret"
            exit 1
        fi
        success "Secret $secret_name updated"
    fi
    rm "$key_file"
}

# ==========================================
# Check EC2 Instances Using Key
# ==========================================
check-key-instances(){
    check_instances=$(aws ec2 describe-instances \
        --filters Name=key-name,Values="$key_name" \
                  Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down \
        --region $region \
        --query 'Reservations[*].Instances[*].InstanceId' \
        --output text)
    if [ -n "$check_instances" ]; then
        error "EC2 Instances are using this Key"
        error "Instance IDs = $check_instances"
        error "Cannot safely replace EC2 Key"
        exit 1
    fi
}

# ==========================================
# Delete EC2 Key
# ==========================================
delete-ec2-key(){
    check-key-instances
    aws ec2 delete-key-pair \
        --key-name "$key_name" \
        --region $region
    success "EC2 Key $key_name deleted"
}

# ==========================================
# Create Security Group
# ==========================================
create-sg(){
    check_sg=$(aws ec2 describe-security-groups \
        --filters Name=group-name,Values="$security_group_name" \
                  Name=vpc-id,Values="$vpc_id" \
        --region $region \
        --query 'SecurityGroups[*].GroupId' \
        --output text)
    if [ -z "$check_sg" ]; then
        sg_id=$(aws ec2 create-security-group \
            --group-name "$security_group_name" \
            --description "Main Security Group" \
            --vpc-id "$vpc_id" \
            --region $region \
            --tag-specifications ResourceType=security-group,Tags="[{Key=Name,Value=$security_group_name},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'GroupId' \
            --output text)
        if [ -z "$sg_id" ]; then
            error "Error in creating Security Group"
            exit 1
        fi
        created "Security Group $security_group_name | $sg_id"
    else
        sg_id=$check_sg
        exists "Security Group $security_group_name | $sg_id"
        tag-resource "$sg_id" "$security_group_name"
    fi
}

# ==========================================
# Create SSH Rule
# ==========================================
create-ssh-rule(){
    check_rule=$(aws ec2 describe-security-group-rules \
        --filters Name=group-id,Values="$sg_id" \
        --region $region \
        --query "SecurityGroupRules[?IsEgress==\`false\` && IpProtocol=='tcp' && FromPort==\`22\` && ToPort==\`22\` && CidrIpv4=='$ssh_cidr'].SecurityGroupRuleId" \
        --output text)
    if [ -z "$check_rule" ]; then
        rule_id=$(aws ec2 authorize-security-group-ingress \
            --group-id "$sg_id" \
            --protocol tcp \
            --port 22 \
            --cidr "$ssh_cidr" \
            --region $region \
            --tag-specifications ResourceType=security-group-rule,Tags="[{Key=Name,Value=$project_name-$env-ssh-rule},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'SecurityGroupRules[0].SecurityGroupRuleId' \
            --output text)
        if [ -z "$rule_id" ]; then
            error "Error in creating SSH Rule"
            exit 1
        fi
        created "SSH Rule | TCP 22 | $ssh_cidr"
    else
        exists "SSH Rule | TCP 22 | $ssh_cidr"
        rule_id=$check_rule
        tag-resource "$rule_id" "$project_name-$env-ssh-rule"
    fi
}

# ==========================================
# Create Application Rule
# ==========================================
create-app-rule(){
    check_rule=$(aws ec2 describe-security-group-rules \
        --filters Name=group-id,Values="$sg_id" \
        --region $region \
        --query "SecurityGroupRules[?IsEgress==\`false\` && IpProtocol=='tcp' && FromPort==\`$app_port\` && ToPort==\`$app_port\` && CidrIpv4=='$app_cidr'].SecurityGroupRuleId" \
        --output text)
    if [ -z "$check_rule" ]; then
        rule_id=$(aws ec2 authorize-security-group-ingress \
            --group-id "$sg_id" \
            --protocol tcp \
            --port "$app_port" \
            --cidr "$app_cidr" \
            --region $region \
            --tag-specifications ResourceType=security-group-rule,Tags="[{Key=Name,Value=$project_name-$env-app-rule},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'SecurityGroupRules[0].SecurityGroupRuleId' \
            --output text)
        if [ -z "$rule_id" ]; then
            error "Error in creating Application Rule"
            exit 1
        fi
        created "Application Rule | TCP $app_port | $app_cidr"
    else
        exists "Application Rule | TCP $app_port | $app_cidr"
        rule_id=$check_rule
        tag-resource "$rule_id" "$project_name-$env-app-rule"
    fi
}

# ==========================================
# Create Self Reference Rule
# ==========================================
create-self-rule(){
    check_rule=$(aws ec2 describe-security-group-rules \
        --filters Name=group-id,Values="$sg_id" \
        --region $region \
        --query "SecurityGroupRules[?IsEgress==\`false\` && IpProtocol=='-1' && ReferencedGroupInfo.GroupId=='$sg_id'].SecurityGroupRuleId" \
        --output text)
    if [ -z "$check_rule" ]; then
        rule_id=$(aws ec2 authorize-security-group-ingress \
            --group-id "$sg_id" \
            --ip-permissions "[{\"IpProtocol\":\"-1\",\"UserIdGroupPairs\":[{\"GroupId\":\"$sg_id\"}]}]" \
            --region $region \
            --tag-specifications ResourceType=security-group-rule,Tags="[{Key=Name,Value=$project_name-$env-self-rule},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'SecurityGroupRules[0].SecurityGroupRuleId' \
            --output text)
        if [ -z "$rule_id" ]; then
            error "Error in creating Self Reference Rule"
            exit 1
        fi
        created "Self Reference Rule"
    else
        exists "Self Reference Rule"
        rule_id=$check_rule
        tag-resource "$rule_id" "$project_name-$env-self-rule"
    fi
}

# ==========================================
# Tag Default Outbound Rules
# ==========================================
tag-outbound-rules(){
    outbound_rule_ids=$(aws ec2 describe-security-group-rules \
        --filters Name=group-id,Values="$sg_id" \
        --region $region \
        --query 'SecurityGroupRules[?IsEgress==`true`].SecurityGroupRuleId' \
        --output text)
    for outbound_rule_id in $outbound_rule_ids; do
        tag-resource "$outbound_rule_id" \
            "$project_name-$env-outbound-rule"
    done
}

# ==========================================
# Main Execution
# ==========================================
describe-ec2-key
describe-secret
if [ -z "$check_ec2_key" ]; then
    check-key-instances
    create-ec2-key
    create-secret
else
    if [ -z "$secret_arn" ]; then
        echo "EC2 Key exists but Secret is missing"
        delete-ec2-key
        create-ec2-key
        create-secret
    fi
fi
create-sg
create-ssh-rule
create-app-rule
create-self-rule
tag-outbound-rules

success "Security setup completed"
