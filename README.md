# Incubyte Data Engineer Technical Assessment

## Overview

## Architecture Diagram

![Incubyte Data Engineering Architecture](architecture.png)

Snowflake SQL implementation of the Incubyte assessment using two sample
feeds: - Pipe-delimited member feed with `H` header and `D` detail
records. - JSON redemption feed containing an array of transactions.

The solution demonstrates raw landing, staging transformations, derived
attributes, data-quality checks, quarantine, country-specific curation,
latest-record selection, JSON flattening, and redemption-to-member
joining.

> **Scope:** Validation was performed on five member detail records and
> one JSON document containing two transactions. This sample has not
> been load-tested at billions of records per day.

## Architecture

``` text
Member flat file                         Redemption JSON
       |                                        |
       v                                        v
RAW.MEMBER_FEED_RAW                     RAW.REDEMPTIONS_RAW
       |                                        |
       v                                        v
Member parsing and validation           LATERAL FLATTEN
       |                                        |
       v                                        v
STAGING.MEMBER_FEED_STAGING              STAGING.REDEMPTIONS_STAGING
       |                                        |
       v                                        |
STAGING.VW_MEMBER_LATEST                          |
       |                                        |
       v                                        v
Country refresh procedure  <---------- Member profile join
       |
       v
CURATED country tables (INDIA / USA / PHIL / CAN / AU)
```

## Snowflake objects

**RAW** - `INCUBYTE_DB.RAW.MEMBER_FEED_RAW` -
`INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE` -
`INCUBYTE_DB.RAW.REDEMPTIONS_RAW` -
`INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE`

**STAGING** - `INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING` -
`INCUBYTE_DB.STAGING.VW_MEMBER_LATEST` -
`INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING`

**CURATED** - `HD_MEMBERS_INDIA` - `HD_MEMBERS_USA` -
`HD_MEMBERS_PHIL` - `HD_MEMBERS_CAN` - `HD_MEMBERS_AU`

All curated tables are in `INCUBYTE_DB.CURATED`.

## Member feed processing

The member feed is pipe-delimited. Header records begin with `H`; detail
records begin with `D`. The staging transformation parses the fields
into typed columns.

Derived fields: - **AGE:** calculated from DOB and the current date,
adjusted for whether the birthday has occurred this year. -
**STALE_MEMBER:** true when more than 90 days have elapsed since
`LAST_FLIGHT_DATE`; null when the source flight date is absent.

Enrollment and last-flight dates use `YYYYMMDD`. The sample DOB
`03051985` is interpreted as `MMDDYYYY`.

### Postcode discrepancy

The assessment field specification includes optional `Post_Code`, but
the supplied sample header and detail lines do not contain that field.
The staging column is retained as nullable and populated with `NULL`; no
postcode value is fabricated.

### Key and latest-record assumptions

The assessment identifies `Member_Name` as the key column and
`Member_Id` as not being a key column. The latest-row view partitions by
`UPPER(TRIM(MEMBER_NAME))`.

The source feed does not provide a source-side update timestamp. The
view uses ingestion timestamp, file name, and line number as
deterministic fallback ordering fields. This does not prove the true
chronological order of source-side changes. A production source contract
should provide an effective timestamp or version/sequence.

### Member procedure limitation

The member procedure version executed during the sample run used
`INSERT` into staging. It inserted a second copy of the five sample
members. The duplicates were identified and removed, leaving five unique
staging members. **Do not treat that executed procedure version as safe
for repeated incremental execution.** Before scheduling or reusing it,
replace and test it with an idempotent `MERGE` implementation and
reliable batch-level status handling.

## Country-specific curation

`STAGING.VW_MEMBER_LATEST` selects one row per normalized member name.
`CURATED.SP_REFRESH_COUNTRY_TABLES()` removes members from country
targets that no longer match the latest country and merges the latest
rows into the appropriate target.

The country refresh procedure executed successfully. A controlled
country-movement test moved Ravi from India to USA and restored him to
India. The original sample state was restored.

The sample contains one member in each of five country tables.
Cross-country duplicate validation returned zero rows.

## JSON redemption processing

The source JSON is stored as Snowflake `VARIANT` in
`RAW.REDEMPTIONS_RAW`. `LATERAL FLATTEN(INPUT => RAW_DATA:redemptions)`
expands the redemption array into individual rows in
`STAGING.REDEMPTIONS_STAGING`.

