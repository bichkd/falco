# Copilot instructions for falco

Falco is a C++23 reimplementation of FastQC: it reads FASTQ (plain, gzip, BGZF), SAM, or BAM (from files or stdin) and writes `fastqc_data.txt`, `fastqc_report.html`, `summary.txt` (and optionally `preseq_hist.txt`) into `OUTDIR/<input name without extension>/`.

## Build, test, lint

Requires GCC >= 14.2 (macOS: GCC >= 15, not 16.1) or Clang >= 20, CMake >= 3.30, and HTSlib >= 1.18, libdeflate, zlib. ISA-L is optional (`-DUSE_ISAL=on`). `samtools` is needed by some tests. The compiler often has to be given explicitly.

```console
cmake -B build -DCMAKE_CXX_COMPILER=g++-15 -DCMAKE_BUILD_TYPE=Release
cmake --build build -j8
ctest --test-dir build --output-on-failure
```

- Release builds are the supported configuration (the code relies on the optimizer, and Release enables IPO). CI test and static-analysis jobs use the non-standard `-DCMAKE_BUILD_TYPE=Build` for faster compiles.
- `-Wall -Wextra -Wpedantic -Werror -Wfatal-errors` are always on.
- On macOS with Homebrew, CI also passes `-DCMAKE_CXX_FLAGS="-I$(brew --prefix)/include" -DCMAKE_EXE_LINKER_FLAGS="-L$(brew --prefix)/lib"`.
- Other options: `-DUSE_MMAP_FOR_PLAIN_FASTQ=on` (alternate `fastq_file` implementation), `-DFALCO_TESTS=off`, `-DPACKAGE=on` (CPack; see `cmake/package.cmake`).

### Tests

Tests are bash scripts in `data/test_scripts/`, registered by name in `cmake/tests.cmake`. The build dir gets symlinks to `data/test_scripts` and `data/test_data`, and scripts run `./falco` from the build dir. Each script runs falco and checks the md5 of the resulting `fastqc_data.txt` against `data/test_data/md5sum.txt` (only `fastqc_data.txt` is checked; HTML and summary are not).

Single test:

```console
ctest --test-dir build -R "BAM input" --output-on-failure
# or directly
cd build && bash test_scripts/bam.sh
```

- When a change intentionally alters `fastqc_data.txt`, update the corresponding hash in `data/test_data/md5sum.txt`. The output path in that file (`./<outdir>/<name>/fastqc_data.txt`) is how a script finds its own line, so each script needs a unique `outdir`.
- A new test needs both a script in `data/test_scripts/` and an `add_test` line in `cmake/tests.cmake`.
- Scripts `exit 77` when inputs or `samtools` are missing, but no `SKIP_RETURN_CODE` is set, so ctest reports these as failures.

### Static analysis / formatting

Config files at the repo root: `.clang-format`, `.clang-tidy` (all warnings are errors), `CPPLINT.cfg`, `.cppcheck_suppress`, `iwyu.json`. Analyzers run as part of a compile in a separate build dir:

```console
cmake -B build_tidy -DSTATIC_ANALYSIS=on -DRUN_CLANG_TIDY=on -DCMAKE_BUILD_TYPE=Build
cmake --build build_tidy -j4
```

Swap in `-DRUN_CPPCHECK=on`, `-DRUN_CPPLINT=on`, or `-DRUN_IWYU=on`; with none selected, all four run. Formatting check as in CI (excluding vendored code):

```console
git ls-files '*.*pp' | grep -v "\(CLI11\|nlohmann\|boost\|fmt\)" | xargs clang-format -n -Werror
```

## Architecture

Everything compiles into one executable; each `src/*.cpp` is a CMake `OBJECT` library that is linked into `falco` in `CMakeLists.txt`.

Pipeline (`src/falco.cpp` `main`):

1. CLI11 parses args into a `run_mode`. An optional `--config` file (FastQC `limits.txt` format) is parsed by `falco_config.cpp` into graders and mode settings; command-line flags take priority.
2. Process-wide singletons are initialized: `grader_set`, `adapter_set`, `contaminant_set`, each via a static `instance(...)` whose first call fixes its contents.
3. `get_file_info` detects the format (`falco_file_format`, via HTSlib), estimates read count/length, and detects tile-id position, producing one `file_info` per input.
4. `make_reads_files` wraps a format-specific reader (`fastq_file`, `fastq_gz_file`, `fastq_bgzf_file`, `bam_file`, `sam_file`, `fastq_stdin`, `sam_stdin`) in the type-erased `reads_file_t` (`reads_file.hpp`).
5. `analyze` (`falco_analyzer.cpp`) runs N worker `jthread`s over a shared `task_queue`. Tasks are the `task_t` variant in `falco_task.hpp`: a `std::monostate` means "read more of file X", which calls that reader's `make_tasks` to push chunk tasks (`fq_task_t`, `bam_task_t`, `bgzf_block_t` for decompression, ...). Per-file `n_tasks` counters decide when to enqueue the next read; the run ends when all readers are inactive.
6. Each thread owns a `results_collector` per file (`results_collector.hpp`); `process_one_read` updates every per-read statistic. After workers join, collectors are merged pairwise in a tree (`accumulate_results` -> `add_and_consume`), then `finalize` deduces quality encoding and finishes tile stats.
7. `results_summary` turns a collector into summary stats and grades (`falco_grade`), and renders `report.cpp` (`fastqc_data.txt`), `html.cpp` (with `html_boilerplate.hpp`), and `summary.txt`.

