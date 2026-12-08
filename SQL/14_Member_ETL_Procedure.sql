
-- ============================================================
-- FILE NAME : 14_Member_ETL_Procedure.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Process member feed using an incremental MERGE
--             with validation and quarantine handling
-- DATABASE  : INCUBYTE_DB
-- SCHEMAS   : RAW, STAGING
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA STAGING;


-- ============================================================
-- 2. CREATE MEMBER FEED PROCESSING PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE
INCUBYTE_DB.STAGING.SP_PROCESS_MEMBER_FEED()

RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER

AS
$$
DECLARE
    V_VALID_COUNT NUMBER DEFAULT 0;
    V_INVALID_COUNT NUMBER DEFAULT 0;
    V_HEADER_COUNT NUMBER DEFAULT 0;

BEGIN

    BEGIN TRANSACTION;

    -- --------------------------------------------------------
    -- 2.1 Count header records
    -- --------------------------------------------------------

    SELECT COUNT(*)
    INTO :V_HEADER_COUNT
    FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW
    WHERE LOAD_STATUS = 'NEW'
      AND SPLIT_PART(RAW_LINE, '|', 2) = 'H';


    -- --------------------------------------------------------
    -- 2.2 Identify and quarantine invalid records
    -- --------------------------------------------------------

    INSERT INTO INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE
    (
        RAW_LINE,
        FILE_NAME,
        LINE_NUMBER,
        ERROR_REASON
    )

    SELECT
        RAW_LINE,
        FILE_NAME,
        LINE_NUMBER,

        CASE
            WHEN SPLIT_PART(RAW_LINE, '|', 2) <> 'D'
                THEN 'Invalid record type'

            WHEN NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 3)), '') IS NULL
                THEN 'Member name is mandatory'

            WHEN NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 4)), '') IS NULL
                THEN 'Member ID is mandatory'

            WHEN LENGTH(TRIM(SPLIT_PART(RAW_LINE, '|', 4))) > 18
                THEN 'Member ID exceeds 18 characters'

            WHEN TRY_TO_DATE(
                SPLIT_PART(RAW_LINE, '|', 5), 'YYYYMMDD'
            ) IS NULL
                THEN 'Invalid or missing enrollment date'

            ELSE 'Invalid member record'
        END AS ERROR_REASON

    FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW

    WHERE LOAD_STATUS = 'NEW'
      AND SPLIT_PART(RAW_LINE, '|', 2) <> 'H'
      AND (
             SPLIT_PART(RAW_LINE, '|', 2) <> 'D'
          OR NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 3)), '') IS NULL
          OR NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 4)), '') IS NULL
          OR LENGTH(TRIM(SPLIT_PART(RAW_LINE, '|', 4))) > 18
          OR TRY_TO_DATE(
              SPLIT_PART(RAW_LINE, '|', 5), 'YYYYMMDD'
          ) IS NULL
      );

    V_INVALID_COUNT := SQLROWCOUNT;


    -- --------------------------------------------------------
    -- 2.3 Merge valid member records into staging
    -- --------------------------------------------------------

    MERGE INTO INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING T

    USING
    (
        SELECT
            TRIM(SPLIT_PART(RAW_LINE, '|', 3)) AS MEMBER_NAME,
            TRIM(SPLIT_PART(RAW_LINE, '|', 4)) AS MEMBER_ID,

            TRY_TO_DATE(
                SPLIT_PART(RAW_LINE, '|', 5), 'YYYYMMDD'
            ) AS ENROLLMENT_DATE,

            TRY_TO_DATE(
                NULLIF(SPLIT_PART(RAW_LINE, '|', 6), ''),
                'YYYYMMDD'
            ) AS LAST_FLIGHT_DATE,

            NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 7)), '')
                AS TIER_CODE,

            NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 8)), '')
                AS AGENT_NAME,

            NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 9)), '')
                AS STATE,

            NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 10)), '')
                AS COUNTRY,

            NULL::NUMBER(5,0) AS POST_CODE,

            TRY_TO_DATE(
                NULLIF(SPLIT_PART(RAW_LINE, '|', 11), ''),
                'MMDDYYYY'
            ) AS DOB,

            NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 12)), '')
                AS IS_ACTIVE,

            FILE_NAME,
            LINE_NUMBER,
            INGESTION_TIMESTAMP

        FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW

        WHERE LOAD_STATUS = 'NEW'
          AND SPLIT_PART(RAW_LINE, '|', 2) = 'D'
          AND NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 3)), '') IS NOT NULL
          AND NULLIF(TRIM(SPLIT_PART(RAW_LINE, '|', 4)), '') IS NOT NULL
          AND LENGTH(TRIM(SPLIT_PART(RAW_LINE, '|', 4))) <= 18
          AND TRY_TO_DATE(
              SPLIT_PART(RAW_LINE, '|', 5), 'YYYYMMDD'
          ) IS NOT NULL

        QUALIFY ROW_NUMBER() OVER
        (
            PARTITION BY UPPER(TRIM(SPLIT_PART(RAW_LINE, '|', 3)))

            ORDER BY
                INGESTION_TIMESTAMP DESC,
                FILE_NAME DESC,
                LINE_NUMBER DESC
        ) = 1

    ) S

    ON UPPER(TRIM(T.MEMBER_NAME)) =
       UPPER(TRIM(S.MEMBER_NAME))


    -- --------------------------------------------------------
    -- 2.4 Update existing members when a newer record arrives
    -- --------------------------------------------------------

    WHEN MATCHED AND
    (
        S.INGESTION_TIMESTAMP > T.INGESTION_TIMESTAMP

        OR
        (
            S.INGESTION_TIMESTAMP = T.INGESTION_TIMESTAMP

            AND
            (
                S.FILE_NAME > T.FILE_NAME

                OR
                (
                    S.FILE_NAME = T.FILE_NAME
                    AND S.LINE_NUMBER > T.LINE_NUMBER
                )
            )
        )
    )

    THEN UPDATE SET

        T.MEMBER_ID = S.MEMBER_ID,
        T.ENROLLMENT_DATE = S.ENROLLMENT_DATE,
        T.LAST_FLIGHT_DATE = S.LAST_FLIGHT_DATE,
        T.TIER_CODE = S.TIER_CODE,
        T.AGENT_NAME = S.AGENT_NAME,
        T.STATE = S.STATE,
        T.COUNTRY = S.COUNTRY,
        T.POST_CODE = S.POST_CODE,
        T.DOB = S.DOB,
        T.IS_ACTIVE = S.IS_ACTIVE,

        T.AGE =
            CASE
                WHEN S.DOB IS NULL THEN NULL
                ELSE
                    DATEDIFF(YEAR, S.DOB, CURRENT_DATE())
                    - IFF(
                        DATEADD(
                            YEAR,
                            DATEDIFF(YEAR, S.DOB, CURRENT_DATE()),
                            S.DOB
                        ) > CURRENT_DATE(),
                        1,
                        0
                    )
            END,

        T.STALE_MEMBER =
            CASE
                WHEN S.LAST_FLIGHT_DATE IS NULL THEN NULL
                ELSE
                    DATEDIFF(
                        DAY,
                        S.LAST_FLIGHT_DATE,
                        CURRENT_DATE()
                    ) > 90
            END,

        T.FILE_NAME = S.FILE_NAME,
        T.LINE_NUMBER = S.LINE_NUMBER,
        T.INGESTION_TIMESTAMP = S.INGESTION_TIMESTAMP


    -- --------------------------------------------------------
    -- 2.5 Insert new members
    -- --------------------------------------------------------

    WHEN NOT MATCHED THEN INSERT
    (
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

    VALUES
    (
        S.MEMBER_NAME,
        S.MEMBER_ID,
        S.ENROLLMENT_DATE,
        S.LAST_FLIGHT_DATE,
        S.TIER_CODE,
        S.AGENT_NAME,
        S.STATE,
        S.COUNTRY,
        S.POST_CODE,
        S.DOB,
        S.IS_ACTIVE,

        CASE
            WHEN S.DOB IS NULL THEN NULL
            ELSE
                DATEDIFF(YEAR, S.DOB, CURRENT_DATE())
                - IFF(
                    DATEADD(
                        YEAR,
                        DATEDIFF(YEAR, S.DOB, CURRENT_DATE()),
                        S.DOB
                    ) > CURRENT_DATE(),
                    1,
                    0
                )
        END,

        CASE
            WHEN S.LAST_FLIGHT_DATE IS NULL THEN NULL
            ELSE
                DATEDIFF(
                    DAY,
                    S.LAST_FLIGHT_DATE,
                    CURRENT_DATE()
                ) > 90
        END,

        S.FILE_NAME,
        S.LINE_NUMBER,
        S.INGESTION_TIMESTAMP
    );

    V_VALID_COUNT := SQLROWCOUNT;


    -- --------------------------------------------------------
    -- 2.6 Mark valid records and headers as processed
    -- --------------------------------------------------------

    UPDATE INCUBYTE_DB.RAW.MEMBER_FEED_RAW

    SET LOAD_STATUS = 'PROCESSED'

    WHERE LOAD_STATUS = 'NEW'
      AND
      (
          SPLIT_PART(RAW_LINE, '|', 2) = 'H'

          OR
          (
              SPLIT_PART(RAW_LINE, '|', 2) = 'D'

              AND NULLIF(
                  TRIM(SPLIT_PART(RAW_LINE, '|', 3)), ''
              ) IS NOT NULL

              AND NULLIF(
                  TRIM(SPLIT_PART(RAW_LINE, '|', 4)), ''
              ) IS NOT NULL

              AND LENGTH(
                  TRIM(SPLIT_PART(RAW_LINE, '|', 4))
              ) <= 18

              AND TRY_TO_DATE(
                  SPLIT_PART(RAW_LINE, '|', 5), 'YYYYMMDD'
              ) IS NOT NULL
          )
      );


    -- --------------------------------------------------------
    -- 2.7 Mark quarantined records
    -- --------------------------------------------------------

    UPDATE INCUBYTE_DB.RAW.MEMBER_FEED_RAW

    SET LOAD_STATUS = 'QUARANTINED'

    WHERE LOAD_STATUS = 'NEW';


    -- --------------------------------------------------------
    -- 2.8 Commit transaction
    -- --------------------------------------------------------

    COMMIT;

    RETURN
        'Member feed processed successfully. Merge rows: '
        || V_VALID_COUNT
        || ', Quarantined rows: '
        || V_INVALID_COUNT
        || ', Header rows: '
        || V_HEADER_COUNT;


EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RAISE;

END;
$$;


-- ============================================================
-- 3. VERIFY STORED PROCEDURE
-- ============================================================

SHOW PROCEDURES LIKE 'SP_PROCESS_MEMBER_FEED'
IN SCHEMA INCUBYTE_DB.STAGING;


-- ============================================================
-- 4. EXECUTE MEMBER FEED PROCEDURE
-- ============================================================

CALL INCUBYTE_DB.STAGING.SP_PROCESS_MEMBER_FEED();


-- ============================================================
-- 5. VALIDATE RAW LOAD STATUSES
-- ============================================================

SELECT
    LOAD_STATUS,
    COUNT(*) AS RECORD_COUNT
FROM INCUBYTE_DB.RAW.MEMBER_FEED_RAW
GROUP BY LOAD_STATUS
ORDER BY LOAD_STATUS;


-- ============================================================
-- 6. VALIDATE MEMBER STAGING RECORDS
-- ============================================================

-- 6.1 Total and unique member count

SELECT
    COUNT(*) AS TOTAL_MEMBERS,
    COUNT(DISTINCT UPPER(TRIM(MEMBER_NAME))) AS UNIQUE_MEMBERS
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;


-- 6.2 Check duplicate members

SELECT
    UPPER(TRIM(MEMBER_NAME)) AS MEMBER_NAME_KEY,
    COUNT(*) AS RECORD_COUNT
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
GROUP BY UPPER(TRIM(MEMBER_NAME))
HAVING COUNT(*) > 1;


-- 6.3 Review member records and source lineage

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    COUNTRY,
    FILE_NAME,
    LINE_NUMBER,
    INGESTION_TIMESTAMP
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
ORDER BY MEMBER_NAME;


-- ============================================================
-- 7. VALIDATE QUARANTINE RECORDS
-- ============================================================

SELECT
    COUNT(*) AS QUARANTINED_RECORDS
FROM INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE;


-- Review quarantined records

SELECT
    RAW_LINE,
    FILE_NAME,
    LINE_NUMBER,
    ERROR_REASON
FROM INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE
ORDER BY FILE_NAME, LINE_NUMBER;


-- ============================================================
-- END OF MEMBER ETL PROCEDURE SCRIPT
-- ============================================================
