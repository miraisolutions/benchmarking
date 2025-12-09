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

DTYPES_SEGMENT = {
    "segment_id": pl.Int32,
    "legal_entity_id": pl.Int32,
    "lob_id": pl.Int8,
    "region_id": pl.Int16,
}

DTYPES_LEGAL_ENTITY = {
    "legal_entity_id": pl.Int32,
    "name": pl.String,
}


def loss_stats_by_legal_entity(
    cashflow: pl.DataFrame, segment: pl.DataFrame, legal_entity: pl.DataFrame
) -> pl.DataFrame:
    """
    Compute total loss statistics (mean, max, min) by legal entity.
    """

    return (
        cashflow.filter(pl.col("cashflow_type_id") == 1)
        .join(segment.select(["segment_id", "legal_entity_id"]), on="segment_id", how="left")
        .group_by(["scenario_id", "legal_entity_id"])
        .agg(pl.sum("amount").alias("loss"))
        .group_by("legal_entity_id")
        .agg(
            pl.mean("loss").alias("mean_loss"),
            pl.max("loss").alias("max_loss"),
            pl.min("loss").alias("min_loss"),
        )
        .join(legal_entity.select(["legal_entity_id", "name"]), on="legal_entity_id", how="left")
    )


def main():
    """
    Benchmark the calculation of loss statistics by legal entity.
    Reading the relevant cash flow data from CSV files is excluded from the benchmark.
    """
    runner = pyperf.Runner(values=1, processes=10)
    script_dir = Path(__file__).parent
    benchmarks_root = script_dir.parent.parent
    cashflow = pl.read_csv(
        benchmarks_root / "data" / "out" / "cashflow.csv",
        schema_overrides=DTYPES_CASHFLOW,
    )
    segment = pl.read_csv(
        benchmarks_root / "data" / "out" / "segment.csv",
        schema_overrides=DTYPES_SEGMENT,
    )
    legal_entity = pl.read_csv(
        benchmarks_root / "data" / "out" / "legal_entity.csv",
        schema_overrides=DTYPES_LEGAL_ENTITY,
    )

    runner.bench_func(
        "loss_stats_by_legal_entity",
        loss_stats_by_legal_entity,
        cashflow,
        segment,
        legal_entity,
    )


if __name__ == "__main__":
    main()
