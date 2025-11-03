#!/bin/bash
set -euo pipefail

# ==============================================================================
# calculate_mendelian_violation.sh
# ==============================================================================
# @author: Mohamed Abuelanin <mabuelanin@gmail.com>
# @affiliation: Megan Dennis Lab, Genome Center, University of California, Davis
# ==============================================================================
# Calculate Mendelian inheritance violations in trio VCF files using RTG-tools
#
# Usage:
#   bash calculate_mendelian_violation.sh \
#     --vcf input.vcf.gz \
#     --child CHILD_ID \
#     --father FATHER_ID \
#     --mother MOTHER_ID \
#     --outdir output_directory \
#     [--ref reference.fasta] \
#     [--sdf reference.sdf] \
#     [--container /path/to/rtg-tools.sif] \
#     [--ped trio.ped] \
#     [--family-id FAM_ID] \
#     [--sex 1|2]
#
# Required arguments:
#   --vcf          Input VCF file (joint-called trio, bgzipped and indexed)
#   --child        Child sample ID (as it appears in VCF)
#   --father       Father sample ID
#   --mother       Mother sample ID
#   --outdir       Output directory
#
# Optional arguments:
#   --ref          Reference FASTA file (for SDF formatting if --sdf not provided)
#   --sdf          Pre-existing reference SDF directory
#                  (default: /chm13v2.0/chm13v2.0.sdf)
#   --container    Path to RTG-tools SIF container
#                  (default: rtg-tools.sif)
#   --ped          Existing PED file (if not provided, will be auto-generated)
#   --family-id    Family ID for PED file (default: 1)
#   --sex          Child sex: 1=male, 2=female, 0=unknown (default: 0)
#
# Output files:
#   <outdir>/<child>_mendelian_violations.vcf.gz     - Annotated VCF with MI tags
#   <outdir>/<child>_mendelian_violations.vcf.gz.tbi - VCF index
#   <outdir>/<child>_mendelian_summary.txt           - Summary statistics
#   <outdir>/reference.sdf/                          - Formatted reference (if created)
#   <outdir>/trio.ped                                - PED file (if created)
#
# ==============================================================================

# Default values
FAMILY_ID="1"
CHILD_SEX="0"
PED_FILE=""
RTG_CONTAINER="rtg-tools.sif"
SDF_DIR="chm13v2.0/chm13v2.0.sdf"
REFERENCE_FASTA=""

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --vcf)
            INPUT_VCF="$2"
            shift 2
            ;;
        --ref)
            REFERENCE_FASTA="$2"
            shift 2
            ;;
        --sdf)
            SDF_DIR="$2"
            shift 2
            ;;
        --child)
            CHILD_ID="$2"
            shift 2
            ;;
        --father)
            FATHER_ID="$2"
            shift 2
            ;;
        --mother)
            MOTHER_ID="$2"
            shift 2
            ;;
        --outdir)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --container)
            RTG_CONTAINER="$2"
            shift 2
            ;;
        --ped)
            PED_FILE="$2"
            shift 2
            ;;
        --family-id)
            FAMILY_ID="$2"
            shift 2
            ;;
        --sex)
            CHILD_SEX="$2"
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
# Validate required arguments
# ==============================================================================

MISSING_ARGS=()

[[ -z "${INPUT_VCF:-}" ]] && MISSING_ARGS+=("--vcf")
[[ -z "${CHILD_ID:-}" ]] && MISSING_ARGS+=("--child")
[[ -z "${FATHER_ID:-}" ]] && MISSING_ARGS+=("--father")
[[ -z "${MOTHER_ID:-}" ]] && MISSING_ARGS+=("--mother")
[[ -z "${OUTPUT_DIR:-}" ]] && MISSING_ARGS+=("--outdir")

