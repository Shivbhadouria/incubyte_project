# SkyPoints Loyalty Data Engineering Assessment

A Snowflake-based ETL implementation for the Incubyte Data Engineer
Technical Assessment. The solution processes two source feeds for the
SkyPoints loyalty program:

1.  A pipe-delimited member profile feed containing header (`H`) and
    detail (`D`) records.
2.  A semi-structured JSON feed containing member redemption
    transactions.

The implementation demonstrates raw ingestion, staging transformations,
data-quality checks, quarantine handling, country-specific curation,
latest-record selection, JSON flattening, and redemption-to-member
joining.

> **Scope note:** This repository demonstrates the assessment logic
> using the supplied sample data (five member detail records and one
> JSON document containing two redemption transactions). It is not a
> benchmarked production deployment for billions of records per day.
> Production-scale design recommendations are documented below.

## 1. Technology stack

-   Snowflake
-   Snowflake SQL / SQL stored procedures
-   `VARIANT` and `LATERAL FLATTEN` for JSON processing
-   Git for source control (commit history should be included with the
    submission)

## 2. Architecture

``` text
                    Source System
                         |
              +----------+----------+
              |                     |
       Member flat file        Redemption JSON
              |                     |
              v                     v
       RAW.MEMBER_FEED_RAW   RAW.REDEMPTIONS_RAW
              |                     |
       Parse H/D records       Parse JSON array
       and validate           with FLATTEN
              |                     |
              v                     v
 STAGING.MEMBER_FEED_STAGING  STAGING.REDEMPTIONS_STAGING
              |                     |
       Age / stale flag               |
       and quality checks             |
              |                       |
              v                       |
       VW_MEMBER_LATEST                |
              |                       |
       Country refresh                 |
       stored procedure                |
              |                       |
              v                       v
       CURATED country tables <--- Member join
       (India / USA / PHIL /
          CAN / AU)
```

### Snowflake namespaces

  -------------------------------------------------------------------------------------------
  Layer                   Object                                      Purpose
  ----------------------- ------------------------------------------- -----------------------
  RAW                     `INCUBYTE_DB.RAW.MEMBER_FEED_RAW`           Stores original member
                                                                      feed lines and file
                                                                      metadata

  RAW                     `INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE`    Stores rejected member
                                                                      records and reasons

  RAW                     `INCUBYTE_DB.RAW.REDEMPTIONS_RAW`           Stores source JSON as
                                                                      `VARIANT`

  RAW                     `INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE`    Stores invalid or
                                                                      unmatched redemption
                                                                      records

  STAGING                 `INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING`   Parsed member
                                                                      attributes and derived
                                                                      columns

  STAGING                 `INCUBYTE_DB.STAGING.VW_MEMBER_LATEST`      Selects one latest
                                                                      staged row per
                                                                      normalized member name

  STAGING                 `INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING`   One row per redemption
                                                                      transaction

  CURATED                 `HD_MEMBERS_INDIA`, `HD_MEMBERS_USA`,       Country-specific member
                          `HD_MEMBERS_PHIL`, `HD_MEMBERS_CAN`,        targets
                          `HD_MEMBERS_AU`                             
  -------------------------------------------------------------------------------------------

The country target tables are created in `INCUBYTE_DB.CURATED`.

## 3. Member flat-file processing

### Source layout

The assessment describes a pipe-delimited feed with: - Header records
beginning with `H` - Detail records beginning with `D` - Member name,
member ID, enrollment date, last flight date, tier, agent, state,
country, date of birth, and active flag

The supplied detail records are Elena, Ravi, Mateo, Nora, and Jacob.

### Parsing and staging

The raw table preserves the original line in `RAW_LINE`, together
with: - `FILE_NAME` - `LINE_NUMBER` - `INGESTION_TIMESTAMP` -
`LOAD_STATUS`

The staging transformation splits each detail line using the pipe
delimiter, maps source positions to typed columns, and converts date
strings into Snowflake `DATE` values.

Derived columns:

-   **AGE:** calculated from date of birth and the current date, with a
    birthday adjustment so the age is not simply the year difference.
-   **STALE_MEMBER:** set to `TRUE` when the number of days since
    `LAST_FLIGHT_DATE` is greater than 90. It remains `NULL` when the
    source flight date is absent.

The sample date values for enrollment and last flight are parsed as
`YYYYMMDD`. The sample DOB value `03051985` is interpreted as `MMDDYYYY`
in the implemented transformation.

### Source specification discrepancy

The assessment's field specification includes an optional `Post_Code`
field, but the supplied sample header and detail records do not contain
a postcode value. The implementation therefore retains `POST_CODE` in
the staging schema as nullable and populates it with `NULL` for the
supplied sample. No postcode value is fabricated.

## 4. Data quality and quarantine

The member validation process checks, among other things:

