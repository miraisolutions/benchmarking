"""
Generate a cash flow dataset modeled as described in cashflow/data/README.md#cash-flow-dataset-details.
"""

import argparse
import logging
import math
from collections.abc import Iterator, Sequence
from pathlib import Path

import numpy as np
import pandas as pd

logger = logging.getLogger(__name__)

DATA_DIR = Path(__file__).parent

# Fraction of sampled (LE, region, LoB) combinations defining the generated segments
SEGMENT_COMBINATIONS_FRACTION = 0.1

# Fraction of sampled segments for each scenario in the generated cash flow data
LOSS_SEGMENTS_FRACTION = 1 / 3  # cashflow_type_id = 1
PREMIUM_SEGMENTS_FRACTION = 1 / 3  # cashflow_type_id = 0
EXPENSE_SEGMENTS_FRACTION = 1 / 3  # cashflow_type_id = 2

# Fraction of generated (segment, scenario) cash flow combinations having aggregate losses (even_date = None)
LOSS_AGGREGATE_FRACTION = 1 / 6

# Average number of events generated for non-aggregate (segment, scenario) cash flow loss combinations
LOSS_AVERAGE_N_EVENTS = 10


def data_stats(data: pd.DataFrame) -> str:
    return f"{len(data):,} rows ({data_memory_size(data)}) with columns {list(data.columns)}"


def data_memory_size(data: pd.DataFrame) -> str:
    return format_size(sum(data.memory_usage(deep=True)))


def format_size(n_bytes: int) -> str:
    magnitude = min(max(math.floor(math.log10(n_bytes) / 3), 0), 3)
    units = {0: "B", 1: "KB", 2: "MB", 3: "GB"}
    return f"{n_bytes / 10 ** (3 * magnitude):,} {units[magnitude]}"


def generate_region_data() -> pd.DataFrame:
    logger.info("Generating Region data...")
    regions = [
        "Australia",
        "Austria",
        "Belgium",
        "Canada",
        "Denmark",
        "Finland",
        "France",
        "Germany",
        "Greece",
        "Iceland",
        "Ireland",
        "Italy",
        "Japan",
        "Luxembourg",
        "Netherlands",
        "New Zealand",
        "Norway",
        "Portugal",
        "Spain",
        "Sweden",
        "Switzerland",
        "United Kingdom",
        "United States",
    ]
    region_data = pd.DataFrame({"region_id": np.arange(1, len(regions) + 1, dtype=np.int16), "name": regions})
    logger.info(f"Generated Region data: {data_stats(region_data)}")
    return region_data


def generate_lob_data() -> pd.DataFrame:
    logger.info("Generating Line of Business data...")
    lob_data = pd.DataFrame(
        [
            ("life", True),
            ("health", True),
            ("property", True),
            ("motor", True),
            ("travel", False),
            ("marine", True),
            ("cyber", False),
            ("crop", True),
            ("flood", True),
            ("storm", True),
            ("earthquake", True),
        ],
        columns=["name", "region_subdivision"],
    )
    lob_data.insert(0, "lob_id", np.arange(1, len(lob_data) + 1, dtype=np.int8))
    logger.info(f"Generated Line of Business data: {data_stats(lob_data)}")
    return lob_data


def generate_legal_entity_data(n_legal_entities: int) -> pd.DataFrame:
    logger.info("Generating Legal Entity data...")
    num_rows = n_legal_entities
    legal_entity_ids = np.arange(1, num_rows + 1, dtype=np.int32)
    names = [f"Entity {i}" for i in range(1, num_rows + 1)]
    legal_entity_data = pd.DataFrame({"legal_entity_id": legal_entity_ids, "name": names})
    logger.info(f"Generated Legal Entity data: {data_stats(legal_entity_data)}")
    return legal_entity_data


def generate_segment_data(
    legal_entity_data: pd.DataFrame, lob_data: pd.DataFrame, region_data: pd.DataFrame, rng: np.random.Generator
) -> pd.DataFrame:
    logger.info("Generating Segment data...")
    # NOTE: We sample before removing duplicates for LoBs w/o region_subdivision to get uniform LoB sampling
    segment_data = (
        pd.DataFrame(
            index=pd.MultiIndex.from_product(
                [
                    legal_entity_data["legal_entity_id"],
                    lob_data["lob_id"],
                    region_data["region_id"],
                ],
            )
        )
        .sample(frac=SEGMENT_COMBINATIONS_FRACTION, replace=False, random_state=rng)
        .reset_index()
    )

    # Set region to None whenever region_subdivision is False and drop duplicates
    segment_data["region_id"] = np.where(
        lob_data.set_index("lob_id")["region_subdivision"][segment_data["lob_id"]],
        segment_data["region_id"],
        None,
    )
    segment_data.drop_duplicates(subset=["legal_entity_id", "lob_id", "region_id"], inplace=True)
    segment_data.insert(loc=0, column="segment_id", value=np.arange(1, len(segment_data) + 1, dtype=np.int32))
    logger.info(f"Generated Segment data: {data_stats(segment_data)}")
    return segment_data