if [[ ${#MISSING_ARGS[@]} -gt 0 ]]; then
    echo "Error: Missing required arguments: ${MISSING_ARGS[*]}"
    echo "Use --help for usage information"
    exit 1
fi

# Validate file existence
[[ ! -f "$INPUT_VCF" ]] && { echo "Error: VCF file not found: $INPUT_VCF"; exit 1; }
[[ ! -f "$RTG_CONTAINER" ]] && { echo "Error: RTG container not found: $RTG_CONTAINER"; exit 1; }

# Check if we need to format reference
if [[ ! -d "$SDF_DIR" ]]; then
    # SDF doesn't exist, need reference FASTA to create it
    if [[ -z "$REFERENCE_FASTA" ]]; then
        echo "Error: SDF directory not found ($SDF_DIR) and no --ref provided to create it"
        exit 1
    fi
    if [[ ! -f "$REFERENCE_FASTA" ]]; then
        echo "Error: Reference FASTA not found: $REFERENCE_FASTA"
        exit 1
    fi
fi

if [[ -n "$PED_FILE" ]] && [[ ! -f "$PED_FILE" ]]; then
    echo "Error: PED file not found: $PED_FILE"
    exit 1
fi

# Validate child sex value
if [[ ! "$CHILD_SEX" =~ ^[012]$ ]]; then
    echo "Error: Invalid sex value: $CHILD_SEX (must be 0, 1, or 2)"
    exit 1
fi

# ==============================================================================
# Setup
# ==============================================================================

echo "=========================================="
echo "Mendelian Violation Analysis"
echo "=========================================="
echo "Input VCF:    $INPUT_VCF"
echo "SDF:          $SDF_DIR"
if [[ -n "$REFERENCE_FASTA" ]]; then
    echo "Reference:    $REFERENCE_FASTA"
fi
echo "Child:        $CHILD_ID (sex=$CHILD_SEX)"
echo "Father:       $FATHER_ID"
echo "Mother:       $MOTHER_ID"
echo "Family ID:    $FAMILY_ID"
echo "Output:       $OUTPUT_DIR"
echo "Container:    $RTG_CONTAINER"
echo "=========================================="

# Create output directory
mkdir -p "$OUTPUT_DIR"

# Get absolute paths for container binding
INPUT_VCF_ABS=$(realpath "$INPUT_VCF")
INPUT_VCF_DIR=$(dirname "$INPUT_VCF_ABS")
INPUT_VCF_BASENAME=$(basename "$INPUT_VCF_ABS")

OUTPUT_DIR_ABS=$(realpath "$OUTPUT_DIR")

# ==============================================================================
# Step 1: Handle reference SDF (use existing or create new)
# ==============================================================================

if [[ -d "$SDF_DIR" ]]; then
    echo ""
    echo "[1/3] Using existing SDF: $SDF_DIR"
    SDF_DIR_ABS=$(realpath "$SDF_DIR")
else
    echo ""
    echo "[1/3] Creating new SDF from reference FASTA..."

    REFERENCE_FASTA_ABS=$(realpath "$REFERENCE_FASTA")
    REFERENCE_DIR=$(dirname "$REFERENCE_FASTA_ABS")
    REFERENCE_BASENAME=$(basename "$REFERENCE_FASTA_ABS")

    # Create SDF in output directory
    SDF_DIR="$OUTPUT_DIR_ABS/reference.sdf"
    rm -rf "$SDF_DIR"

    apptainer exec --cleanenv \
        --bind "$REFERENCE_DIR":/reference \
        --bind "$OUTPUT_DIR_ABS":/output \
        "$RTG_CONTAINER" \
        rtg format \
        -o /output/reference.sdf \
        "/reference/$REFERENCE_BASENAME"

    echo "Reference SDF created: $SDF_DIR"
    SDF_DIR_ABS="$SDF_DIR"
fi

# Get SDF directory for container binding
SDF_PARENT_DIR=$(dirname "$SDF_DIR_ABS")
SDF_BASENAME=$(basename "$SDF_DIR_ABS")

# ==============================================================================
# Step 2: Create or validate PED file
# ==============================================================================

if [[ -n "$PED_FILE" ]]; then
    # Use provided PED file
    PED_FILE_ABS=$(realpath "$PED_FILE")
    PED_DIR=$(dirname "$PED_FILE_ABS")
    PED_BASENAME=$(basename "$PED_FILE_ABS")

    echo ""
    echo "[2/3] Using provided PED file: $PED_FILE"
else
    # Create PED file
    PED_FILE_ABS="$OUTPUT_DIR_ABS/trio.ped"
    PED_DIR="$OUTPUT_DIR_ABS"
    PED_BASENAME="trio.ped"

    echo ""
    echo "[2/3] Creating PED file: $PED_FILE_ABS"

    cat > "$PED_FILE_ABS" <<EOF
#PED format pedigree
#
#fam-id/ind-id/pat-id/mat-id: 0=unknown
#sex: 1=male; 2=female; 0=unknown
#phenotype: -9=missing, 0=missing; 1=unaffected; 2=affected
#
#fam-id ind-id pat-id mat-id sex phen
$FAMILY_ID $CHILD_ID $FATHER_ID $MOTHER_ID $CHILD_SEX 0
$FAMILY_ID $FATHER_ID 0 0 1 0
$FAMILY_ID $MOTHER_ID 0 0 2 0
EOF

    echo "PED file created with trio:"
    cat "$PED_FILE_ABS" | grep -v "^#"
fi

# ==============================================================================
# Step 3: Run Mendelian violation analysis
# ==============================================================================

OUTPUT_VCF="$OUTPUT_DIR_ABS/${CHILD_ID}_mendelian_violations.vcf.gz"
OUTPUT_SUMMARY="$OUTPUT_DIR_ABS/${CHILD_ID}_mendelian_summary.txt"

echo ""
echo "[3/3] Running Mendelian violation analysis..."
echo "Output VCF: $OUTPUT_VCF"
echo "Summary:    $OUTPUT_SUMMARY"

apptainer exec --cleanenv \
    --bind "$INPUT_VCF_DIR":/input \
    --bind "$SDF_PARENT_DIR":/sdf_parent \
    --bind "$PED_DIR":/ped \
    --bind "$OUTPUT_DIR_ABS":/output \
    "$RTG_CONTAINER" \
    rtg mendelian \
    -i "/input/$INPUT_VCF_BASENAME" \
    -o "/output/${CHILD_ID}_mendelian_violations.vcf.gz" \
    --pedigree="/ped/$PED_BASENAME" \
    -t "/sdf_parent/$SDF_BASENAME" \
| tee "$OUTPUT_SUMMARY"

# ==============================================================================
# Summary
# ==============================================================================

echo ""
echo "=========================================="
echo "Analysis Complete!"
echo "=========================================="
echo "Output files:"
echo "  - Annotated VCF: $OUTPUT_VCF"
echo "  - VCF index:     ${OUTPUT_VCF}.tbi"
echo "  - Summary:       $OUTPUT_SUMMARY"
echo "  - SDF reference: $SDF_DIR_ABS"
echo "  - PED file:      $PED_FILE_ABS"
echo ""

# Extract key statistics if summary exists
if [[ -f "$OUTPUT_SUMMARY" ]]; then
    echo "Key statistics:"
    grep -E "(Passed Filters|Mendelian Violations|Consistent)" "$OUTPUT_SUMMARY" || true
    echo ""
fi

echo "Done!"