-   Mandatory values: member name, member ID, and enrollment date.
-   Blank or missing member names.
-   Duplicate normalized member-name keys.
-   Invalid date strings.
-   Member ID length.
-   Date consistency and future dates.
-   Optional field lengths and allowed-value distributions.

Invalid member records are written to `RAW.MEMBER_FEED_QUARANTINE` with
the original raw line, file name, line number, error reason, and
quarantine timestamp. Quarantine processing is designed to avoid
inserting the same file/line record repeatedly.

The JSON redemption validation checks required transaction/member
fields, transaction date, non-negative miles, and accepted status
values. Invalid redemption records are directed to
`RAW.REDEMPTIONS_QUARANTINE`. A separate unmatched-member check
identifies transactions whose member ID cannot be found in member
staging.

The supplied sample data passed the implemented validations; the final
sample quarantine counts were zero.

## 5. Country-specific curation and latest-record-wins

The assessment requires members to be stored in country-specific target
tables and requires the latest record to win when a member moves
countries.

The implemented process:

1.  Normalizes `MEMBER_NAME` using `UPPER(TRIM(...))`.
2.  Creates `STAGING.VW_MEMBER_LATEST` with `ROW_NUMBER()` partitioned
    by normalized member name.
3.  Orders candidate rows by ingestion timestamp, then file name, then
    line number, descending.
4.  Uses `CURATED.SP_REFRESH_COUNTRY_TABLES()` to remove a member from a
    former country table when the latest staged row identifies a
    different country.
5.  Merges the latest member row into the corresponding country table.
6.  Runs the country refresh in a transaction and rolls back if the
    procedure encounters an error.

### Important key assumption

The assessment marks `Member_Name` as the key column and `Member_Id` as
not being a key column. Accordingly, the implemented latest-row
partition and country-target matching use normalized `MEMBER_NAME`. In a
production system, the business should confirm that member name is a
stable and unique identity key; a durable member identifier would
normally be preferable if the source contract permits it.

### Latest-record ordering limitation

The supplied source layout does not include a source-side
update/effective timestamp. Therefore, the implementation uses
`INGESTION_TIMESTAMP`, `FILE_NAME`, and `LINE_NUMBER` as a deterministic
fallback ordering. This demonstrates the movement logic but cannot prove
the true chronological order of source-side business changes.

For production, request a source-generated change timestamp or
sequence/version number and use it as the primary ordering column. The
assessment sample itself contains one row per member and does not
contain a real country-movement history.

### Country movement test

A controlled test row was added for Ravi with a later ingestion
timestamp and `COUNTRY = 'USA'`. After refreshing the country tables,
Ravi appeared only in the USA target. The temporary row was removed, the
procedure was run again, and Ravi returned to the India target. The
original sample state was restored and revalidated.

## 6. JSON redemption processing

The raw redemption table stores the incoming JSON document as Snowflake
`VARIANT`.

The JSON contains: - `member_id` - `feed_date` - A `redemptions` array
with transaction ID, transaction date, partner, miles redeemed, and
status

`LATERAL FLATTEN(INPUT => RAW_DATA:redemptions)` expands the array so
that each redemption becomes an individual row in
`STAGING.REDEMPTIONS_STAGING`.

The source `txn_id` is mapped to the staging column `REDEMPTION_ID`.

### Joining redemptions to members

The redemption staging table is joined to `STAGING.MEMBER_FEED_STAGING`
using `MEMBER_ID`. This provides member profile context for each
redemption transaction. The sample JSON references member `223457`,
which matches Elena in the member feed.

The sample document contains two redemption objects, so one raw JSON
document produces two staging transaction rows.

## 7. SQL execution order

Run the SQL worksheets/scripts in dependency order. The exact filenames
in the repository should match the exported Snowflake worksheets.

  -----------------------------------------------------------------------------------
                         Order Script / worksheet               Purpose
  ---------------------------- -------------------------------- ---------------------
                             1 Raw table DDL / setup            Create database
                                                                schemas and raw
                                                                landing objects

                             2 Member raw load                  Load or seed the
                                                                sample H/D member
                                                                lines into raw

                             3 `09_HD_Feed_Processing.sql`      Member quarantine,
                                                                parsing, staging
                                                                load, and
                                                                data-quality checks

                             4 Redemption raw and staging       Load JSON, flatten
                               processing                       redemption array, and
                                                                validate transactions

                             5 Redemption/member join           Demonstrate the
                                                                member lookup using
                                                                `MEMBER_ID`

                             6 `10_Country_Target_Tables.sql`   Create country
                                                                targets,
                                                                latest-record view,
                                                                refresh procedure,
                                                                and country
                                                                validations

                             7 `11_Country_Movement_Test.sql`   Demonstrate a member
                                                                moving between
                                                                country targets and
                                                                restore the sample

                             8 `12_Final_Validation.sql`        Run final end-to-end
                                                                validation queries
  -----------------------------------------------------------------------------------

