#!/bin/bash
set -euo pipefail

# ==============================================================================
# benchmark_with_happy.sh
# ==============================================================================
# @author: Mohamed Abuelanin <mabuelanin@gmail.com>
# @affiliation: Megan Dennis Lab, Genome Center, University of California, Davis
# ==============================================================================
# Benchmark variant calling accuracy using hap.py (comparison against truth set)
#
# Usage:
#   bash benchmark_with_happy.sh \
#     --truth truth.vcf.gz \
#     --query query.vcf.gz \
#     --reference ref.fa \
#     --output-prefix output_prefix \
#     [--bed confident_regions.bed] \
#     [--regions chr20] \
#     [--pass-only] \
#     [--engine vcfeval|xcmp] \
#     [--container happy.sif]
#
# Arguments:
#   --truth FILE          Truth VCF (e.g., GIAB benchmark VCF)
#   --query FILE          Query VCF to evaluate
#   --reference FILE      Reference FASTA file
#   --output-prefix STR   Output prefix (creates prefix.summary.csv, etc.)
#   --bed FILE            BED file of confident regions (optional)
#   --regions STR         Comma-separated list of regions (e.g., chr20,chr21)
#   --pass-only           Only evaluate PASS variants (optional)
#   --engine STR          Comparison engine: vcfeval or xcmp (default: vcfeval)
#   --container FILE      Path to happy.sif container (optional)
#
# Examples:
#   # Basic benchmarking
#   bash benchmark_with_happy.sh \
#     --truth GIAB_HG002_truth.vcf.gz \
#     --query my_calls.vcf.gz \
#     --reference chm13v2.0.fa \
#     --output-prefix HG002_evaluation
#
#   # With confident regions and specific chromosome
#   bash benchmark_with_happy.sh \
#     --truth GIAB_HG002_truth.vcf.gz \
#     --query my_calls.vcf.gz \
#     --reference chm13v2.0.fa \
#     --output-prefix HG002_chr20 \
#     --bed confident_regions.bed \
#     --regions chr20 \
#     --pass-only
#
# ==============================================================================

# Default values
HAPPY_CONTAINER="happy.sif"
ENGINE="vcfeval"
BED_FILE=""
REGIONS=""
PASS_ONLY=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --truth)
            TRUTH_VCF="$2"
            shift 2
            ;;
        --query)
            QUERY_VCF="$2"
            shift 2
            ;;
        --reference)
            REF_FASTA="$2"
            shift 2
            ;;
        --output-prefix)
            OUTPUT_PREFIX="$2"
            shift 2
            ;;
        --bed)
            BED_FILE="$2"
            shift 2
            ;;
        --regions)
            REGIONS="$2"
            shift 2
            ;;
        --pass-only)
            PASS_ONLY=true
            shift
            ;;
        --engine)
            ENGINE="$2"
            shift 2
            ;;
        --container)
            HAPPY_CONTAINER="$2"
            shift 2
            ;;
        -h|--help)
            grep "^#" "$0" | grep -v "^#!/" | sed 's/^# //' | sed 's/^#//'
            exit 0
            ;;
        *)
            echo "Error: Unknown argument: $1"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# ==============================================================================
# Validate arguments
# ==============================================================================

MISSING_ARGS=()
[[ -z "${TRUTH_VCF:-}" ]] && MISSING_ARGS+=("--truth")
[[ -z "${QUERY_VCF:-}" ]] && MISSING_ARGS+=("--query")
[[ -z "${REF_FASTA:-}" ]] && MISSING_ARGS+=("--reference")
[[ -z "${OUTPUT_PREFIX:-}" ]] && MISSING_ARGS+=("--output-prefix")

