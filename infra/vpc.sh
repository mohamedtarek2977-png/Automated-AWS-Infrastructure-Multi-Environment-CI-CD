#!/bin/bash

# ==========================================
# Variables
# ==========================================

vpc_name="$project_name-$env-vpc"
igw_name="$project_name-$env-igw"

public_subnet_ids=()
private_subnet_ids=()

# ==========================================
# Tag Resource
# ==========================================

# $1 = Resource ID
# $2 = Resource Name

tag-resource(){

    local resource_id="$1"

    local resource_name="$2"

    aws ec2 create-tags \
        --resources "$resource_id" \
        --region $region \
        --tags Key=Name,Value="$resource_name" \
               Key=Environment,Value="$env" \
               Key=Project,Value="$project_name"
}

# ==========================================
# Create VPC
# ==========================================

create-vpc(){
    check_vpc=$(aws ec2 describe-vpcs \
        --filters Name=tag:Name,Values="$vpc_name" \
        --region $region \
        --query 'Vpcs[*].VpcId' \
        --output text)

    if [ -z "$check_vpc" ]; then

        vpc_id=$(aws ec2 create-vpc \
            --cidr-block $network_cidr \
            --region $region \
            --tag-specifications ResourceType=vpc,Tags="[{Key=Name,Value=$vpc_name},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'Vpc.VpcId' \
            --output text)

        if [ -z "$vpc_id" ]; then

            error "Error in creating VPC"
            exit 1

        fi
        created "VPC $vpc_name | $network_cidr | $vpc_id"
    else

        vpc_id=$check_vpc
        tag-resource "$vpc_id" "$vpc_name"
        exists "VPC $vpc_name | $network_cidr | $vpc_id"
    fi

}

# ==========================================
# Create Subnet
# ==========================================

# $1 = Subnet CIDR
# $2 = Availability Zone
# $3 = public or private

create_subnet(){

    local subnet_name="$project_name-$env-$3-subnet-$2"
    local subnet_cidr="$1"
    local az_name="$region$2"

    check_subnet=$(aws ec2 describe-subnets \
        --filters Name=tag:Name,Values="$subnet_name" \
                  Name=vpc-id,Values="$vpc_id" \
        --region $region \
        --query 'Subnets[*].SubnetId' \
        --output text)

    if [ -z "$check_subnet" ]; then

        subnet_id=$(aws ec2 create-subnet \
            --vpc-id $vpc_id \
            --region $region \
            --tag-specifications ResourceType=subnet,Tags="[{Key=Name,Value=$subnet_name},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --availability-zone $az_name \
            --cidr-block $subnet_cidr \
            --query 'Subnet.SubnetId' \
            --output text)

        if [ -z "$subnet_id" ]; then

            error "Error in creating Subnet"
            exit 1

        fi

        created "Subnet $subnet_name | $subnet_cidr | $subnet_id"

    else

        subnet_id=$check_subnet
        tag-resource "$subnet_id" "$subnet_name"
        exists "Subnet $subnet_name | $subnet_cidr | $subnet_id"

    fi

    # Save Subnet ID

    if [ "$3" == "public" ]; then
        public_subnet_ids+=("$subnet_id")
    elif [ "$3" == "private" ]; then
        private_subnet_ids+=("$subnet_id")
    else
        error "Invalid Subnet Type"
        exit 1
    fi

}

# ==========================================
# Create Internet Gateway
# ==========================================

create-igw(){

    check_igw=$(aws ec2 describe-internet-gateways \
        --filters Name=tag:Name,Values="$igw_name" \
        --region $region \
        --query 'InternetGateways[*].InternetGatewayId' \
        --output text)

    if [ -z "$check_igw" ]; then

        igw_id=$(aws ec2 create-internet-gateway \
            --region $region \
            --tag-specifications ResourceType=internet-gateway,Tags="[{Key=Name,Value=$igw_name},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'InternetGateway.InternetGatewayId' \
            --output text)

        if [ -z "$igw_id" ]; then

            error "Error in creating Internet Gateway"
            exit 1

        fi

        created "Internet Gateway $igw_name | $igw_id"

    else

        igw_id=$check_igw
        tag-resource "$igw_id" "$igw_name"
        exists "Internet Gateway $igw_name | $igw_id"

    fi

}

# ==========================================
# Attach Internet Gateway
# ==========================================

attach-igw(){

    check_attachment=$(aws ec2 describe-internet-gateways \
        --internet-gateway-ids $igw_id \
        --region $region \
        --query 'InternetGateways[0].Attachments[*].VpcId' \
        --output text)

    if [ -z "$check_attachment" ]; then

        aws ec2 attach-internet-gateway \
            --internet-gateway-id $igw_id \
            --vpc-id $vpc_id \
            --region $region

        attached_vpc=$(aws ec2 describe-internet-gateways \
            --internet-gateway-ids $igw_id \
            --region $region \
            --query 'InternetGateways[0].Attachments[*].VpcId' \
            --output text)

        if [ "$attached_vpc" != "$vpc_id" ]; then

            error "Error in attaching Internet Gateway"
            exit 1

        fi

        success "Internet Gateway attached to VPC"

    elif [ "$check_attachment" == "$vpc_id" ]; then

        exists "Internet Gateway attached to VPC"

    else

        error "Internet Gateway attached to another VPC"
        exit 1

    fi

}

# ==========================================
# Create Route Table
# ==========================================

# $1 = public or private

create-route-table(){

    local rt_name="$project_name-$env-$1-rt"

    check_rt=$(aws ec2 describe-route-tables \
        --filters Name=tag:Name,Values="$rt_name" \
                  Name=vpc-id,Values="$vpc_id" \
        --region $region \
        --query 'RouteTables[*].RouteTableId' \
        --output text)

    if [ -z "$check_rt" ]; then

        rt_id=$(aws ec2 create-route-table \
            --vpc-id $vpc_id \
            --region $region \
            --tag-specifications ResourceType=route-table,Tags="[{Key=Name,Value=$rt_name},{Key=Environment,Value=$env},{Key=Project,Value=$project_name}]" \
            --query 'RouteTable.RouteTableId' \
            --output text)

        if [ -z "$rt_id" ]; then

            error "Error in creating Route Table"
            exit 1

        fi

        created "Route Table $rt_name | $rt_id"

    else
        rt_id=$check_rt
        tag-resource "$rt_id" "$rt_name"
        exists "Route Table $rt_name | $rt_id"
    fi

}

# ==========================================
# Create Route
# ==========================================

# $1 = Route Table ID
# $2 = Destination CIDR
# $3 = Internet Gateway ID

create-route(){

    local route_table_id="$1"
    local destination="$2"
    local gateway_id="$3"

    check_route=$(aws ec2 describe-route-tables \
        --route-table-ids $route_table_id \
        --region $region \
        --query "RouteTables[0].Routes[?DestinationCidrBlock=='$destination'].DestinationCidrBlock" \
        --output text)

    if [ -z "$check_route" ]; then

        route_result=$(aws ec2 create-route \
            --route-table-id $route_table_id \
            --gateway-id $gateway_id \
            --destination-cidr-block $destination \
            --region $region \
            --query 'Return' \
            --output text)

        if [ "$route_result" != "True" ]; then

            error "Error in creating Route"
            exit 1

        fi

        created "Route $destination -> $gateway_id"

    else

        check_gateway=$(aws ec2 describe-route-tables \
            --route-table-ids $route_table_id \
            --region $region \
            --query "RouteTables[0].Routes[?DestinationCidrBlock=='$destination'].GatewayId" \
            --output text)

        if [ "$check_gateway" != "$gateway_id" ]; then

            error "Route already exist with another Gateway"
            exit 1

        fi

        exists "Route $destination -> $gateway_id"

    fi

}

# ==========================================
# Associate Route Table
# ==========================================

# $1 = Route Table ID
# $2 = Subnet ID

associate-route-table(){

    local route_table_id="$1"
    local target_subnet_id="$2"

    check_assoc=$(aws ec2 describe-route-tables \
        --filters Name=association.subnet-id,Values="$target_subnet_id" \
        --region $region \
        --query 'RouteTables[*].RouteTableId' \
        --output text)

    if [ -z "$check_assoc" ]; then

        assoc_id=$(aws ec2 associate-route-table \
            --route-table-id $route_table_id \
            --subnet-id $target_subnet_id \
            --region $region \
            --query 'AssociationId' \
            --output text)

        if [ -z "$assoc_id" ]; then

            error "Error in associating Route Table"
            exit 1

        fi

        success "Subnet associated with $route_table_id"

    elif [ "$check_assoc" == "$route_table_id" ]; then

        exists "Subnet associated with $route_table_id"

        assoc_id=$(aws ec2 describe-route-tables \
            --route-table-ids $route_table_id \
            --region $region \
            --query "RouteTables[0].Associations[?SubnetId=='$target_subnet_id'].RouteTableAssociationId" \
            --output text)

    else

        error "Subnet associated with another Route Table"

        exit 1

    fi

}

# ==========================================
# Tag Default VPC Resources
# ==========================================

tag-default-resources(){

    # Main Route Table

    main_rt_id=$(aws ec2 describe-route-tables \
        --filters Name=vpc-id,Values="$vpc_id" \
                  Name=association.main,Values=true \
        --region $region \
        --query 'RouteTables[*].RouteTableId' \
        --output text)

    if [ -z "$main_rt_id" ]; then

        error "Main Route Table not found"

    else

        tag-resource "$main_rt_id" "$project_name-$env-main-rt"

    fi

    # Default Security Group

    default_sg_id=$(aws ec2 describe-security-groups \
        --filters Name=vpc-id,Values="$vpc_id" \
                  Name=group-name,Values=default \
        --region $region \
        --query 'SecurityGroups[*].GroupId' \
        --output text)

    if [ -z "$default_sg_id" ]; then

        error "Default Security Group not found"

    else

        tag-resource "$default_sg_id" "$project_name-$env-default-sg"

    fi

    # Default Network ACL

    default_acl_id=$(aws ec2 describe-network-acls \
        --filters Name=vpc-id,Values="$vpc_id" \
                  Name=default,Values=true \
        --region $region \
        --query 'NetworkAcls[*].NetworkAclId' \
        --output text)

    if [ -z "$default_acl_id" ]; then

        error "Default Network ACL not found"

    else

        tag-resource "$default_acl_id" "$project_name-$env-default-acl"

    fi

}

# ==========================================

# Main Execution

# ==========================================

create-vpc

tag-default-resources

create-igw

attach-igw

create-route-table public

public_rt_id=$rt_id

create-route-table private

private_rt_id=$rt_id

create-route "$public_rt_id" "0.0.0.0/0" "$igw_id"

# ==========================================

# Create Public Subnets

# ==========================================

for sub in "${public_subnets[@]}"; do

    readarray -d "," -t sub_array < <(printf '%s' "$sub")

    create_subnet "${sub_array[0]}" "${sub_array[1]}" public

    associate-route-table "$public_rt_id" "$subnet_id"

done

# ==========================================

# Create Private Subnets

# ==========================================

for sub in "${private_subnets[@]}"; do

    readarray -d "," -t sub_array < <(printf '%s' "$sub")

    create_subnet "${sub_array[0]}" "${sub_array[1]}" private

    associate-route-table "$private_rt_id" "$subnet_id"

done

success "Network setup completed"
