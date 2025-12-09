# Accurate benchmarking at scale

This project provides functionality to run reproducible and accurate benchmarks at scale and reliably through Python and Linux kernel tuning.

Running and measuring benchmarks is based on [pyperf](https://pyperf.readthedocs.io/), executed in [Conda](https://docs.conda.io/) environments for reproducibility and to manage dependencies beyond Python (e.g., to control the usage of BLAS implementations like OpenBLAS or MKL). In particular, benchmarks can be run across several independent, fully reproducible Conda environments with locked dependencies, allowing to assess performance for alternative libraries and their versions. Conda must be [installed](https://docs.conda.io/projects/conda/en/stable/user-guide/install/index.html) and available on the `PATH` (e.g., via `conda init`). We recommend using the [Miniforge installer](https://conda-forge.org/download/) for licensing reasons.

## Running benchmarks

The entry point `benchmark.sh` runs for a root directory, where files `benches/env_<ENV_NAME>/bench_<BENCH_NAME>.py` define multiple benchmarks across different environments (see below for full details about the [expected structure](#benchmarks-definition-and-structure)):

```sh
./benchmark.sh -d <ROOT_DIR> --cpus <i>,<j>,...
```

You can make sure `benchmark.sh` is executable by running `chmod +x benchmark.sh`.

The script modifies operating system settings to perform Linux kernel tuning in order to improve benchmark accuracy (see [System tuning](#system-tuning) below for details), and restores original settings before exiting. Since these settings are only accessible with elevated permissions via `sudo`, the script prompts for the user's password.

Benchmark progress and summary results are reported in the terminal, while full benchmark results in [pyperf JSON format](https://pyperf.readthedocs.io/en/latest/api.html#pyperf-json-format) are produced in `<ROOT_DIR>` as `benchmark_results/env_<ENV_NAME>/bench_<BENCH_NAME>.json`. These JSON files can be used to visualize basic statistics with pyperf (e.g. via `pyperf stats bench_<BENCH_NAME>.json`), but also processed and analyzed further to produce accurate and extensive comparison reports.

Argument `--cpus` is key to accurate benchmarking, as it specifies the comma-separated list of logical CPU numbers to run the benchmark on. See [Benchmark CPUs](#benchmark-cpus) below.

The entry point has additional command-line arguments to consider only specific environments/benchmarks, and to control `pyperf`'s iterations if needed. See `./benchmark.sh  --help` for details.

### Example: Simulated cash flow data

An example is included in the project under [`cashflow/`](cashflow), where benchmarks for computing statistics on simulated cash flow data are defined across alternative [pandas](https://pandas.pydata.org/) and [Polars](https://docs.pola.rs/) implementations.

The example benchmarks can be executed on a generated small-size dataset as follows:

```sh
cashflow/data/gen.sh
./benchmark.sh -d cashflow --cpus 0,1,2,3
```

## Benchmarks definition and structure

Several benchmarks can be defined and run across different environments, under a directory `benches/` with the following structure:

```text
benches
├── env_<ENV_NAME>
│   ├── bench_<BENCH_NAME>.py
│   ├── bench_<...>.py
│   └── conda
│       └── conda-linux-64.lock
└── env_<...>
```

- The same filename `bench_<BENCH_NAME>.py` can appear under different `env_<ENV_NAME>`, allowing the same benchmark to be run and be compared in different environments.
- Several benchmarks can be defined for a given environment if they all refer to the same dependencies/libraries the environment specifies.
- Each benchmark file is executed via `python bench_<BENCH_NAME>.py` (in the corresponding environment), and should define a `pyperf.Runner` used to benchmark the relevant code. E.g.:

  ```py
  # bench_my_code.py
  import pyperf

  def my_code():
      ...

  if __name__ == "__main__":
      runner = pyperf.Runner()
      runner.bench_func("my_code", my_code)
  ```

- Each environment is defined by an _explicit_ specification/lock file `conda/conda-linux-64.lock`, so it can be created in a fully reproducible manner. File `conda-linux-64.lock` contains the list of resolved platform-specific dependencies, and can be obtained via `conda list --explicit --md5` (see ['Building identical conda environments'](https://docs.conda.io/projects/conda/en/latest/user-guide/tasks/manage-environments.html#building-identical-conda-environments)), or managed by [conda-lock](https://conda.github.io/conda-lock/).

The cash flow example under [`cashflow/`](cashflow) illustrates the definition of benchmarks according to this structure.

## System tuning

The `benchmark.sh` functionality targets several kernel-level settings to tune the system for stable and accurate benchmarking. Once the script completes (whether successfully or not), the original settings are restored.

Although pyperf provides some form of system tuning (via [`pyperf system tune`](https://pyperf.readthedocs.io/en/latest/cli.html#system-cmd)), our framework targets kernel-level settings directly and explicitly, relying on pyperf for orchestrating the repeated execution and for collecting measurements data/statistics.

Our approach to system tuning incorporates the following key kernel-level techniques:

- Disabling [simultaneous multithreading (SMT)](https://www.kernel.org/doc/html/latest/admin-guide/abi-testing.html#abi-sys-devices-system-cpu-smt): eliminates/minimizes resource sharing (execution units, caches, memory bandwidth, branch predictors, ...) and scheduling variability.
- Disabling [address space randomization](https://www.kernel.org/doc/html/latest/admin-guide/sysctl/kernel.html#randomize-va-space): ensures program memory layouts remain identical between runs, eliminating variability in code and data placement that can affect caching, branch prediction, and timing.
- Disabling Intel [P-state turbo mode](https://www.kernel.org/doc/html/latest/admin-guide/pm/intel_pstate.html#global-attributes): locks the CPU frequency to a fixed, stable level, preventing dynamic clock boosts that can vary with temperature, power, and workload.
- Disabling [processor frequency boosting](https://www.kernel.org/doc/html/latest/admin-guide/pm/cpufreq.html#the-boost-file-in-sysfs): prevents the CPU from dynamically changing its clock speed based on load or thermal conditions, ensuring a fixed, predictable frequency that eliminates run-to-run performance variation.
- Setting scaling governor to [performance](https://www.kernel.org/doc/html/latest/admin-guide/pm/cpufreq.html#performance): forces the processor to run at its maximum fixed frequency, preventing power-saving frequency scaling that can introduce timing variability.
- Defining a dedicated [control group](https://www.kernel.org/doc/html/latest/admin-guide/cgroup-v2.html): isolates CPU, memory, and I/O resources used by the benchmark process from other system processes, preventing interference and contention (see also [Benchmark CPUs](#benchmark-cpus) below).

Some settings are system-/architecture-specific and are only tuned if supported. Insights and details about the applied system tuning are reported in terminal during execution.

## Benchmark CPUs

A key aspect to accuracy and stability is to define a proper set of logical CPUs to run benchmarks on. As part of our [system tuning](#system-tuning), benchmark-related processes are confined to the logical CPUs specified via `--cpus`. The choice of CPUs depends on the specific machine architecture, and the user should usually

- select a single logical CPU per core to avoid hyper-threading;
- only consider performance cores (P-cores) on Intel architectures having both P-cores and efficiency E-cores.

An overview of the machine's logical CPUs/cores characteristics can be obtained by running `lscpu --extended`. In this context, the logical CPUs relevant for benchmarking can be defined by the following characteristics:

- Smallest CPU number within the same core number; i.e., avoid hyper-threaded logical CPUs for the same core
- CPUs with the largest maximum MHz; i.e., handle scenarios with different types of cores such as Intel P-cores and E-cores (where the latter run at a lower frequency)
- CPUs that are actually online

If the `--cpus` argument is omitted, `benchmark.sh` tries to infer relevant CPUs with the characteristics above. However, this may not be the best choice for the specific machine at hand. Therefore, the user should specify `--cpus` explicitly to match the target processor and architecture.