Source `txn_id` maps to `REDEMPTION_ID`. Redemption rows are joined to
member staging using `MEMBER_ID`. The sample references member `223457`,
matching Elena.

  Redemption ID   Partner       Miles Status
  --------------- ----------- ------- -----------
  RX10091         AeroLink      12000 COMPLETED
  RX10092         SkyPoints      5000 PENDING

## Execution order

Use the actual exported worksheet/script names in the repository.
Logical dependency order:

1.  Database, schema, warehouse, and raw/staging table setup.
2.  Load sample member H/D feed into `RAW.MEMBER_FEED_RAW`.
3.  Parse and validate member records into staging.
4.  Load sample redemption JSON into `RAW.REDEMPTIONS_RAW`.
5.  Flatten and validate redemption transactions.
6.  Run the redemption-to-member join.
7.  Create country target tables and `STAGING.VW_MEMBER_LATEST`.
8.  Create and execute `CURATED.SP_REFRESH_COUNTRY_TABLES()`.
9.  Run the country-movement test and restore the sample state.
10. Run final validation queries.

Keep legacy scripts for the earlier `INDIA_RAW`, `USA_RAW`,
`AUSTRALIA_RAW`, `MEMBER_STAGING`, or older `MEMBERS_*` pipeline
separate from the new H/D feed execution path.

## Sample validation results

  Validation                                                         Result
  ------------------------------------------------ ------------------------
  Raw member feed records including header                                6
  Member staging records after duplicate cleanup                          5
  Unique member names                                                     5
  Invalid mandatory member records                                        0
  Duplicate member keys                                                   0
  Member quarantine records                                               0
  Country target records                             5 total; 1 per country
  Cross-country duplicate members                                    0 rows
  Raw redemption JSON documents                                           1
  Redemption staging transactions                                         2
  Duplicate redemption transaction IDs                               0 rows
  Unmatched redemption members                                       0 rows

The raw redemption count is one because it counts JSON documents; the
staging count is two because the document contains two redemption
entries.

## Production-scale considerations

The assessment asks for a design that considers very high data volumes.
This sample has not been load-tested at that scale. Production
considerations include: - Snowflake stages with `COPY INTO` or
Snowpipe. - Batch IDs and load-control tables for file tracking and
accepted/rejected counts. - Idempotent incremental `MERGE` processing
instead of blind inserts or full refreshes. - Source-generated change
timestamps or sequence numbers. - Snowflake Tasks or an external
orchestrator for dependencies, retries, backfills, and alerts. - Streams
and Tasks where change-driven processing is appropriate. - JSON schema
validation and replayable raw payload retention. - Workload-based
warehouse sizing and measured performance benchmarks.

## Suggested repository structure

``` text
.
├── README.md
├── sql/
│   ├── 01_database_schema_setup.sql
│   ├── 02_raw_table_ddl_and_load.sql
│   ├── 09_HD_Feed_Processing.sql
│   ├── 10_Country_Target_Tables.sql
│   ├── 11_Country_Movement_Test.sql
│   └── 12_Final_Validation.sql
├── sample_data/
│   ├── member_feed_sample.txt
│   └── redemptions.json
└── docs/
    └── architecture.png
```

Adjust filenames to match the actual exported scripts. Never commit
credentials, account identifiers, private keys, tokens, or secrets.

## Suggested incremental Git commits

The assessment asks for incremental commits. Create real commits in
logical stages and retain the history: 1.
`chore: add Snowflake database and raw table setup` 2.
`feat: parse member feed and add staging validations` 3.
`feat: add member quarantine handling` 4.
`feat: flatten redemption JSON into staging` 5.
`feat: add country latest-record refresh procedure` 6.
`test: add country movement and end-to-end validations` 7.
`docs: add architecture and assessment README`

Only claim commits that actually exist.

## Submission checklist

-   [ ] Include README and all SQL scripts needed to reproduce the
    solution.
-   [ ] Include permitted sample member feed and redemption JSON.
-   [ ] Include an architecture diagram if available.
-   [ ] Document script execution order.
-   [ ] Keep legacy scripts separate from the H/D pipeline.
-   [ ] Ensure the country-movement test restores the original sample
    state.
-   [ ] Fix and retest the member procedure for idempotent incremental
    execution before presenting it as production-ready or scheduling it.
-   [ ] Include actual incremental Git commits.
-   [ ] Remove credentials and secrets.
-   [ ] Be ready to explain the member-key assumption, DOB parsing,
    postcode discrepancy, latest-record ordering fallback, quarantine
    handling, and production-scale improvements.
