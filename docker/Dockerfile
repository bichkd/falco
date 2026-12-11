FROM debian:trixie AS build

ARG ISAL_VERSION=2.32.1
ARG LIBDEFLATE_VERSION=1.27
ARG HTSLIB_VERSION=1.25

# g++-16 is only in forky; priority 100 keeps everything not requested with /forky on trixie.
# it is installed after build-essential: in the same transaction apt resolves libc6-dev from forky
COPY <<EOF /etc/apt/sources.list.d/forky.sources
Types: deb
URIs: http://deb.debian.org/debian
Suites: forky
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
COPY <<EOF /etc/apt/preferences.d/forky
Package: *
Pin: release n=forky
Pin-Priority: 100
EOF

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl bzip2 build-essential cmake nasm zlib1g-dev \
 && apt-get install -y --no-install-recommends g++-16/forky \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /src

RUN curl -fsSL "https://github.com/intel/isa-l/archive/refs/tags/v${ISAL_VERSION}.tar.gz" | tar -xz \
 && cmake -S "isa-l-${ISAL_VERSION}" -B isa-l-build \
      -DCMAKE_BUILD_TYPE=Release \
      -DBUILD_SHARED_LIBS=off \
      -DISAL_BUILD_TESTS=off \
      -DISAL_BUILD_PERF_TESTS=off \
      -DISAL_BUILD_FUZZ_TESTS=off \
      -DISAL_BUILD_ISAL_SHIM=off \
 && cmake --build isa-l-build -j"$(nproc)" \
 && cmake --install isa-l-build

RUN curl -fsSL "https://github.com/ebiggers/libdeflate/archive/refs/tags/v${LIBDEFLATE_VERSION}.tar.gz" | tar -xz \
 && cmake -S "libdeflate-${LIBDEFLATE_VERSION}" -B libdeflate-build \
      -DCMAKE_BUILD_TYPE=Release \
      -DLIBDEFLATE_BUILD_SHARED_LIB=off \
      -DLIBDEFLATE_BUILD_GZIP=off \
      -DLIBDEFLATE_BUILD_TESTS=off \
 && cmake --build libdeflate-build -j"$(nproc)" \
 && cmake --install libdeflate-build

RUN curl -fsSL "https://github.com/samtools/htslib/releases/download/${HTSLIB_VERSION}/htslib-${HTSLIB_VERSION}.tar.bz2" | tar -xj \
 && cd "htslib-${HTSLIB_VERSION}" \
 && ./configure \
      --disable-bz2 \
      --disable-libcurl \
      --disable-lzma \
      --disable-ref-cache \
      --with-libdeflate \
 && make -j"$(nproc)" CFLAGS="-Wall -O2 -fvisibility=hidden" libhts.a \
 && cp libhts.a /usr/local/lib/ \
 && cp -r htslib /usr/local/include/

WORKDIR /src/falco

COPY CMakeLists.txt config.h.in LICENSE ./
COPY cmake cmake
COPY data data
COPY src src

# PACKAGE links htslib, libdeflate, zlib, isa-l, libstdc++ and libgcc statically, leaving only glibc
RUN cmake -B build \
      -DCMAKE_CXX_COMPILER=g++-16 \
      -DCMAKE_BUILD_TYPE=Release \
      -DPACKAGE=on \
      -DUSE_ISAL=on \
      -DFALCO_TESTS=off \
 && cmake --build build -j"$(nproc)" \
 && cmake --install build --prefix /opt/falco

FROM debian:trixie-slim

# falco finds its data at ../share/falco relative to the binary; copy both and keep that layout
COPY --from=build /opt/falco/ /usr/local/

RUN falco --version
