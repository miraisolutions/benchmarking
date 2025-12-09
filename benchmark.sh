#!/usr/bin/env bash

set -euo pipefail


# ===== Definitions =====
# See the Execution section after all function definitions

# ----- Terminal output -----
BLUE="\033[1;34m"
YELLOW="\033[1;33m"
RED="\033[1;31m"
RESET="\033[0m"
# We need an extra space after "hammer and wrench" as what comes after overlaps with it
# (the symbol is wider than 1 character but somehow what comes after starts as if it was 1-character wide)
HAMMER_AND_WRENCH="\U0001F6E0 "
ROCKET="\U0001F680"
BROOM="\U0001F9F9"
INFO="\u2139"
HEAVY_BALLOT="\u2718"
CROSS_MARK="\u274C"

SETUP_HEADING() {
    echo -e "\n${YELLOW}${HAMMER_AND_WRENCH} $1${RESET}"
}
SETUP_INFO () {
    echo -e " ${YELLOW}${INFO}${RESET} $1"
}
CLEANUP_HEADING() {
    echo -e "\n${YELLOW}${BROOM} $1${RESET}"
}
CLEANUP_INFO () {
    echo -e " ${YELLOW}${INFO}${RESET} $1"
}
BENCHMARK_HEADING() {
    echo -e "\n${BLUE}${ROCKET} $1${RESET}"
}
BENCHMARK_INFO () {
    echo -e " ${BLUE}${INFO}${RESET} $1"
}
ERROR_HEADING () {
    echo -e "\n${RED}${CROSS_MARK} $1${RESET}"
}
ERROR_INFO () {
    echo -e " ${RED}${HEAVY_BALLOT}${RESET} $1"
}


# ----- CLI arguments parsing -----
help="\
Usage: benchmark.sh [--help] [-d DIR] [--cpus CPUS] [--list] [-b BENCH] [-e ENV]
                    [-p PROCESSES] [-n VALUES] [-w WARMUPS]

Run benchmarks.

Options:
  -h, --help            Show this help message and exit.
  -d DIR, --dir DIR     Root directory for benchmarks structured as benches/env_<ENV>/bench_<BENCH>.py.
                        Defaults to the current working directory.
  --cpus CPUS           Comma-separated list of logical CPU numbers to run the benchmarks on (see lscpu --extended).
                        If omitted, the program tries to guess the most suited CPUs for benchmarking
                        (e.g., to avoid hyper-threading and to consider only P-cores on Intel architectures).
  -l, --list            List available benchmarks.
  -b BENCH, --bench BENCH
                        Name of specific benchmarks to run.
                        Can be specified multiple times or as comma-separated.
  -e ENV, --env ENV     Name of specific environments to consider.
                        Can be specified multiple times or as comma-separated.
  -p PROCESSES, --processes PROCESSES
                        Number of processes used to run benchmarks.
                        Overrides the default pyperf.Runner configuration in each benchmark.
  -n VALUES, --values VALUES
                        Number of measurements/iterations per process.
                        Overrides the default pyperf.Runner configuration in each benchmark.
  -w WARMUPS, --warmups WARMUPS
                        Number of ignored measurements, used to warm up the benchmark.
                        Overrides the default pyperf.Runner configuration in each benchmark.
