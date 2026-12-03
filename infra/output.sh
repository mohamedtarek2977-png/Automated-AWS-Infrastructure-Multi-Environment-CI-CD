
#!/bin/bash

# Colors

green="\033[0;32m"
yellow="\033[0;33m"
red="\033[0;31m"
cyan="\033[0;36m"
reset="\033[0m"


# Section Title

section(){

    echo ""
    echo -e "${cyan}========== $1 ==========${reset}"

}


# Resource Created

created(){

    echo -e "${green}[CREATED]${reset} $1"

}


# Resource Already Exists

exists(){

    echo -e "${yellow}[EXISTS]${reset} $1"

}


# Successful Operation

success(){

    echo -e "${green}[OK]${reset} $1"

}


# Error Message

error(){

    echo -e "${red}[ERROR]${reset} $1" >&2

}
