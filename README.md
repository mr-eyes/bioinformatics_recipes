# Bioinformatics Recipes

Small collection of shell scripts and a helper Python script for common
variant-processing tasks used in the Megan Dennis Lab (UCDavis).

Files
-----
- `benchmark_with_happy.sh` — Run hap.py benchmarking (hap.py via Apptainer).
- `calculate_mendelian_violation.sh` — Run RTG-tools Mendelian violation analysis for trios.
- `subset_vcf.sh` — Subset VCFs by variant type or genomic regions (uses bcftools).
- `generate_ped.py` — Generate a PED file from metadata TSV for a family.

Usage (quick examples)
----------------------

1) Benchmarking with hap.py

   bash benchmark_with_happy.sh --truth truth.vcf.gz --query query.vcf.gz \
       --reference ref.fa --output-prefix outputs/myrun

2) Mendelian violations (RTG-tools)

   bash calculate_mendelian_violation.sh --vcf joint.vcf.gz --child CHILD \
       --father FATHER --mother MOTHER --outdir results

3) Subset VCF

   bash subset_vcf.sh --input input.vcf.gz --output snps.vcf.gz --type snps

4) Generate PED file

   python3 generate_ped.py metadata.tsv 1 trio.ped
