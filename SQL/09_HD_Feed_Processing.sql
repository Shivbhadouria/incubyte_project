
-- ============================================================
-- INCUBYTE | SKYPOINTS DATA ENGINEER ASSESSMENT
-- WORKSHEET: 09_HD_Feed_Processing
-- PURPOSE: H/D MEMBER FEED PROCESSING AND DATA QUALITY
-- DATABASE: INCUBYTE_DB
-- ============================================================


-- ============================================================
-- 01. VERIFY RAW SOURCE TABLE
-- ============================================================

SELECT
    RAW_LINE,
    FILE_NAME,
    LINE_NUMBER,
    INGESTION_TIMESTAMP,
    LOAD_STATUS
FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW
ORDER BY LINE_NUMBER;


-- ============================================================
-- 02. CREATE QUARANTINE TABLE
-- ============================================================

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE (
    RAW_LINE VARCHAR(4000),
    FILE_NAME VARCHAR(500),
    LINE_NUMBER NUMBER,
    ERROR_REASON VARCHAR(1000),
    QUARANTINE_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);


-- ============================================================
-- 03. VALIDATE RAW RECORDS AND QUARANTINE INVALID ROWS
--     Header records (H) are excluded.
--     Duplicate raw lines are deduplicated by file and line.
-- ============================================================

MERGE INTO INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE AS T
USING (
    WITH DEDUPED_RAW AS (
        SELECT *
        FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW
        WHERE SPLIT_PART(RAW_LINE, '|', 2) <> 'H'
        QUALIFY ROW_NUMBER() OVER (
            PARTITION BY FILE_NAME, LINE_NUMBER
            ORDER BY INGESTION_TIMESTAMP DESC
        ) = 1
    ),

    VALIDATION AS (
        SELECT
            RAW_LINE,
            FILE_NAME,
            LINE_NUMBER,

            CASE
                WHEN SPLIT_PART(RAW_LINE, '|', 2) <> 'D'
                    THEN 'Invalid record type'

                WHEN ARRAY_SIZE(SPLIT(RAW_LINE, '|')) <> 12
                    THEN 'Incorrect number of fields'

                WHEN TRIM(SPLIT_PART(RAW_LINE, '|', 3)) = ''
                    THEN 'Missing mandatory Member Name'

                WHEN TRIM(SPLIT_PART(RAW_LINE, '|', 4)) = ''
                    THEN 'Missing mandatory Member ID'

                WHEN LENGTH(TRIM(SPLIT_PART(RAW_LINE, '|', 4))) > 18
                    THEN 'Member ID exceeds 18 characters'

                WHEN TRY_TO_DATE(
                    SPLIT_PART(RAW_LINE, '|', 5), 'YYYYMMDD'
                ) IS NULL
                    THEN 'Invalid mandatory Enrollment Date'

                WHEN TRIM(SPLIT_PART(RAW_LINE, '|', 6)) <> ''
                     AND TRY_TO_DATE(
                         SPLIT_PART(RAW_LINE, '|', 6), 'YYYYMMDD'
                     ) IS NULL
                    THEN 'Invalid Last Flight Date'

                WHEN TRIM(SPLIT_PART(RAW_LINE, '|', 11)) <> ''
                     AND TRY_TO_DATE(
                         SPLIT_PART(RAW_LINE, '|', 11), 'MMDDYYYY'
                     ) IS NULL
                    THEN 'Invalid DOB'
            END AS ERROR_REASON

        FROM DEDUPED_RAW
    )

    SELECT *
    FROM VALIDATION
    WHERE ERROR_REASON IS NOT NULL

) AS S

ON T.FILE_NAME = S.FILE_NAME
AND T.LINE_NUMBER = S.LINE_NUMBER

WHEN NOT MATCHED THEN
    INSERT (
        RAW_LINE,
        FILE_NAME,
        LINE_NUMBER,
        ERROR_REASON
    )
    VALUES (
        S.RAW_LINE,
        S.FILE_NAME,
        S.LINE_NUMBER,
        S.ERROR_REASON
    );


-- ============================================================
-- 04. VERIFY QUARANTINE RECORDS
-- ============================================================

SELECT
    FILE_NAME,
    LINE_NUMBER,
    ERROR_REASON,
    RAW_LINE,
    QUARANTINE_TIMESTAMP
FROM INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE
ORDER BY FILE_NAME, LINE_NUMBER;


-- ============================================================
-- 05. CREATE MEMBER STAGING TABLE
-- ============================================================

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING (
    MEMBER_NAME          VARCHAR(255),
    MEMBER_ID            VARCHAR(18),
    ENROLLMENT_DATE      DATE,
    LAST_FLIGHT_DATE     DATE,
    TIER_CODE            VARCHAR(5),
    AGENT_NAME           VARCHAR(255),
    STATE                VARCHAR(5),
    COUNTRY              VARCHAR(5),
    POST_CODE            NUMBER(5,0),
    DOB                  DATE,
    IS_ACTIVE            CHAR(1),

    AGE                  NUMBER(3,0),
    STALE_MEMBER         BOOLEAN,

    FILE_NAME            VARCHAR(500),
    LINE_NUMBER          NUMBER,
    INGESTION_TIMESTAMP  TIMESTAMP_NTZ
);