"
parse_args() {
    unset root_dir
    unset benchmark_cpus
    unset list_benches
    bench_names=()
    env_names=()
    # We collect pyperf.Runner CLI arguments and pass them to individual benches
    pyperf_args=()
    # we collect extra arguments to report them
    other_args=()
    while [[ $# -gt 0 ]]; do
        case $1 in
            --help|-h)
                echo "$help"
                exit 0
            ;;
            --dir|-d)
                root_dir="$2"
                shift 2
            ;;
            --cpus)
                benchmark_cpus="$2"
                benchmark_cpus=$(echo $benchmark_cpus | tr ',' ' ')
                shift 2
            ;;
            --list|-l)
                list_benches=
                shift
            ;;
            --bench|-b)
                bench_names+=($(echo $2 | tr ',' ' '))
                bench_names=($(printf '%s\n' "${bench_names[@]}" | sort -u))
                shift 2
            ;;
            --env|-e)
                env_names+=($(echo $2 | tr ',' ' '))
                env_names=($(printf '%s\n' "${env_names[@]}" | sort -u))
                shift 2
            ;;
            # https://pyperf.readthedocs.io/en/latest/api.html#runner-class
            # values, warmups and processes [...] can be changed with command line options.
            --values|-n|--warmups|-w|--processes|-p)
                pyperf_args+=("$1" "$2")
                shift 2
            ;;
            *)
                other_args+=("$1")
                shift
            ;;
        esac
    done
    SETUP_HEADING "Parsed command-line arguments"
    if [[ -v benchmark_cpus ]]; then
        SETUP_INFO "CPUs: $benchmark_cpus"
    fi
    if [[ -v root_dir ]]; then
        SETUP_INFO "Root directory: $root_dir"
    else
        root_dir="."
    fi
    if [[ ${#env_names[@]} -gt 0 ]]; then
        SETUP_INFO "Environment names: ${env_names[*]}"
    fi
    if [[ ${#bench_names[@]} -gt 0 ]]; then
        SETUP_INFO "Bench names: ${bench_names[*]}"
    fi
    if [ ${#pyperf_args[@]} -gt 0 ]; then
        SETUP_INFO "pyperf.Runner arguments: '${pyperf_args[*]}'"
    fi
    if [ ${#other_args[@]} -gt 0 ]; then
        ERROR_INFO "Extra arguments: '${other_args[*]}'"
    fi
}


# ----- Identify non-hyper-threaded CPUs for benchmarking -----
# We consider online CPUs and select the smallest CPU number within a core (non-hyper-threaded)
# We also consider CPUs having the highest MAXMHZ, to handle scenarios where there are different
# types of cores such as Intel P(erformance) and E(fficiency) cores, where we target only P-cores.
detect_benchmark_cpus() {
    SETUP_HEADING "Analyzing CPU architecture"
    # we only consider online CPUs
    local lscpu_output=$(lscpu --online -p=CPU,CORE,MAXMHZ)
    echo -e "lscpu:\n$lscpu_output"
    local suggested_cpus=$(
        echo "$lscpu_output" | grep -v '^#' | awk -F, '
            { cpu=int($1); core=int($2); max_mhz=int($3) }
            pcore_mhz == "" || max_mhz > pcore_mhz {
                pcore_mhz=max_mhz
            }
            min_cpu_by_mhz_core[max_mhz][core] == "" || cpu < min_cpu_by_mhz_core[max_mhz][core] {
                min_cpu_by_mhz_core[max_mhz][core] = cpu
            }
            END {
                for (pcore in min_cpu_by_mhz_core[pcore_mhz]) {
                    print min_cpu_by_mhz_core[pcore_mhz][pcore]
                }
            }
        ' | paste -sd ' '
    )
    SETUP_INFO "Identified CPUs for benchmarking: $suggested_cpus"
    if [ -z "$suggested_cpus" ]; then
        ERROR_HEADING "No suitable CPUs found. Check your CPU architecture and provide an explicit list of CPUs via --cpus."
        echo -e "lscpu:\n$(lscpu --extended)"
        exit 1
    fi
    benchmark_cpus=$suggested_cpus
}


# ----- System tuning -----
CPUFREQ_PATH() { echo "/sys/devices/system/cpu/cpu$1/cpufreq"; }
SCALING_GOVERNOR_PATH() { echo "$(CPUFREQ_PATH $i)/scaling_governor"; }

# Tune system for benchmarking
system_tuning() {
    local benchmark_cpus=$1
    SETUP_HEADING "Tune system for benchmarking"
    # prompt for password upfront if needed
    sudo --validate
    # When relevant, we record initial values just before setting them

    # Disable simultaneous multithreading (SMT)
    # https://www.kernel.org/doc/html/latest/admin-guide/abi-testing.html#abi-sys-devices-system-cpu-smt
    SMT_PATH=/sys/devices/system/cpu/smt/control
    if [[ -f $SMT_PATH ]]; then
        SETUP_HEADING "Disabling simultaneous multithreading (SMT)"
        INITIAL_SMT=$(cat $SMT_PATH)
        SETUP_INFO "'$INITIAL_SMT'=>'off' ($SMT_PATH)"
        echo off | sudo tee $SMT_PATH >/dev/null
    fi

    # Disable address space randomization
    # https://www.kernel.org/doc/html/latest/admin-guide/sysctl/kernel.html#randomize-va-space
    VA_SPACE_PATH=/proc/sys/kernel/randomize_va_space
    if [[ -f $VA_SPACE_PATH ]]; then
        SETUP_HEADING "Disabling address space randomization"
        INITIAL_VA_SPACE=$(cat $VA_SPACE_PATH)
        SETUP_INFO "'$INITIAL_VA_SPACE'=>'0' ($VA_SPACE_PATH)"
        echo 0 | sudo tee $VA_SPACE_PATH >/dev/null
    fi

    # Disable Intel P-state turbo mode
    # https://www.kernel.org/doc/html/latest/admin-guide/pm/intel_pstate.html#global-attributes
    INTEL_PSTATE_NO_TURBO_PATH=/sys/devices/system/cpu/intel_pstate/no_turbo
    if [[ -f $INTEL_PSTATE_NO_TURBO_PATH ]]; then
        SETUP_HEADING "Disabling Intel P-state turbo mode"
        INITIAL_INTEL_PSTATE_NO_TURBO=$(cat $INTEL_PSTATE_NO_TURBO_PATH)
        SETUP_INFO "'$INITIAL_INTEL_PSTATE_NO_TURBO'=>'1' ($INTEL_PSTATE_NO_TURBO_PATH)"
        echo 1 | sudo tee $INTEL_PSTATE_NO_TURBO_PATH >/dev/null
    fi

    # Disable processor boosting
    # https://www.kernel.org/doc/html/latest/admin-guide/pm/cpufreq.html#the-boost-file-in-sysfs
    CPUFREQ_BOOST_PATH=/sys/devices/system/cpu/cpufreq/boost
    if [[ -f $CPUFREQ_BOOST_PATH ]]; then
        SETUP_HEADING "Disabling processor frequency boosting"
        INITIAL_CPUFREQ_BOOST=$(cat $CPUFREQ_BOOST_PATH)
        SETUP_INFO "'$INITIAL_CPUFREQ_BOOST' => '0' ($CPUFREQ_BOOST_PATH)"
        echo 0 | sudo tee $CPUFREQ_BOOST_PATH >/dev/null
    fi

    SETUP_HEADING "Setting up dedicated benchmark cgroup"
    # Check if we are on a cgroups v2 system
    # Since v1 can be enabled alongside v2 (e.g. via systemd.unified_cgroup_hierarchy=0 in /etc/default/grub),
    # we also check the existence of /sys/fs/cgroup/cgroup.controllers to determine whether v2 is the active one
    if grep -q "cgroup2" /proc/mounts && [[ -f /sys/fs/cgroup/cgroup.controllers ]]; then
        # Refer to: https://www.kernel.org/doc/html/latest/admin-guide/cgroup-v2.html
        SETUP_INFO "Detected cgroups v2 (unified hierarchy)"
        # In cgroups v2, we use cpuset.cpus instead of the v1 path
        USING_CGROUPV2=true
        ROOT_CGROUP_PATH="/sys/fs/cgroup"
        BENCHMARK_CGROUP_PATH="$ROOT_CGROUP_PATH/benchmark"
    else
        # Legacy cgroups v1 system
        # Refer to: https://www.kernel.org/doc/html/latest/admin-guide/cgroup-v1/index.html
        SETUP_INFO "Detected cgroups v1 (legacy)"
        USING_CGROUPV2=false
        ROOT_CGROUP_PATH="/sys/fs/cgroup/cpuset"
        BENCHMARK_CGROUP_PATH="$ROOT_CGROUP_PATH/benchmark"

        # Check if cpuset is already mounted
        if mountpoint -q $ROOT_CGROUP_PATH; then
            SETUP_INFO "Cpuset already mounted, using existing mount"
        else
            SETUP_INFO "Mounting cpuset virtual filesystem ($ROOT_CGROUP_PATH)"
            mkdir -p $ROOT_CGROUP_PATH
            sudo mount -t cgroup -ocpuset cpuset $ROOT_CGROUP_PATH || {
                ERROR_HEADING "Failed to mount cpuset. Please check your system configuration."
                exit 1
            }
            CPUSET_MOUNTED_BY_SCRIPT=1
        fi
    fi
    SETUP_INFO "Creating benchmark cgroup ($BENCHMARK_CGROUP_PATH)"
    sudo mkdir -p "$BENCHMARK_CGROUP_PATH"
    SETUP_INFO "Setting cpuset with CPUs $benchmark_cpus ($BENCHMARK_CGROUP_PATH/cpuset.cpus)"
    echo $benchmark_cpus | sudo tee $BENCHMARK_CGROUP_PATH/cpuset.cpus >/dev/null || {
        ERROR_HEADING "Can't write selected CPUs to cpuset.cpus, please check whether all of the CPU numbers $benchmark_cpus exist:"
        echo -e "lscpu:\n$(lscpu --extended)"
        exit 1
    }
    if [[ "$USING_CGROUPV2" == "true" ]]; then
        SETUP_INFO "Setting as partition root for exclusive CPU access ($BENCHMARK_CGROUP_PATH/cpuset.cpus.partition)"
        echo root | sudo tee $BENCHMARK_CGROUP_PATH/cpuset.cpus.partition >/dev/null
        # the cgroup is now the root of a new cpuset partition with exclusive access to the allocated CPUs
    else
        SETUP_INFO "Setting exclusive CPU placement ($BENCHMARK_CGROUP_PATH/cpuset.cpu_exclusive)"
        echo 1 | sudo tee $BENCHMARK_CGROUP_PATH/cpuset.cpu_exclusive >/dev/null
    fi
    SETUP_INFO "Setting memory node 0 ($BENCHMARK_CGROUP_PATH/cpuset.mems)"
    echo 0 | sudo tee $BENCHMARK_CGROUP_PATH/cpuset.mems >/dev/null

    # Set scaling governor to performance
    # https://www.kernel.org/doc/html/latest/admin-guide/pm/cpufreq.html#performance
    SETUP_HEADING "Setting scaling governor for CPUs $benchmark_cpus"
    declare -Ag INITIAL_SCALING_GOVERNOR
    for i in $benchmark_cpus
    do
        # This is only available if the kernel has been compiled with CPU frequency scaling support (cpufreq)
        # Although we expect this to be in place, we check and notify if not available
        if [[ -d $(CPUFREQ_PATH $i) ]]; then
            CURRENT_GOVERNOR=$(cat $(SCALING_GOVERNOR_PATH $i))
            SETUP_INFO "CPU $i: '$CURRENT_GOVERNOR'=>'performance' ($(SCALING_GOVERNOR_PATH $i))"
            echo performance | sudo tee $(SCALING_GOVERNOR_PATH $i) >/dev/null
            INITIAL_SCALING_GOVERNOR[$i]=$CURRENT_GOVERNOR
        else
            SETUP_INFO "No CPU frequency scaling support for CPU $i at $(CPUFREQ_PATH $i)"
        fi
    done
    unset CURRENT_GOVERNOR

    # Execute command in tuned system context
    SETUP_HEADING "Attaching current shell PID $$ to the benchmark cgroup"
    if [[ "$USING_CGROUPV2" == "true" ]]; then
        SETUP_INFO "cgroups v2: $BENCHMARK_CGROUP_PATH/cgroup.procs"
        echo $$ | sudo tee $BENCHMARK_CGROUP_PATH/cgroup.procs >/dev/null
        SETUP_INFO "cgroup for PID $$: $(cat /proc/$$/cgroup)"
    else
        SETUP_INFO "cgroups v1: $BENCHMARK_CGROUP_PATH/tasks"
        echo $$ | sudo tee $BENCHMARK_CGROUP_PATH/tasks >/dev/null
        SETUP_INFO "cgroup for PID $$: $(cat /proc/$$/cpuset)"
    fi

    SETUP_HEADING "System tuning completed"
}

# Revert system tuning changes
system_cleanup() {
    # NOTE: The cleanup might be invoked multiple times (which can happen in case of Ctrl+C)
    # - We unset the relevant variables to keep track of what was already cleanup.
    # - The approach is also robust to Ctrl+C during the execution of cleanup() itself.

    # exit early if still pending (parts of) the cleanup
    if ! [[ -v CLEANUP_PENDING ]]; then exit; fi

    CLEANUP_HEADING "Revert system tuning changes"
    # prompt for password upfront if needed
    sudo --validate

    if [[ -v INITIAL_SCALING_GOVERNOR[@] ]]; then
        if [[ ${#INITIAL_SCALING_GOVERNOR[@]} -gt 0 ]]; then
            CLEANUP_HEADING "Restoring initial scaling governor state"
            for i in "${!INITIAL_SCALING_GOVERNOR[@]}"
            do
                CLEANUP_INFO "CPU $i: '${INITIAL_SCALING_GOVERNOR[$i]}' ($(SCALING_GOVERNOR_PATH $i))"
                echo ${INITIAL_SCALING_GOVERNOR[$i]} | sudo tee $(SCALING_GOVERNOR_PATH $i) >/dev/null
                unset INITIAL_SCALING_GOVERNOR[$i]
            done
        fi
    fi

    if [[ -v INITIAL_SMT ]]; then
        CLEANUP_HEADING "Restoring initial simultaneous multithreading (SMT) state"
        CLEANUP_INFO "'$INITIAL_SMT' ($SMT_PATH)"
        echo $INITIAL_SMT | sudo tee $SMT_PATH >/dev/null
        unset INITIAL_SMT
    fi

    if [[ -v INITIAL_VA_SPACE ]]; then
        CLEANUP_HEADING "Restoring initial address space randomization state"
        CLEANUP_INFO "'$INITIAL_VA_SPACE' ($VA_SPACE_PATH)"
        echo $INITIAL_VA_SPACE | sudo tee $VA_SPACE_PATH >/dev/null
        unset INITIAL_VA_SPACE
    fi

    if [[ -v INITIAL_INTEL_PSTATE_NO_TURBO ]]; then
        CLEANUP_HEADING "Restoring initial Intel p-state turbo mode state"
        CLEANUP_INFO "'$INITIAL_INTEL_PSTATE_NO_TURBO' ($INTEL_PSTATE_NO_TURBO_PATH)"
        echo $INITIAL_INTEL_PSTATE_NO_TURBO | sudo tee $INTEL_PSTATE_NO_TURBO_PATH >/dev/null
        unset INITIAL_INTEL_PSTATE_NO_TURBO
    fi

    if [[ -v INITIAL_CPUFREQ_BOOST ]]; then
        CLEANUP_HEADING "Restoring initial processor boosting state"
        CLEANUP_INFO "'$INITIAL_CPUFREQ_BOOST' ($CPUFREQ_BOOST_PATH)"
        echo $INITIAL_CPUFREQ_BOOST | sudo tee $CPUFREQ_BOOST_PATH >/dev/null
        unset INITIAL_CPUFREQ_BOOST
    fi

    if [[ -v BENCHMARK_CGROUP_PATH ]]; then
        if [[ -d $BENCHMARK_CGROUP_PATH ]]; then
            CLEANUP_HEADING "Cleaning up benchmark cgroup"
            # cgroups v2 cleanup
            if [[ "$USING_CGROUPV2" == "true" ]]; then
                CLEANUP_INFO "Moving PID $$ (current shell) out of benchmark cgroup"
                echo $$ | sudo tee $ROOT_CGROUP_PATH/cgroup.procs >/dev/null
                # there should be no other PIDs left to move, but we still iterate
                if [[ -f $BENCHMARK_CGROUP_PATH/cgroup.procs ]]; then
                    for pid in $(cat $BENCHMARK_CGROUP_PATH/cgroup.procs); do
                        CLEANUP_INFO "Moving PID $pid out of benchmark cgroup"
                        echo $pid | sudo tee $ROOT_CGROUP_PATH/cgroup.procs >/dev/null
                    done
                fi
                CLEANUP_INFO "Removing benchmark cgroup ($BENCHMARK_CGROUP_PATH)"
                sudo rmdir $BENCHMARK_CGROUP_PATH
            else
                # cgroups v1 cleanup
                CLEANUP_INFO "Moving PID $$ (current shell) out of benchmark cgroup"
                echo $$ | sudo tee $ROOT_CGROUP_PATH/tasks >/dev/null
                # there should be no other PIDs left to move, but we still iterate
                if [[ -f $BENCHMARK_CGROUP_PATH/tasks ]]; then
                    for pid in $(cat $BENCHMARK_CGROUP_PATH/tasks); do
                        CLEANUP_INFO "Moving PID $pid out of benchmark cgroup"
                        echo $pid | sudo tee $ROOT_CGROUP_PATH/tasks >/dev/null
                    done
                fi
                CLEANUP_INFO "Removing benchmark cgroup ($BENCHMARK_CGROUP_PATH)"
                sudo rmdir $BENCHMARK_CGROUP_PATH
                # Only unmount if mounted
                if [[ -v CPUSET_MOUNTED_BY_SCRIPT ]]; then
                    CLEANUP_INFO "Unmounting and removing cpuset filesystem ($ROOT_CGROUP_PATH)"
                    sudo umount $ROOT_CGROUP_PATH
                    sudo rmdir $ROOT_CGROUP_PATH
                    unset CPUSET_MOUNTED_BY_SCRIPT
                fi
            fi
        fi
        unset BENCHMARK_CGROUP_PATH
    fi

    unset CLEANUP_PENDING
    CLEANUP_HEADING "Reverting system tuning changes completed"
}


# ----- Benchmark discovery -----
# Return benchmark environment names selected via `-e`, or all if none were specified
discover_bench_envs() {
    local benches_dir="$1"
    local found_env_names=()
    # With no bench names specified, get all bench names from the directory
    if [ ${#env_names[@]} -eq 0 ]; then
        for bench_env_dir in $(ls -d $benches_dir/env_*); do
            found_env_names+=("$(basename "$bench_env_dir" | sed 's/^env_//')")
        done
    else
        # Otherwise, check which specified bench names exist in the directory
        for env_name in "${env_names[@]}"; do
            if [ -d "$benches_dir/env_$env_name" ]; then
                found_env_names+=("$env_name")
            fi
        done
    fi
    echo "${found_env_names[@]}"
}
# Return bench names selected via `-b`, or all if none were specified
discover_env_benches() {
    local bench_env_dir="$1"
    local found_bench_names=()
    # With no bench names specified, get all bench names from the directory
    if [ ${#bench_names[@]} -eq 0 ]; then
        for bench_file in "$bench_env_dir"/bench_*.py; do
            found_bench_names+=("$(basename -s .py "$bench_file" | sed 's/^bench_//')")
        done
    else
        # Otherwise, check which specified bench names exist in the directory
        for bench_name in "${bench_names[@]}"; do
            if [ -f "$bench_env_dir/bench_$bench_name.py" ]; then
                found_bench_names+=("$bench_name")
            fi
        done
    fi
    echo "${found_bench_names[@]}"
}


# ----- Benchmark execution status -----
report_status() {
    if [[ -v BENCHMARK_COMPLETED ]]; then
        BENCHMARK_HEADING "Benchmarks completed successfully"
    else
        ERROR_HEADING "There were errors while setting up or running benchmarks"
    fi
}


# ===== Execution =====

# ----- Setup -----

# Parse arguments
parse_args "$@"
# => defines:
# - benchmark_cpus (space-separated), not set if no --cpus argument was specified
# - list_benches, defined ony if -l was specified
# - root_dir
# - env_names (array), 0-length if no -e argument was specified
# - bench_names (array), 0-length if no -b argument was specified
# - pyperf_args (array), 0-length if no argument was specified

if ! [[ -v list_benches ]]; then
    # Detect CPUs if not specified
    if [[ -v benchmark_cpus ]]; then
        SETUP_HEADING "CPUs for benchmarking: $benchmark_cpus"
    else
        detect_benchmark_cpus
        # => defines benchmark_cpus
    fi

    # System tuning
    CLEANUP_PENDING=1
    on_exit () {
        system_cleanup
        report_status
    }
    trap on_exit EXIT SIGINT SIGQUIT
    system_tuning "$benchmark_cpus"
fi


# ----- Benchmarks -----

if [[ -v list_benches ]]; then
    BENCHMARK_HEADING "Discovering benchmarks"
else
    BENCHMARK_HEADING "Running benchmarks"
    conda_env_prefix=~/.benchmarks/benchmark_env
    conda env remove -p $conda_env_prefix -y &> /dev/null || true
    rm -rf $conda_env_prefix || true
fi
benches_dir="$root_dir/benches"
results_dir="$root_dir/benchmark_results"
if [[ -d $benches_dir ]]; then
    BENCHMARK_INFO "Benchmarks directory: $benches_dir"
else
    ERROR_INFO "Benchmarks directory not found: $benches_dir"
    exit 1
fi
if [ ${#env_names[@]} -gt 0 ]; then
    BENCHMARK_INFO "Considering specified environments: ${env_names[*]}"
fi
if [ ${#bench_names[@]} -gt 0 ]; then
    BENCHMARK_INFO "Considering specified benches: ${bench_names[*]}"
fi

# Detect and run specified benchmarks
found_env_names=($(discover_bench_envs "$benches_dir"))
if [ ${#found_env_names[@]} -eq 0 ]; then
    ERROR_INFO "No benchmark environments found in $benches_dir"
else
    BENCHMARK_INFO "Found benchmark environments: ${found_env_names[*]}"
fi
for bench_env_name in "${found_env_names[@]}"; do
    bench_env_dir="$benches_dir/env_$bench_env_name"
    BENCHMARK_HEADING "Benchmark environment: $bench_env_name"
    found_bench_names=($(discover_env_benches "$bench_env_dir"))
    if [ ${#found_bench_names[@]} -gt 0 ]; then
        BENCHMARK_INFO "Found benches: ${found_bench_names[*]}"
    else
        ERROR_INFO "No benches for environment $bench_env_name in $bench_env_dir"
    fi
    if ! [ -v list_benches ] && [ ${#found_bench_names[@]} -gt 0 ]; then # check array has at least one element
        BENCHMARK_INFO "Creating benchmark environment: $bench_env_name"
        conda create -p $conda_env_prefix -y --file "$bench_env_dir/conda/conda-linux-64.lock" 1> /dev/null
        bench_results_dir="$results_dir/"$(basename "$bench_env_dir")
        mkdir -p "$bench_results_dir"
        for bench_name in "${found_bench_names[@]}"; do
            BENCHMARK_HEADING "Running benchmark $bench_name for environment $bench_env_name"
            bench_results_file="$bench_results_dir/bench_$bench_name.json"
            if [[ -f  "$bench_results_file" ]]; then
                rm "$bench_results_file"
            fi
            BENCHMARK_INFO "Bench script path: $bench_env_dir/bench_$bench_name.py"
            BENCHMARK_INFO "Bench results path: $bench_results_file"
            conda run --no-capture-output -p "$conda_env_prefix" python "$bench_env_dir/bench_$bench_name.py" ${pyperf_args[*]} -o "$bench_results_file"
        done
        conda env remove -p $conda_env_prefix -y &> /dev/null || true
        rm -rf $conda_env_prefix || true
    fi
done

BENCHMARK_COMPLETED=1
