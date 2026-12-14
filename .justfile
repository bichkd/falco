cxx := env("CXX", "clang++")
brew := env("HOMEBREW_PREFIX", "/opt/homebrew")
cmake_flags := "-DCMAKE_CXX_COMPILER=" + cxx \
  + " -DCMAKE_CXX_FLAGS=-I" + brew + "/include" \
  + " -DCMAKE_EXE_LINKER_FLAGS=-L" + brew + "/lib"

default:
    @just --list

# default CMAKE_BUILD_TYPE=Build is unoptimized and matches CI test jobs
[arg("release", long, value="true")]
build release="false":
    cmake -B {{ if release == "true" { "build-release" } else { "build" } }} {{cmake_flags}} \
      -DCMAKE_BUILD_TYPE={{ if release == "true" { "Release" } else { "Build" } }}
    cmake --build {{ if release == "true" { "build-release" } else { "build" } }} -j {{num_cpus()}}

# optional filter is a ctest -R regex, e.g. `just test BAM`
test filter="": build
    ctest --test-dir build --output-on-failure {{ if filter == "" { "" } else { "-R '" + filter + "'" } }}

clean:
    rm -rf build build-release
