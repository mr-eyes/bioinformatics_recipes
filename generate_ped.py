#!/usr/bin/env python3
"""
Generate PED file for a family from metadata.

PED format (tab-separated):
FamilyID  IndividualID  PaternalID  MaternalID  Sex  Phenotype

Sex: 1=male, 2=female, 0=unknown
Phenotype: 1=unaffected, 2=affected, 0=unknown

@author: Mohamed Abuelanin <mabuelanin@gmail.com>
@affiliation: Megan Dennis Lab, Genome Center, University of California, Davis
"""

import pandas as pd
import sys


def generate_ped(metadata_file, family_id, output_file):
    """
    Generate PED file for a specific family.

    Args:
        metadata_file: Path to metadata TSV
        family_id: Family ID to generate PED for
        output_file: Output PED file path
    """

    # Read metadata
    df = pd.read_csv(metadata_file, sep="\t")

    # Filter for this family
    family_df = df[df["family_id"] == family_id]

    if len(family_df) == 0:
        raise ValueError(f"Family {family_id} not found in metadata")

    # Build sample name mapping
    sample_names = {}
    for _, row in family_df.iterrows():
        sample_name = f"{row['sample_name']}_{row['role']}_{row['family_id']}"
        sample_names[row['role']] = sample_name

    # Get parent IDs
    father_id = sample_names.get('father', '0')
    mother_id = sample_names.get('mother', '0')

    # Build PED entries
    ped_lines = []

    for _, row in family_df.iterrows():
        sample_name = f"{row['sample_name']}_{row['role']}_{row['family_id']}"
        role = row['role']

        # Determine sex (1=male, 2=female, 0=unknown)
        if role == 'father' or 'son' in role.lower():
            sex = 1
        elif role == 'mother' or 'daughter' in role.lower():
            sex = 2
        else:
            sex = 0

        # Determine parents
        if role in ['father', 'mother']:
            # Parents have no parents listed
            paternal_id = '0'
            maternal_id = '0'
        else:
            # Children have parents
            paternal_id = father_id
            maternal_id = mother_id

        # Determine phenotype (proband is affected=2, others unaffected=1)
        if role == 'proband':
            phenotype = 2
        else:
            phenotype = 1

        ped_line = f"{family_id}\t{sample_name}\t{paternal_id}\t{maternal_id}\t{sex}\t{phenotype}"
        ped_lines.append(ped_line)

    # Write PED file
    with open(output_file, 'w') as f:
        f.write('\n'.join(ped_lines) + '\n')

    print(f"Generated PED file for family {family_id} -> {output_file}")
    print(f"  {len(ped_lines)} individuals")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        print("Usage: generate_ped.py <metadata.tsv> <family_id> <output.ped>")
        sys.exit(1)

    metadata_file = sys.argv[1]
    family_id = sys.argv[2]
    output_file = sys.argv[3]

    generate_ped(metadata_file, family_id, output_file)
