#!/usr/bin/env bash
# SPDX-License-Identifier: MIT

# Test that a read error on stdin is reported: a directory as stdin makes
# read(2) fail with EISDIR

prog=./falco
indir=fastq_stdin_read_error_in
outdir=fastq_stdin_read_error_out
mkdir -p ${indir}
msg=$(${prog} -m 4M -o ${outdir} --stdin fq fastq_stdin_read_error < ${indir} 2>&1)
status=$?
rm -rf ${indir} ${outdir}
if [[ "${status}" == "0" ]] || \
       [[ "${msg}" != *"error reading fastq from stdin"* ]]; then
    echo "exit status: ${status}; output: ${msg}"
    exit 1
fi
