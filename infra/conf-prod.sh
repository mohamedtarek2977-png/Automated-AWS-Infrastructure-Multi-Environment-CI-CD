#!/bin/bash

# Project Configuration
project_name="meza"
dns_name="meza-cloud.click"
region="eu-north-1"

# Network Configuration
network_cidr="10.0.0.0/16"

public_subnets=(
    "10.0.1.0/24,a"
    "10.0.2.0/24,b"
)

private_subnets=(
    "10.0.3.0/24,a"
    "10.0.4.0/24,b"
)

# CI/CD Configuration
repo_name="$project_name-repo"
branch_name="master"