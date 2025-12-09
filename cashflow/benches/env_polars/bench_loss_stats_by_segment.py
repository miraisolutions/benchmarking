from pathlib import Path

import polars as pl
import pyperf

DTYPES_CASHFLOW = {
    "segment_id": pl.Int32,
    "cashflow_type_id": pl.Int8,
    "scenario_id": pl.Int64,
    "event_date": pl.Date,
    "amount": pl.Float64,
}


def loss_stats_by_segment(cashflow: pl.DataFrame) -> pl.DataFrame:
    """
    Compute total loss statistics (mean, max, min) by segment.
    """
    return (
        cashflow.filter(pl.col("cashflow_type_id") == 1)
        .group_by(["scenario_id", "segment_id"])
        .agg(pl.sum("amount").alias("loss"))
        .group_by("segment_id")
        .agg(
            pl.mean("loss").alias("mean_loss"),
            pl.max("loss").alias("max_loss"),
            pl.min("loss").alias("min_loss"),
        )
    )


def main():
    """
    Benchmark the calculation of loss statistics by segment.
    Reading the relevant cash flow data from CSV files is excluded from the benchmark.
    """
    runner = pyperf.Runner(values=1, processes=10)
    script_dir = Path(__file__).parent
    benchmarks_root = script_dir.parent.parent
    cashflow = pl.read_csv(
        benchmarks_root / "data" / "out" / "cashflow.csv",
        schema_overrides=DTYPES_CASHFLOW,
    )
    runner.bench_func(
        "loss_stats_by_segment",
        loss_stats_by_segment,
        cashflow,
    )


if __name__ == "__main__":
    main()
