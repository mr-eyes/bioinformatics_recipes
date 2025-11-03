#!/bin/bash
set -euo pipefail

# ==============================================================================
# subset_vcf.sh
# ==============================================================================
# @author: Mohamed Abuelanin <mabuelanin@gmail.com>
# @affiliation: Megan Dennis Lab, Genome Center, University of California, Davis
# ==============================================================================
# Subset a VCF file by variant type and/or genomic regions
#
# Usage:
#   bash subset_vcf.sh \
#     --input input.vcf.gz \
#     --output output.vcf.gz \
#     [--bed regions.bed] \
#     [--type snps|indels|all] \
#     [--pass-only]
#
# Arguments:
#   --input FILE      Input VCF file (bgzipped and indexed)
#   --output FILE     Output VCF file (will be bgzipped and indexed)
#   --bed FILE        BED file for region filtering (optional)
#   --type TYPE       Variant type: snps, indels, or all (default: all)
#   --pass-only       Only include PASS variants (optional)
#
# Examples:
#   # Extract only SNPs
#   bash subset_vcf.sh --input input.vcf.gz --output snps.vcf.gz --type snps
#
#   # Extract indels in specific regions
#   bash subset_vcf.sh --input input.vcf.gz --output indels.vcf.gz \
#       --type indels --bed confident_regions.bed
#
#   # Extract all PASS variants in regions
#   bash subset_vcf.sh --input input.vcf.gz --output filtered.vcf.gz \
#       --bed regions.bed --pass-only
#
# ==============================================================================

# Default values
VAR_TYPE="all"
BED_FILE=""
PASS_ONLY=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --input)
            INPUT_VCF="$2"
            shift 2
            ;;
        --output)
            OUTPUT_VCF="$2"
            shift 2
            ;;
        --bed)
            BED_FILE="$2"
            shift 2
            ;;
        --type)
            VAR_TYPE="$2"
            shift 2
            ;;
        --pass-only)
            PASS_ONLY=true
            shift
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
[[ -z "${INPUT_VCF:-}" ]] && MISSING_ARGS+=("--input")
[[ -z "${OUTPUT_VCF:-}" ]] && MISSING_ARGS+=("--output")

if [[ ${#MISSING_ARGS[@]} -gt 0 ]]; then
    echo "Error: Missing required arguments: ${MISSING_ARGS[*]}"
    echo "Use --help for usage information"
    exit 1
fi

# Validate input file
[[ ! -f "$INPUT_VCF" ]] && { echo "Error: Input VCF not found: $INPUT_VCF"; exit 1; }
[[ ! -f "${INPUT_VCF}.tbi" ]] && [[ ! -f "${INPUT_VCF}.csi" ]] && { echo "Error: Input VCF is not indexed"; exit 1; }

# Validate BED file if provided
if [[ -n "$BED_FILE" ]] && [[ ! -f "$BED_FILE" ]]; then
    echo "Error: BED file not found: $BED_FILE"
    exit 1
fi

# Validate variant type
if [[ ! "$VAR_TYPE" =~ ^(snps|indels|all)$ ]]; then
    echo "Error: Invalid variant type: $VAR_TYPE (must be snps, indels, or all)"
    exit 1
fi

# ==============================================================================
# Subset VCF
# ==============================================================================

echo "=========================================="
echo "VCF Subsetting"
echo "=========================================="
echo "Input:       $INPUT_VCF"
echo "Output:      $OUTPUT_VCF"
echo "Variant type: $VAR_TYPE"
[[ -n "$BED_FILE" ]] && echo "Regions:     $BED_FILE"
[[ "$PASS_ONLY" == "true" ]] && echo "Filter:      PASS only"
echo "=========================================="
echo ""

# Create output directory
mkdir -p $(dirname "$OUTPUT_VCF")

# Build bcftools filter command
FILTER_CMD="bcftools view"

# Add region filter if BED file provided
if [[ -n "$BED_FILE" ]]; then
    FILTER_CMD="$FILTER_CMD -R $BED_FILE"
fi

# Add PASS filter if requested
if [[ "$PASS_ONLY" == "true" ]]; then
    FILTER_CMD="$FILTER_CMD -f PASS"
fi

# Add variant type filter
case "$VAR_TYPE" in
    snps)
        FILTER_CMD="$FILTER_CMD -v snps"
        ;;
    indels)
        FILTER_CMD="$FILTER_CMD -v indels"
        ;;
    all)
        # No additional filter
        ;;
esac

# Apply filters and compress
echo "Running: $FILTER_CMD $INPUT_VCF"
$FILTER_CMD "$INPUT_VCF" \
| bgzip -c > "$OUTPUT_VCF"

# Index output
echo "Indexing output..."
tabix -p vcf "$OUTPUT_VCF"

# ==============================================================================
# Summary
# ==============================================================================

# Count variants
INPUT_COUNT=$(bcftools view -H "$INPUT_VCF" | wc -l)
OUTPUT_COUNT=$(bcftools view -H "$OUTPUT_VCF" | wc -l)

echo ""
echo "=========================================="
echo "Subsetting Complete"
echo "=========================================="
echo "Input variants:  $INPUT_COUNT"
echo "Output variants: $OUTPUT_COUNT"
echo "Retained:        $(echo "scale=2; 100 * $OUTPUT_COUNT / $INPUT_COUNT" | bc)%"
echo ""
echo "Output files:"
echo "  - VCF:   $OUTPUT_VCF"
echo "  - Index: ${OUTPUT_VCF}.tbi"
echo ""
