#!/usr/bin/env bash

set -euo pipefail

BLUE="\033[1;34m"
YELLOW="\033[1;33m"
RED="\033[1;31m"
RESET="\033[0m"
# We need an extra space after "hammer and wrench" as what comes after overlaps with it
# (the symbol is wider than 1 character but somehow what comes after starts as if it was 1-character wide)
HAMMER_AND_WRENCH="\U0001F6E0 "
ROCKET="\U0001F680"
INFO="\u2139"

SETUP_HEADING() {
    echo -e "\n${YELLOW}${HAMMER_AND_WRENCH} $1${RESET}"
}
SETUP_INFO () {
    echo -e " ${YELLOW}${INFO}${RESET} $1"
}
GENERATE_HEADING() {
    echo -e "\n${BLUE}${ROCKET} $1${RESET}"
}
GENERATE_INFO () {
    echo -e " ${BLUE}${INFO}${RESET} $1"
}

DATA_DIR=$(dirname "$0")

# ----- Conda Setup -----
conda_env_datagen_prefix=~/.benchmarks/data_gen
SETUP_HEADING "Creating the Conda environment to generate the datasets..."
SETUP_INFO "Environment location: $conda_env_datagen_prefix"
conda env remove -p $conda_env_datagen_prefix -y &> /dev/null || true
rm -rf $conda_env_datagen_prefix || true
conda create -y -p $conda_env_datagen_prefix --file $DATA_DIR/conda/conda-linux-64.lock 1> /dev/null
SETUP_INFO "Done"

# ----- Cashflow Dataset -----
args="$@"
GENERATE_HEADING "Generating the datasets..."
GENERATE_INFO "Cashflow Dataset: $args"
conda run --no-capture-output -p $conda_env_datagen_prefix python $DATA_DIR/gen.py $args
GENERATE_INFO "Done"