def get_scenario_batch_size(
    cashflow_batch_size: int,
    n_segments: int,
    segments_fraction: float,
    n_events: int = 1,
    aggregate_event_fraction: float = 0.0,
) -> int:
    if aggregate_event_fraction > 0.0:
        n_events = n_events * (1.0 - aggregate_event_fraction) + aggregate_event_fraction
    rows_per_scenario = n_segments * segments_fraction * n_events
    return math.ceil(cashflow_batch_size / rows_per_scenario)


def batched_scenario_ids(n_scenarios: int, batch_size: int) -> Iterator[Sequence[int]]:
    end = 0
    while end <= n_scenarios:
        start = end + 1
        end = start + batch_size
        yield range(start, min(end, n_scenarios) + 1)


def sample_scenario_segment_combinations(
    segment_ids: pd.Series, scenario_ids: Sequence[int], rng: np.random.Generator, segments_fraction: float
) -> pd.DataFrame:
    return (
        pd.DataFrame(
            index=pd.MultiIndex.from_product(
                [scenario_ids, segment_ids],
                names=["scenario_id", "segment_id"],
            )
        )
        .reset_index()
        .groupby("scenario_id")
        .sample(frac=segments_fraction, replace=False, random_state=rng)
    )


def generate_cashflow_data(
    segment_ids: pd.Series, n_scenarios: int, batch_size: int, rng: np.random.Generator
) -> Iterator[pd.DataFrame]:
    logger.info("Generating Cash Flow data...")
    # We generate and yield data for individual cashflow_type_id's to avoid keeping/combining them all in memory
    # Additionally, we yield cash flow data for batches of scenarios leading (approximately) to at most
    # cashflow_batch_size rows, where each batch can fit in memory
    # We spawn separate independent generators, so we can split the simulated scenarios into reproducible batches,
    # where the result does not depend on the batch size
    rng_combinations, rng_aggregate, rng_events, rng_dates, rng_amounts = rng.spawn(5)

    logger.info("Generating Cash Flow Loss data...")
    # Simulate losses (cashflow_type_id=1): Random number of event dates and amounts
    scenario_batch_size = get_scenario_batch_size(
        batch_size, len(segment_ids), LOSS_SEGMENTS_FRACTION, LOSS_AVERAGE_N_EVENTS, LOSS_AGGREGATE_FRACTION
    )
    for scenario_ids in batched_scenario_ids(n_scenarios, scenario_batch_size):
        logger.info(f"Generate Cash Flow Loss data for scenarios [{min(scenario_ids):,}, {max(scenario_ids):,}]...")
        # Random subset of all combinations
        cashflow_data = sample_scenario_segment_combinations(
            segment_ids, scenario_ids, rng=rng_combinations, segments_fraction=LOSS_SEGMENTS_FRACTION
        )
        # Define which combinations have an aggregate event (event_date=None)
        cashflow_data["is_aggregate"] = rng_aggregate.choice(
            [True, False],
            len(cashflow_data),
            p=[LOSS_AGGREGATE_FRACTION, 1.0 - LOSS_AGGREGATE_FRACTION],
        )
        # Random number of events for each non-aggregate combination (Poisson-distributed)
        n_events = np.where(
            cashflow_data["is_aggregate"],
            1,
            rng_events.poisson(LOSS_AVERAGE_N_EVENTS, len(cashflow_data)),
        )
        # Repeat the same (scenario, segment) row n_events times
        cashflow_data = cashflow_data.loc[cashflow_data.index.repeat(n_events)]
        cashflow_data["cashflow_type_id"] = np.int8(1)
        # Sample event_date (null if is_aggregate) and amount
        cashflow_data["event_date"] = np.where(
            cashflow_data["is_aggregate"],
            None,
            np.datetime64("2024-01-01") - np.timedelta64(1, "D") * rng_dates.integers(1, 100, size=len(cashflow_data)),
        )
        cashflow_data["amount"] = -rng_amounts.uniform(1000, 10000, len(cashflow_data))
        del cashflow_data["is_aggregate"]
        logger.info(f"Generated Cash Flow Loss data: {data_stats(cashflow_data)}")
        yield cashflow_data

    logger.info("Generating Cash Flow Premium data...")
    # Simulate premiums (cashflow_type_id=0): Random amounts for a random subset of all combinations
    scenario_batch_size = get_scenario_batch_size(batch_size, len(segment_ids), PREMIUM_SEGMENTS_FRACTION)
    for scenario_ids in batched_scenario_ids(n_scenarios, scenario_batch_size):
        logger.info(f"Generate Cash Flow Premium data for scenarios [{min(scenario_ids):,}, {max(scenario_ids):,}]...")
        cashflow_data = sample_scenario_segment_combinations(
            segment_ids, scenario_ids, rng=rng_combinations, segments_fraction=PREMIUM_SEGMENTS_FRACTION
        )
        cashflow_data["cashflow_type_id"] = np.int8(0)
        cashflow_data["event_date"] = np.datetime64(None)
        cashflow_data["amount"] = rng_amounts.uniform(100, 1000, size=len(cashflow_data))
        logger.info(f"Generated Cash Premium Loss data: {data_stats(cashflow_data)}")
        yield cashflow_data

    logger.info("Generating Cash Flow Expense data...")
    # Simulate expenses (cashflow_type_id=2): Random amounts for a random subset of all combinations
    scenario_batch_size = get_scenario_batch_size(batch_size, len(segment_ids), PREMIUM_SEGMENTS_FRACTION)
    for scenario_ids in batched_scenario_ids(n_scenarios, scenario_batch_size):
        logger.info(f"Generate Cash Flow Expense data for scenarios [{min(scenario_ids):,}, {max(scenario_ids):,}]...")
        cashflow_data = sample_scenario_segment_combinations(
            segment_ids, scenario_ids, rng=rng_combinations, segments_fraction=EXPENSE_SEGMENTS_FRACTION
        )
        cashflow_data["cashflow_type_id"] = np.int8(2)
        cashflow_data["event_date"] = np.datetime64(None)
        cashflow_data["amount"] = -rng_amounts.uniform(10000, 100000, size=len(cashflow_data))
        logger.info(f"Generated Cash Premium Expense data: {data_stats(cashflow_data)}")
        yield cashflow_data