-- ============================================================
-- 06. REFRESH STAGING TABLE
-- IMPORTANT: Full refresh from the raw feed.
-- ============================================================

TRUNCATE TABLE INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;


-- ============================================================
-- 07. PARSE RAW H/D DETAIL RECORDS INTO STAGING
-- ============================================================

INSERT INTO INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING (
    MEMBER_NAME,
    MEMBER_ID,
    ENROLLMENT_DATE,
    LAST_FLIGHT_DATE,
    TIER_CODE,
    AGENT_NAME,
    STATE,
    COUNTRY,
    POST_CODE,
    DOB,
    IS_ACTIVE,
    AGE,
    STALE_MEMBER,
    FILE_NAME,
    LINE_NUMBER,
    INGESTION_TIMESTAMP
)

WITH VALID_RAW AS (
    SELECT R.*
    FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW R

    WHERE SPLIT_PART(R.RAW_LINE, '|', 2) = 'D'

      AND NOT EXISTS (
          SELECT 1
          FROM INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE Q
          WHERE Q.FILE_NAME = R.FILE_NAME
            AND Q.LINE_NUMBER = R.LINE_NUMBER
      )

    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY R.FILE_NAME, R.LINE_NUMBER
        ORDER BY R.INGESTION_TIMESTAMP DESC
    ) = 1
),

PARSED_DATA AS (
    SELECT
        TRIM(SPLIT_PART(RAW_LINE, '|', 3)) AS MEMBER_NAME,
        TRIM(SPLIT_PART(RAW_LINE, '|', 4)) AS MEMBER_ID,

        TRY_TO_DATE(
            TRIM(SPLIT_PART(RAW_LINE, '|', 5)),
            'YYYYMMDD'
        ) AS ENROLLMENT_DATE,

        TRY_TO_DATE(
            TRIM(SPLIT_PART(RAW_LINE, '|', 6)),
            'YYYYMMDD'
        ) AS LAST_FLIGHT_DATE,

        NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 7)), '') AS TIER_CODE,
        NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 8)), '') AS AGENT_NAME,
        NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 9)), '') AS STATE,
        NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 10)), '') AS COUNTRY,

        -- Post_Code is absent from the supplied sample feed.
        NULL AS POST_CODE,

        TRY_TO_DATE(
            TRIM(SPLIT_PART(RAW_LINE, '|', 11)),
            'MMDDYYYY'
        ) AS DOB,

        NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 12)), '') AS IS_ACTIVE,

        FILE_NAME,
        LINE_NUMBER,
        INGESTION_TIMESTAMP

    FROM VALID_RAW
)

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    ENROLLMENT_DATE,
    LAST_FLIGHT_DATE,
    TIER_CODE,
    AGENT_NAME,
    STATE,
    COUNTRY,
    POST_CODE,
    DOB,
    IS_ACTIVE,

    -- Calculate completed age.
    CASE
        WHEN DOB IS NOT NULL THEN
            DATEDIFF(YEAR, DOB, CURRENT_DATE())
            - CASE
                WHEN DATEADD(
                    YEAR,
                    DATEDIFF(YEAR, DOB, CURRENT_DATE()),
                    DOB
                ) > CURRENT_DATE()
                THEN 1
                ELSE 0
              END
        ELSE NULL
    END AS AGE,

    -- Member is stale if last flight was more than 90 days ago.
    CASE
        WHEN LAST_FLIGHT_DATE IS NULL THEN NULL
        WHEN DATEDIFF(
            DAY,
            LAST_FLIGHT_DATE,
            CURRENT_DATE()
        ) > 90 THEN TRUE
        ELSE FALSE
    END AS STALE_MEMBER,

    FILE_NAME,
    LINE_NUMBER,
    INGESTION_TIMESTAMP

FROM PARSED_DATA;


-- ============================================================
-- 08. VERIFY STAGING DATA
-- ============================================================

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    TO_CHAR(ENROLLMENT_DATE, 'DDMMYYYY') AS ENROLLMENT_DATE,
    TO_CHAR(LAST_FLIGHT_DATE, 'DDMMYYYY') AS LAST_FLIGHT_DATE,
    TIER_CODE,
    AGENT_NAME,
    STATE,
    COUNTRY,
    POST_CODE,
    TO_CHAR(DOB, 'DDMMYYYY') AS DOB,
    IS_ACTIVE,
    AGE,
    STALE_MEMBER,
    FILE_NAME,
    LINE_NUMBER
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
ORDER BY LINE_NUMBER;


-- ============================================================
-- 09. VALIDATE MANDATORY FIELDS
-- Member_Name, Member_Id and Enrollment_Date
-- ============================================================

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    ENROLLMENT_DATE
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE MEMBER_NAME IS NULL
   OR TRIM(MEMBER_NAME) = ''
   OR MEMBER_ID IS NULL
   OR TRIM(MEMBER_ID) = ''
   OR ENROLLMENT_DATE IS NULL;