if [[ ${#MISSING_ARGS[@]} -gt 0 ]]; then
    echo "Error: Missing required arguments: ${MISSING_ARGS[*]}"
    echo "Use --help for usage information"
    exit 1
fi

# Validate input files
[[ ! -f "$TRUTH_VCF" ]] && { echo "Error: Truth VCF not found: $TRUTH_VCF"; exit 1; }
[[ ! -f "$QUERY_VCF" ]] && { echo "Error: Query VCF not found: $QUERY_VCF"; exit 1; }
[[ ! -f "$REF_FASTA" ]] && { echo "Error: Reference FASTA not found: $REF_FASTA"; exit 1; }
[[ ! -f "$HAPPY_CONTAINER" ]] && { echo "Error: hap.py container not found: $HAPPY_CONTAINER"; exit 1; }

# Validate BED file if provided
if [[ -n "$BED_FILE" ]] && [[ ! -f "$BED_FILE" ]]; then
    echo "Error: BED file not found: $BED_FILE"
    exit 1
fi

# Validate engine
if [[ ! "$ENGINE" =~ ^(vcfeval|xcmp)$ ]]; then
    echo "Error: Invalid engine: $ENGINE (must be vcfeval or xcmp)"
    exit 1
fi

# Check if VCFs are indexed
[[ ! -f "${TRUTH_VCF}.tbi" ]] && [[ ! -f "${TRUTH_VCF}.csi" ]] && { echo "Error: Truth VCF is not indexed"; exit 1; }
[[ ! -f "${QUERY_VCF}.tbi" ]] && [[ ! -f "${QUERY_VCF}.csi" ]] && { echo "Error: Query VCF is not indexed"; exit 1; }

# ==============================================================================
# Run hap.py
# ==============================================================================

echo "=========================================="
echo "hap.py Variant Benchmarking"
echo "=========================================="
echo "Truth VCF:       $TRUTH_VCF"
echo "Query VCF:       $QUERY_VCF"
echo "Reference:       $REF_FASTA"
echo "Output prefix:   $OUTPUT_PREFIX"
[[ -n "$BED_FILE" ]] && echo "Confident regions: $BED_FILE"
[[ -n "$REGIONS" ]] && echo "Target regions:    $REGIONS"
[[ "$PASS_ONLY" == "true" ]] && echo "Filter:          PASS only"
echo "Engine:          $ENGINE"
echo "=========================================="
echo ""

# Create output directory
OUTPUT_DIR=$(dirname "$OUTPUT_PREFIX")
mkdir -p "$OUTPUT_DIR"

# Get absolute paths for binding
TRUTH_DIR=$(dirname "$(realpath "$TRUTH_VCF")")
QUERY_DIR=$(dirname "$(realpath "$QUERY_VCF")")
REF_DIR=$(dirname "$(realpath "$REF_FASTA")")
OUTPUT_DIR_ABS=$(realpath "$OUTPUT_DIR")

# Build hap.py command
HAPPY_CMD="/opt/hap.py/bin/hap.py"
HAPPY_CMD="$HAPPY_CMD /truth/$(basename "$TRUTH_VCF")"
HAPPY_CMD="$HAPPY_CMD /query/$(basename "$QUERY_VCF")"
HAPPY_CMD="$HAPPY_CMD -r /reference/$(basename "$REF_FASTA")"
HAPPY_CMD="$HAPPY_CMD -o /output/$(basename "$OUTPUT_PREFIX")"
HAPPY_CMD="$HAPPY_CMD --engine=$ENGINE"

# Add optional BED file
if [[ -n "$BED_FILE" ]]; then
    BED_DIR=$(dirname "$(realpath "$BED_FILE")")
    HAPPY_CMD="$HAPPY_CMD -f /bed/$(basename "$BED_FILE")"
fi

# Add optional regions
if [[ -n "$REGIONS" ]]; then
    HAPPY_CMD="$HAPPY_CMD -l $REGIONS"
fi

# Add PASS filter if requested
if [[ "$PASS_ONLY" == "true" ]]; then
    HAPPY_CMD="$HAPPY_CMD --pass-only"
fi

# Build bind mounts
BIND_MOUNTS=()
BIND_MOUNTS+=("$TRUTH_DIR:/truth")
BIND_MOUNTS+=("$QUERY_DIR:/query")
BIND_MOUNTS+=("$REF_DIR:/reference")
BIND_MOUNTS+=("$OUTPUT_DIR_ABS:/output")
[[ -n "$BED_FILE" ]] && BIND_MOUNTS+=("$BED_DIR:/bed")

# Convert array to bind string
BIND_STRING=""
for mount in "${BIND_MOUNTS[@]}"; do
    BIND_STRING="$BIND_STRING --bind $mount"
done

# Run hap.py via Apptainer
echo "Running hap.py..."
echo "Command: $HAPPY_CMD"
echo ""

apptainer exec --cleanenv \
    $BIND_STRING \
    "$HAPPY_CONTAINER" \
    $HAPPY_CMD

# ==============================================================================
# Summary
# ==============================================================================

echo ""
echo "=========================================="
echo "Benchmarking Complete"
echo "=========================================="
echo ""
echo "Output files:"
echo "  - Summary:       ${OUTPUT_PREFIX}.summary.csv"
echo "  - Extended:      ${OUTPUT_PREFIX}.extended.csv"
echo "  - ROC SNPs:      ${OUTPUT_PREFIX}.roc.Locations.INDEL.csv.gz"
echo "  - ROC INDELs:    ${OUTPUT_PREFIX}.roc.Locations.SNP.csv.gz"
echo "  - VCF (all):     ${OUTPUT_PREFIX}.vcf.gz"
echo ""

# Display key metrics if summary exists
if [[ -f "${OUTPUT_PREFIX}.summary.csv" ]]; then
    echo "Key Metrics (from summary.csv):"
    echo ""

    # Extract header and SNP/INDEL rows
    head -1 "${OUTPUT_PREFIX}.summary.csv"
    grep -E "^(SNP|INDEL)" "${OUTPUT_PREFIX}.summary.csv" || true
    echo ""
fi

echo "Done!"