**Execution note:** The member processing script includes a staging
full-refresh (`TRUNCATE`) pattern in the demonstrated version. Run it
only when you intend to rebuild staging from the raw sample. For
incremental production loads, replace full truncation with an idempotent
`MERGE`/upsert strategy and maintain a load-control mechanism.

## 8. Validation results for the supplied sample

The final validation run returned:

  Check                                                                  Result
  -------------------------------------- --------------------------------------
  Raw member detail records                                                   5
  Staging member records                                                      5
  Member quarantine records                                                   0
  Raw redemption JSON documents                                               1
  Staging redemption transactions                                             2
  Redemption quarantine records                                               0
  Duplicate redemption transaction IDs                                   0 rows
  Unmatched redemption members                                           0 rows
  Invalid redemption records                                             0 rows
  Country target counts                    1 member in each of 5 country tables
  Cross-country duplicate members                                        0 rows
  Country movement test                        Passed; original sample restored

The raw redemption count is one because it counts JSON documents. The
staging redemption count is two because the JSON document contains two
redemption entries.

## 9. Production-scale considerations

The assessment asks for a design that considers billions of records per
day. The current implementation demonstrates the transformations and
correctness rules on the supplied sample, but it has not been
load-tested at that scale.

A production deployment should consider:

-   **Managed file ingestion:** use Snowflake stages with `COPY INTO` or
    Snowpipe for continuous file ingestion. Retain file metadata and use
    a load history/control table to make ingestion idempotent.
-   **Incremental processing:** process only newly arrived files/records
    rather than truncating and rebuilding the entire staging table.
-   **Micro-batching and orchestration:** use Snowflake Tasks or an
    external orchestrator to control dependencies, retries, backfills,
    and failure alerts.
-   **Change capture:** use a source-provided change timestamp/version.
    Where appropriate, use Streams and Tasks to process changed rows
    rather than repeatedly scanning all historical records.
-   **Deduplication:** deduplicate within each incoming batch and
    enforce logical uniqueness through deterministic
    `ROW_NUMBER()`/`MERGE` logic. Snowflake standard-table primary-key
    constraints are generally informational, so the pipeline must
    enforce the business key.
-   **Data pruning:** design clustering and filtering around actual
    query patterns and measured cardinality; do not add clustering keys
    without workload evidence.
-   **Semi-structured processing:** validate JSON shape and array size,
    flatten in controlled batches, and retain the raw `VARIANT` payload
    for replay and audit.
-   **Operational controls:** record batch IDs, source file names, row
    counts, accepted/rejected counts, start/end timestamps, status, and
    error details. Add alerting, retry handling, and replay procedures.
-   **Performance validation:** benchmark representative data volumes,
    warehouse sizes, concurrency, and SLA targets before claiming
    production readiness.

## 10. Repository structure

A suggested repository layout:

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
│   └── redemptions.json
└── docs/
    └── architecture.png
```

Adjust the filenames to the actual files committed to the repository. Do
not include credentials, account identifiers, private keys, or personal
access tokens.

## 11. Git and submission checklist

The assessment requests incremental commits so reviewers can understand
how the solution evolved. If not already done, commit the work in
logical steps, for example:

1.  `chore: add Snowflake database and raw table setup`
2.  `feat: parse member feed and add staging validations`
3.  `feat: add member quarantine handling`
4.  `feat: flatten redemption JSON into staging`
5.  `feat: add country latest-record refresh procedure`
6.  `test: add country movement and end-to-end validations`
7.  `docs: add architecture and assessment README`

Before submission:

-   [ ] Include the README and all SQL scripts required to reproduce the
    result.
-   [ ] Include the sample JSON and any permitted sample flat-file data.
-   [ ] Include an architecture diagram if available.
-   [ ] Verify the scripts run in the documented order.
-   [ ] Ensure the country movement test cleans up its temporary test
    row.
-   [ ] Ensure no credentials or secrets are committed.
-   [ ] Include the actual Git commit history; do not claim incremental
    commits unless they exist.
-   [ ] Be ready to explain the key-column choice, DOB parsing
    assumption, postcode discrepancy, latest-record ordering limitation,
    quarantine design, and production-scale improvements.

## 12. Assessment coverage

  -----------------------------------------------------------------------
  Assessment deliverable              Implementation
  ----------------------------------- -----------------------------------
  Raw, staging, and country target    Created in Snowflake
  DDL                                 

  Age and stale-member derivation     Implemented in member staging

  Country split and                   View plus transactional country
  latest-record-wins                  refresh procedure

  JSON flattening and member join     Implemented with `LATERAL FLATTEN`
                                      and `MEMBER_ID` join

  Mandatory/key validations and       Implemented with quarantine and
  additional checks                   validation queries

  Live demonstration                  Demonstrate ingestion,
                                      transformations, quarantine
                                      behavior, country movement, JSON
                                      flattening, and final checks
  -----------------------------------------------------------------------

------------------------------------------------------------------------

**Final note:** This README describes the implementation and test
evidence from the supplied sample. Clearly distinguish demonstrated
behavior from production design recommendations during the interview.
