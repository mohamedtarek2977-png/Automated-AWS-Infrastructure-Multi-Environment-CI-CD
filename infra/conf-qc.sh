#!/bin/bash

# Project Configuration
project_name="meza"
dns_name="meza-cloud.click"
region="eu-north-1"

# Network Configuration
network_cidr="192.168.0.0/16"

public_subnets=(
    "192.168.1.0/24,a"
    "192.168.2.0/24,b"
)

private_subnets=(
    "192.168.3.0/24,a"
    "192.168.4.0/24,b"
)

# CI/CD Configuration
repo_name="$project_name-repo"
branch_name="qc"