from pathlib import Path

import pandas as pd
import pyperf

DTYPE_CASHFLOW = {
    "segment_id": "Int32",
    "cashflow_type_id": "Int8",
    "scenario_id": "Int64",
    "amount": "Float64",
}
DTYPE_SEGMENT = {
    "segment_id": "Int32",
    "legal_entity_id": "Int32",
    "lob_id": "Int8",
    "region_id": "Int16",
}
DTYPE_LEGAL_ENTITY = {
    "legal_entity_id": "Int32",
    "name": "string",
}


def loss_stats_by_legal_entity(
    cashflow: pd.DataFrame, segment: pd.DataFrame, legal_entity: pd.DataFrame
) -> pd.DataFrame:
    """
    Compute total loss statistics (mean, max, min) by legal entity.
    """

    return (
        cashflow[cashflow.cashflow_type_id == 1]
        .merge(segment[["segment_id", "legal_entity_id"]], on="segment_id", how="left")
        .groupby(["scenario_id", "legal_entity_id"], as_index=False)
        .agg(loss=("amount", "sum"))
        .groupby("legal_entity_id", as_index=False)
        .agg(
            mean_loss=("loss", "mean"),
            max_loss=("loss", "max"),
            min_loss=("loss", "min"),
        )
        .merge(legal_entity[["legal_entity_id", "name"]], on="legal_entity_id", how="left")
    )


def main():
    """
    Benchmark the calculation of loss statistics by legal entity.
    Reading the relevant cash flow data from CSV files is excluded from the benchmark.
    """
    runner = pyperf.Runner(values=1, processes=10)
    script_dir = Path(__file__).parent
    benchmarks_root = script_dir.parent.parent
    cashflow = pd.read_csv(
        benchmarks_root / "data" / "out" / "cashflow.csv",
        dtype=DTYPE_CASHFLOW,
        parse_dates=["event_date"],
    )
    segment = pd.read_csv(
        benchmarks_root / "data" / "out" / "segment.csv",
        dtype=DTYPE_SEGMENT,
    )
    legal_entity = pd.read_csv(
        benchmarks_root / "data" / "out" / "legal_entity.csv",
        dtype=DTYPE_LEGAL_ENTITY,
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