-- ============================================================
-- 10. VALIDATE DUPLICATE MEMBER NAME
-- Member_Name is the assessment's key column.
-- ============================================================

SELECT
    UPPER(TRIM(MEMBER_NAME)) AS MEMBER_NAME_KEY,
    COUNT(*) AS DUPLICATE_COUNT
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
GROUP BY UPPER(TRIM(MEMBER_NAME))
HAVING COUNT(*) > 1;


-- ============================================================
-- 11. VALIDATE MEMBER ID LENGTH
-- ============================================================

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    LENGTH(TRIM(MEMBER_ID)) AS MEMBER_ID_LENGTH
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE LENGTH(TRIM(MEMBER_ID)) > 18;


-- ============================================================
-- 12. VALIDATE DATE CONSISTENCY
-- Last Flight Date must not be earlier than Enrollment Date.
-- ============================================================

SELECT
    MEMBER_NAME,
    ENROLLMENT_DATE,
    LAST_FLIGHT_DATE
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE LAST_FLIGHT_DATE < ENROLLMENT_DATE;


-- ============================================================
-- 13. VALIDATE FUTURE DATES
-- ============================================================

SELECT
    MEMBER_NAME,
    ENROLLMENT_DATE,
    LAST_FLIGHT_DATE,
    DOB
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE ENROLLMENT_DATE > CURRENT_DATE()
   OR LAST_FLIGHT_DATE > CURRENT_DATE()
   OR DOB > CURRENT_DATE();


-- ============================================================
-- 14. CHECK MISSING OPTIONAL FIELDS
-- ============================================================

SELECT
    COUNT(*) AS TOTAL_RECORDS,

    COUNT_IF(LAST_FLIGHT_DATE IS NULL)
        AS MISSING_LAST_FLIGHT_DATE,

    COUNT_IF(TIER_CODE IS NULL OR TRIM(TIER_CODE) = '')
        AS MISSING_TIER_CODE,

    COUNT_IF(AGENT_NAME IS NULL OR TRIM(AGENT_NAME) = '')
        AS MISSING_AGENT_NAME,

    COUNT_IF(STATE IS NULL OR TRIM(STATE) = '')
        AS MISSING_STATE,

    COUNT_IF(COUNTRY IS NULL OR TRIM(COUNTRY) = '')
        AS MISSING_COUNTRY,

    COUNT_IF(POST_CODE IS NULL)
        AS MISSING_POST_CODE,

    COUNT_IF(DOB IS NULL)
        AS MISSING_DOB,

    COUNT_IF(IS_ACTIVE IS NULL OR TRIM(IS_ACTIVE) = '')
        AS MISSING_IS_ACTIVE

FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;


-- ============================================================
-- 15. VALIDATE FIELD LENGTHS
-- ============================================================

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    TIER_CODE,
    AGENT_NAME,
    STATE,
    COUNTRY,
    IS_ACTIVE
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE LENGTH(MEMBER_NAME) > 255
   OR LENGTH(MEMBER_ID) > 18
   OR LENGTH(TIER_CODE) > 5
   OR LENGTH(AGENT_NAME) > 255
   OR LENGTH(STATE) > 5
   OR LENGTH(COUNTRY) > 5
   OR LENGTH(IS_ACTIVE) > 1;


-- ============================================================
-- 16. VALIDATE TIER CODE DISTRIBUTION
-- ============================================================

SELECT
    TIER_CODE,
    COUNT(*) AS MEMBER_COUNT
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
GROUP BY TIER_CODE
ORDER BY TIER_CODE;


-- ============================================================
-- 17. VALIDATE ACTIVE MEMBER DISTRIBUTION
-- ============================================================

SELECT
    IS_ACTIVE,
    COUNT(*) AS MEMBER_COUNT
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
GROUP BY IS_ACTIVE
ORDER BY IS_ACTIVE;


-- ============================================================
-- 18. VALIDATE AGE CALCULATION
-- ============================================================

SELECT
    MEMBER_NAME,
    TO_CHAR(DOB, 'DDMMYYYY') AS DOB,
    AGE,

    DATEDIFF(YEAR, DOB, CURRENT_DATE())
    - IFF(
        DATEADD(
            YEAR,
            DATEDIFF(YEAR, DOB, CURRENT_DATE()),
            DOB
        ) > CURRENT_DATE(),
        1,
        0
    ) AS EXPECTED_AGE,

    IFF(
        AGE = EXPECTED_AGE,
        'PASS',
        'FAIL'
    ) AS AGE_VALIDATION

FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;


-- ============================================================
-- 19. FINAL PIPELINE COUNTS
-- ============================================================

SELECT
    'RAW_DETAIL_RECORDS' AS CHECK_NAME,
    COUNT(*) AS RECORD_COUNT
FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW
WHERE FILE_NAME = 'member_feed_20261207.txt'
  AND SPLIT_PART(RAW_LINE, '|', 2) = 'D'

UNION ALL

SELECT
    'STAGING_MEMBERS',
    COUNT(*)
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING

UNION ALL

SELECT
    'QUARANTINED_RECORDS',
    COUNT(*)
FROM INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE;
