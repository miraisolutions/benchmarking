from pathlib import Path

import pandas as pd
import pyperf

DTYPE_CASHFLOW = {
    "segment_id": "Int32",
    "cashflow_type_id": "Int8",
    "scenario_id": "Int64",
    "amount": "Float64",
}


def loss_stats_by_segment(cashflow: pd.DataFrame) -> pd.DataFrame:
    """
    Compute total loss statistics (mean, max, min) by segment.
    """

    return (
        cashflow[cashflow.cashflow_type_id == 1]
        .groupby(["scenario_id", "segment_id"], as_index=False)
        .agg(loss=("amount", "sum"))
        .groupby("segment_id")
        .agg(
            mean_loss=("loss", "mean"),
            max_loss=("loss", "max"),
            min_loss=("loss", "min"),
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
    cashflow = pd.read_csv(
        benchmarks_root / "data" / "out" / "cashflow.csv",
        dtype=DTYPE_CASHFLOW,
        parse_dates=["event_date"],
    )
    runner.bench_func(
        "loss_stats_by_segment",
        loss_stats_by_segment,
        cashflow,
    )


if __name__ == "__main__":
    main()
