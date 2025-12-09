
# Cash flow benchmark

This directory defines example benchmarks for computing statistics on simulated cash flow data using alternative [pandas](https://pandas.pydata.org/) and [Polars](https://docs.pola.rs/) implementations.

As a quickstart, you can generate a small-size dataset and run the corresponding benchmarks as follows:

```sh
cashflow/data/gen.sh
./benchmark.sh -d cashflow
```

Below you can find details about the [data generation](#data-generation) and [benchmarks](#benchmarks).

## Data generation

The generation of the cash flow dataset can be controlled by a few command-line arguments. For details and default values, see

```bash
./data/gen.sh --help
```

A more realistic dataset in terms of size can be obtained by increasing the number of scenarios and legal entities, e.g.

```bash
cashflow/data/gen.sh --seed 12956 --n-scenarios 10000 --n-entities 100
```

### Cash flow dataset details

Files / Entities:

- `cashflow.csv`
- `segment.csv`
- `legal_entity.csv`
- `lob.csv`
- `region.csv`

### Cash Flow

| Column Name       | Data Type         | Nullable? | Description                                                                                                 |
| ----------------- | ----------------- | --------- | ----------------------------------------------------------------------------------------------------------- |
| segment_id        | int32/int         | No        | ID of segment                                                                                               |
| cash_flow_type_id | int8/byte         | No        | Cash flow type; 0 = Premium, 1 = Loss, 2 = Expense                                                          |
| scenario_id       | int64/long/bigint | No        | ID of scenario, \[1, n\] where n e.g. 1e6                                                                   |
| event_date        | date              | Yes       | Date when loss event happened; always NULL for premiums and expenses, may be NULL for aggregate loss events |
| amount            | float64/double    | No        | Actual premium, loss or expense amount; premiums are positive, losses & expenses negative                   |

Primary key: (segment_id, cash_flow_type_id, scenario_id, event_date)

- Segments have in general loss `amounts` for several events (`event_date`) associated with a single scenario.
- Certain segments and scenarios have a single aggregate loss event with an `amount` and NULL `event_date`.

### Segment

| Column Name     | Data Type            | Nullable? | Description                         |
| --------------- | -------------------- | --------- | ----------------------------------- |
| segment_id      | int32/int            | No        | ID of segment                       |
| legal_entity_id | int32/int            | No        | ID of legal entity                  |
| lob_id          | int8/byte            | No        | ID of line of business (LoB)        |
| region_id       | int16/short/smallint | Yes       | ID of region; NULL depending on LoB |

Primary key: segment_id

### Legal Entity

| Column Name     | Data Type | Nullable? | Description          |
| --------------- | --------- | --------- | -------------------- |
| legal_entity_id | int32/int | No        | ID of legal entity   |
| name            | string    | No        | Name of legal entity |

Primary key: legal_entity_id

### Line of Business

| Column Name        | Data Type | Nullable? | Description                                     |
| ------------------ | --------- | --------- | ----------------------------------------------- |
| lob_id             | int8/byte | No        | ID of line of business (LoB)                    |
| name               | string    | No        | Name of line of business                        |
| region_subdivision | bool      | No        | Whether a region subdivision exists for the LoB |
|                    |           |           |                                                 |

Primary key: lob_id

### Region

| Column Name | Data Type            | Nullable? | Description    |
| ----------- | -------------------- | --------- | -------------- |
| region_id   | int16/short/smallint | No        | ID of region   |
| name        | string               | No        | Name of region |

Primary key: region_id

## Benchmarks

Example calculations are benchmarked using [pandas](https://pandas.pydata.org/) and [Polars](https://docs.pola.rs/) implementations, with corresponding benchmark environment names and directories:

- `pandas` (`benches/env_pandas/`)
- `polars` (`benches/env_polars/`)

For both environments two example benchmarks are implemented:

- `loss_stats_by_legal_entity` (`bench_loss_stats_by_legal_entity.py`): Compute total loss statistics (mean, max, min) by legal entity.
- `loss_stats_by_segment` (`bench_loss_stats_by_segment.py`): Compute total loss statistics (mean, max, min) by segment.
