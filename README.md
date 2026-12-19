
# Benchmark Rubik_2^3

## Table of Contents

1. [Installation](#installation)
2. [Features](#features)
3. [Usage](#usage)
4. [Output](#output)
5. [Calibration](#calibration)
6. [Changes](#changes)
7. [References](#references)
8. [License](#license)

## Installation

### Pre-requisites
The code is based on perl, but in order to run it properly the system requires compiling 
the underlying benchmark engine (Rubik_2^3) which is based on c++.

Under a basic  Linux installation it will require:
 * make
 * g++ and static libraries
 * git
 * some perl modules
 * bash, its built-in `time` measures the engine

#### Ubuntu/Debian
Tested command in Ubuntu 24.04 (with sudo)
```bash
sudo apt-get install make g++ git
```

#### RHEL/CentOS/Alma/Rocky
Tested commands in Almalinux 9 (as root), including the enabling of crb (powertools) repo
```bash
dnf install dnf-plugins-core
dnf config-manager --enable crb
dnf install make g++ glibc-static libstdc++-static perl-threads git
```

By default, the first run will indeed download and compile all necessary objects.

### Compilation
```bash
# Clone the repository
git clone https://github.com/alelorca/benchmark_rubik_2-3.git

# Navigate to the project directory
cd benchmark_rubik_2-3

# Run the makefile
make

# Optional: test the script, a few seconds
make check
```

The results are only comparable if the engine runs at the same speed, so `make` always downloads the same
version of Rubik_2^3, set by `ENGINE_VERSION` in the `Makefile`. If you already had an older copy, run
`make clean` and then `make` to replace it.

## Features
This tool is intended to provide a fast CPU benchmark, somewhat comparable to the HEPSPEC06 results [1].
Instead of running a commercial benchmark for hours, the code presented here runs in a couple of minutes
on current commercial hardware such as workstations or servers and also allows to check the scalability
of the system by running several simultaneous instances up to the amount of available logical CPUs.

The output is a CSV list of values which can easily be translated into a graph for comparison purposes.

The amount of RAM needed is around 400 MiB per instance. With `--multi` there are up to 4 instances per logical
CPU, so a system with 16 CPUs needs about 25 GiB to complete all the runs.

HEPSPEC06 was replaced by HEPScore23 as the benchmark of the WLCG in April 2023 [3]. The values given here are
still estimations of HEPSPEC06.

## Usage

```bash
# Get the help
./benchmark_rubik.pl -h
``` 

In general it is nice to either run in quiet mode or separate the stderr with the benchmarking engine output
from the benchmark results:
```bash
./benchmark_rubik.pl 2>rubik_2^3.log
```

If running in multi-threaded mode beware that the code will run multiple times:
 - 1 instance
 - 2 simultaneous instances
 - ...
 - N simultaneous instances (where N is the number of the logical CPUs in the system)
 - 2xN simultaneous instances
 - 4xN simultaneous instances
being the purpose of running over the amount of total CPUs the stress of the system under expected overload 
and check if the total equivalent HS06 result is stable.

```bash
./benchmark_rubik.pl --quiet --multi | tee benchmark_multi.csv
```

Without enough memory the system may stop these or other programs. Limit the instances with `--max-instances=N`, which
is also the last run. For example, for a system with 16 logical CPUs and 16 GiB of RAM (1, 2, 4, 8 and 16 instances):
```bash
./benchmark_rubik.pl --quiet --multi --max-instances=16 | tee benchmark_multi.csv
```

With `--output=FILE` the engine also writes its complete table to a file (about 364 MB). Writing it takes time, so
do not compare that result with the normal ones. It can not be used with `--multi`.

## Output
The values provided are trying to estimate an average of what the full HEPSPEC06 benchmark result would be. Indeed the calculation is very simple and just adjusts some coefficients to have similar values on target systems which were calibrated around 2008, now probably obsolete. Nevertheless, we can just compare the output of several systems and get an idea about how powerful their CPUs are.

Let's consider the following result:
```
$ ./benchmark_rubik.pl --quiet
Hostname,N_threads,Total_HS06,Err_Total_HS06,Avg_HS06,Err_Avg_HS06,CPU(%)
1ca2fb1982f5,1,30.57,0.38,30.57,0.38,99
```
In this case, the single-threaded power of the CPU is 30.57 with an error of 0.38, being the units arbitrary but the greater the better (kind of inverse to the elapsed computing time). The CPU thread was running at 99% which is indicative if there was some other processes on the system using the CPU as well.

The error combines the uncertainty of the coefficient (9/729, about 1.2%) and, when there are several instances,
the variation of their elapsed times. Up to version 1.3 the total only included the first one, so its errors were smaller.

The multi option allows for inspection of several simultaneous runs. For example, in a system with 16 cores and 16 GiB of RAM one could expect such output:
```
Hostname,N_threads,Total_HS06,Err_Total_HS06,Avg_HS06,Err_Avg_HS06,CPU(%)
desktop,1,30.15,0.37,30.15,0.37,99
desktop,2,53.62,0.66,26.81,0.33,99
desktop,4,90.96,1.12,22.74,0.3,99
desktop,8,152.24,1.88,19.03,0.28,99
desktop,16,193.17,2.38,12.08,0.21,97.94
desktop,32,173.54,2.14,5.43,0.23,50.03
```
where the last run of 64 instances failed due to lack of memory with a message like this:
```
Error: 5 of 64 instances failed, no result for them: Command terminated by signal 9 (exit status 137)
```
If any instance fails there is no result for that run, the script stops and its exit status is 1. Versions up to
1.3 could print a result that was too high in that case, so check old results if there were errors.

Still, the output allows to understand that the best behaviour is when running 16 threads since the value of the Total_HS06 (193.17) is the highest.

### Stderr
The stderr is just filled with the underlying Rubik_2^3 output. You can check the correctness by comparing the md5sum:
```bash
$ ./benchmark_rubik.pl 2>rubik_2^3.log
Hostname,N_threads,Total_HS06,Err_Total_HS06,Avg_HS06,Err_Avg_HS06,CPU(%)
c9bae085b1d8,1,27.09,0.33,27.09,0.33,99
$ md5sum rubik_2^3.log
ed8bf80a8e34d0926b87ab7fa2932988  rubik_2^3.log
```

## Calibration
The HS06 values use a fixed coefficient, 729 divided by the elapsed seconds, which has not been fitted again for
recent CPUs. It stays the same so that old and new results are comparable. Its error does not include
the differences between CPU families, which can be much larger.

It was compared in December 2026 with a server with two Intel Xeon Gold 6248R, whose HEPScore23 is 1162.3 [4]. With one
instance per logical CPU the result was 1320.55, 14% higher. One reason is hyper-threading, which increases the total of
this benchmark by 34% there, but usually less than 20% for HEPScore23. With one instance per physical core the
coefficient would be about 740, if hyper-threading is worth 16% in HEPScore23 as in the Xeon Gold 6130.

The results can also be given in other current scales, once they are calibrated in machines with a known score:

| Scale | Benchmark | Score to use | Instances |
|-------|-----------|--------------|-----------|
| HS23  | HEPScore23 [3] | Complete machine, from your own run or the table in [4] | One per logical CPU |
| GB6   | Geekbench 6 [5] | Single-core | 1 |
| GB7   | Geekbench 7 [5] | Single-core | 1 |
| GB6M  | Geekbench 6 [5] | Multi-core | 1 |
| GB7M  | Geekbench 7 [5] | Multi-core | 1 |

The scores of Geekbench 6 and 7 are not comparable with each other, so use the scale of the version you ran.

Do it in a machine without any other load:
```bash
# Example scores, use the ones of your machine
./benchmark_rubik.pl --quiet --calibrate=GB6:1300
./benchmark_rubik.pl --quiet --calibrate=GB7:1100
./benchmark_rubik.pl --quiet --calibrate=GB7M:4500
./benchmark_rubik.pl --quiet --calibrate=HS23:512.5
```
Each run adds a line to `calibration.csv`, with the coefficient (score per instance multiplied by the elapsed seconds)
the CPU model and its physical cores. With a score from the table, check that your machine has the same CPU, number of sockets and
hyper-threading setting. Lines from several machines can be joined in the same file, with only one header.

Then `--alternative` adds two columns for each calibrated scale, for example `GB7,Err_GB7`:
```bash
./benchmark_rubik.pl --quiet --alternative
```
 - HS23 is the total of all the instances, like `Total_HS06`. The coefficient is the average of the CPU models. It is
   calibrated with all the CPUs in use, so it is only reliable for one instance per logical CPU.
 - GB7 (and GB6 in the same way) is a single curve for all the machines. With `P` physical cores and `t` seconds for one
   instance, the estimated score for `n` instances is

   `GB7(n) = A * P^Q / t * min(n, P)^S`

   The limit is the number of physical cores: hyper-threading and more instances than CPUs do not increase it. `S` comes
   from the multi-core scores and `Q` corrects the differences between desktops and servers, if there are 3 CPU models
   or more. Only the time of one instance is used, so this column does not show how the real runs of `--multi` scale.
   For that use `Total_HS06`.
 - The error is the standard deviation of the CPU models around the average or the curve. Without enough models it is
   unknown, so the relative error of the HS06 coefficient (1.2%) is used. Take it as a minimum.

The file `calibration.csv` of the repository already has these calibrations, so `--alternative` works without any other.
Your own ones are added to them. The values for GB7 are `A = 62743`, `Q = -0.173` and `S = 0.742`:

| CPU | Cores / logical CPUs | Single-core | Curve | Multi-core | Curve | HS23 |
|-----|----------------------|-------------|-------|------------|-------|------|
| Intel i5-8500 | 6 / 6 | 1417 | 1602 | 5811 | 6059 | |
| Intel i7-11700 | 8 / 16 | 2062 | 1840 | 9067 | 8614 | |
| 2 x Intel Xeon Gold 5215 | 20 / 40 | 1180 | 1106 | 10800 | 10228 | |
| 2 x Intel Xeon Gold 6248R | 48 / 96 | 1192 [6] | 1240 | 20170 [6] | 21952 | 1162.3 [4] |

The error of GB7 is about 13% for one instance and 18% for 48 cores. The Gold 5215 was predicted with the other three
CPUs before knowing its scores, and the prediction was 8 to 9% too low. All of them are Intel, so other CPUs can differ more. The
scores of both Xeon are from published results of other servers with the same CPUs, approximate for the Gold 5215 and
with Windows for the Gold 6248R.

## Changes

### 1.4 (19 December 2026)
- A run where some instances fail has no result. Before, they could raise the total.
- `--calibrate` and `--alternative` give the results also in the scales of HEPScore23 and Geekbench.
- `--max-instances` limits the simultaneous instances of `--multi`.
- The error of the total includes the variation between instances.
- The packages `time` and `perl-Sys-Hostname` are not needed any more.
- The version of the engine is fixed, v1.0.1, so that the results stay comparable.
- `make check` tests the script.

The coefficient of the HS06 values is the same as in the previous versions.

## References
1. HEPSPEC06: <https://w3.hepix.org/benchmarking/HS06.html>
2. Rubik_2^3: <https://github.com/alelorca/rubik_2-3/>
3. HEPScore: A new CPU benchmark for the WLCG, <https://arxiv.org/abs/2306.08118>
4. HEPScore23 results: <https://w3.hepix.org/benchmarking/scores_HS23.html>
5. Geekbench: <https://www.geekbench.com/>
6. Geekbench 7 result of a Dell PowerEdge R740: <https://browser.geekbench.com/v7/cpu/492083>

## License
This project is licensed under the Apache v2 License - see the LICENSE file for details.