def to_csv(df: pd.DataFrame, filename: str | Path, append: bool = False):
    logger.info(f"Writing to {filename}...")
    df.to_csv(filename, index=False, mode="a" if append else "w", header=not append)
    logger.info(f"Writing to {filename} completed")


def main(*, n_scenarios: int, n_entities: int, batch_size: int, seed: int, out_dir: Path):
    rng = np.random.default_rng(seed)
    out_dir.mkdir(parents=True, exist_ok=True)

    lob_data = generate_lob_data()
    to_csv(lob_data, out_dir / "lob.csv")
    region_data = generate_region_data()
    to_csv(region_data, out_dir / "region.csv")
    legal_entity_data = generate_legal_entity_data(n_entities)
    to_csv(legal_entity_data, out_dir / "legal_entity.csv")
    segment_data = generate_segment_data(legal_entity_data, lob_data, region_data, rng)
    to_csv(segment_data, out_dir / "segment.csv")
    # For large numbers of (scenario, segment) combinations, we cannot generate and keep all cash flow data in memory
    # We delegate to the generate_cashflow_data generator function the logic for yielding data incrementally.
    for i, cashflow_data in enumerate(generate_cashflow_data(segment_data["segment_id"], n_scenarios, batch_size, rng)):
        to_csv(cashflow_data, out_dir / "cashflow.csv", append=i > 0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="Generate a cash flow dataset for benchmarking.",
        formatter_class=argparse.ArgumentDefaultsHelpFormatter,
    )
    parser.add_argument("--n-scenarios", type=int, default=1000, help="Number of scenarios")
    parser.add_argument("--n-entities", type=int, default=10, help="Number of legal entities")
    parser.add_argument("--seed", type=int, default=12956, help="Seed for random number generation")
    batch_size_help = (
        "Approximate max number of cash flow rows to generate and write in one go (which should fit in memory)"
    )
    parser.add_argument("--batch-size", type=int, default=10_000_000, help=batch_size_help)
    parser.add_argument("--out-dir", type=Path, default="out", help="Destination folder for the generated data")
    parser.add_argument(
        "--log-level",
        type=str,
        default="INFO",
        choices=["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"],
        help="Log level",
    )
    args = parser.parse_args()
    logging.basicConfig(
        format="%(asctime)s [%(levelname)s] (%(filename)s) %(message)s",
        datefmt="%Y-%m-%d %H:%M:%S",
        level=args.log_level,
    )
    out_dir = DATA_DIR / args.out_dir
    main(
        n_scenarios=args.n_scenarios,
        n_entities=args.n_entities,
        batch_size=args.batch_size,
        seed=args.seed,
        out_dir=out_dir,
    )
