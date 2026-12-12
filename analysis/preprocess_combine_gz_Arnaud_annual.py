
import pandas as pd
from pathlib import Path
import config
from config import month_range
import argparse


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument(
        "--input-dir",
        default="output"
    )

    parser.add_argument(
        "--output-dir",
        default="output/patients_by_year"
    )

    parser.add_argument(
        "--chunksize",
        type=int,
        default=50000
    )

    args = parser.parse_args()

    input_dir = Path(args.input_dir)
    output_dir = Path(args.output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    start_dates = month_range(config.start, config.end)

    written_periods = set()

    for d in start_dates:

        input_file = input_dir / f"dataset_patients_{d}.csv.gz"

        if not input_file.exists():
            print(f"Missing: {input_file}")
            continue

        date = pd.Timestamp(d)

        # February–January analytical year
        period_year = (
            date.year if date.month >= 2
            else date.year - 1
        )

        period = f"{period_year}_{period_year + 1}"

        output_file = (
            output_dir / f"patients_{period}.csv"
        )

        print(f"\nProcessing {input_file.name} -> {period}")

        reader = pd.read_csv(
            input_file,
            compression="gzip", #gzip
            chunksize=args.chunksize,
            low_memory=False
        )

        for chunk in reader:

            first_chunk = period not in written_periods

            chunk.to_csv(
                output_file,
                mode="wt" if first_chunk else "at",
                index=False,
                header=first_chunk #,
                #compression="none" #gzip
            )

            written_periods.add(period)

            del chunk

        print(f"Completed: {period}")

    print("\nAll processing completed!")


if __name__ == "__main__":
    main()
