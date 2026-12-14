#!/usr/bin/env bash
# SPDX-License-Identifier: MIT

# SAM records without optional fields, so QUAL ends the line

if [[ ! -e $(type -P samtools) ]]; then
    echo "samtools not found; skipping remaining tests";
    exit 77;
fi

prog=./falco
infile1=test_data/bam_1_notags.bam
outdir=sam_notags_out
# same name as in sam.sh: md5sum.txt expects the report for bam_1.bam as SAM
infile2=${outdir}/sam_1.sam
if [[ -e "${infile1}" ]]; then
    mkdir -p ${outdir}
    samtools view -h -o ${infile2} ${infile1}
    ${prog} -o ${outdir} ${infile2}
    perl -pi -e 's/-pfizer$// if $. == 1; close ARGV if eof' ${outdir}/*/fastqc_data.txt
    x=$(md5sum --ignore-missing -c test_data/md5sum.txt | \
            grep "${outdir}" | \
            grep -c "OK$")
    if [[ "${x}" != "1" ]]; then
        exit 1;
    fi
    rm -r ${outdir}
else
    echo "${infile1} not found; skipping remaining tests";
    exit 77;
fi