Readers and records share a duck-typed interface rather than a base class:

- Reader: free functions `make_tasks(reader, n_threads, file_id, tq, n_tasks)` and `reset(reader)`, plus `operator bool` meaning "more input". `make_tasks` is responsible for incrementing `n_tasks`.
- Record (`fqrec`, `samrec`, `bamrec`): free functions `get_next`, `get_seq`, `get_seq_end`, `get_seq_size`, `get_qual`, `get_qual_end` used generically by `results_collector` and `tile_processor`. Bases are converted to numeric codes at parse time in each record type, with every non-ACGT symbol treated as N.

Adding an input format touches: a reader class, a task type in `task_t`, a `process_reads` overload in `results_collector.hpp`, dispatch in `falco_analyzer.cpp`, detection in `falco_file_format`, an `estimate_n_reads_*`, and `make_reads_files`/`get_file_info` in `falco.cpp`. Adding an analysis touches: `run_mode` (flag and default, plus its config label), `results_collector` (accumulate and merge), `results_summary` (summarize/grade), `report.cpp`, and `html.cpp`.

Nondeterminism is by design: with multiple threads, tile analysis (1/10 of reads) and the default duplication sampling (~1M reads) depend on thread scheduling, so results and even grades can vary between runs. Regression tests are mostly single-threaded for this reason.

## Data files

- `data/Configuration/` holds FastQC's `limits.txt`, `adapter_list.txt`, `contaminant_list.txt` (GPL-3.0, copied from FastQC). `cmake/configure_data.cmake` copies them into `build/share/falco`; at runtime `falco::get_share_dir()` finds them relative to the binary (`<bindir>/share/falco` or `<bindir>/../share/falco`). Default graders are also compiled into `falco_grade.cpp`.
- `--license` output is generated at configure time from `data/LICENSE` (plus `data/ISA_license_text.txt` with ISA-L) via `data/LICENSES.inc.in` -> `license.h`.
- The version comes from `project(VERSION ...)` in `CMakeLists.txt` via `config.h.in`; release workflows read it from there with awk, so keep the `  VERSION x.y.z` line format. User-facing changes go in `CHANGELOG.md`.
- `docs/readthedocs/docs/index.md` largely duplicates `README.md` (MkDocs, `strict: true`); keep them in sync. Both refer to `linux-release.yml`/`macos-release.yml`, but the actual from-source dependency build steps are in `.github/workflows/make-binary-linux.yml` and `make-binary-macos.yml`.

## Conventions

- Each source file starts with `// SPDX-License-Identifier: MIT; Copyright 2026 Andrew D Smith`. Header guards are `SRC_<FILE>_HPP_`.
- Style is set by `.clang-format`: 2-space indent, 80 columns, return type on its own line, trailing return types (`auto f(...) -> T`), and `[[nodiscard]]` on value-returning functions. `// clang-format off/on` is used around hand-aligned blocks (CLI option tables, initializer lists, one-line accessors).
- Include order: project headers, then vendored (`"CLI11/CLI11.hpp"`, `"fmt/..."`, `"nlohmann/json.hpp"`), then `<config.h>`/`<license.h>`, then the standard library. IWYU is enforced; use `// IWYU pragma: keep` where needed.
- clang-tidy failures are errors; suppress them locally with `// NOLINT(check)`, `// NOLINTNEXTLINE(check)` or `NOLINTBEGIN/END`, and cppcheck with `// cppcheck-suppress id`.
- Vendored, header-only third-party code lives in `src/CLI11`, `src/fmt`, `src/nlohmann`, `src/boost`. Do not edit or format it. `fmt` is used header-only: each TU defines `FMT_HEADER_ONLY` before including it. Most formatting uses `std::format`/`std::print`.
- `run_mode` flags are tri-state ints (1 on, -1 off, 0 unassigned). Setters ignore 0, which is how command-line values override config-file values only when given; `set_unassigned()` then applies defaults.
- Author notes in comments are prefixed `ADS:`.
- Commit subjects are `path/to/file: description` (e.g. `src/html.cpp: fixing ...`).
