
-- ============================================================================
-- FILE NAME : 10_Country_Target_Tables.sql
-- PROJECT   : Incubyte / SkyPoints Data Engineer Assessment
-- PURPOSE   : Create country-specific target tables, identify the latest
--             member record, refresh country tables and validate results.
-- DATABASE  : INCUBYTE_DB
-- SCHEMAS   : STAGING, CURATED
-- PLATFORM  : Snowflake
--
-- PREREQUISITE:
-- INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING must be populated.
--
-- LATEST-RECORD CAVEAT:
-- The source feed does not provide a source-side update timestamp.
-- Ingestion timestamp, filename and line number are used as a
-- deterministic fallback, not as true source-event ordering.
-- ============================================================================


-- ============================================================================
-- 1. SESSION CONTEXT
-- ============================================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA CURATED;


-- ============================================================================
-- 2. CREATE COUNTRY-SPECIFIC TARGET TABLES
-- ============================================================================

-- LIKE copies the structure of the staging table, not its data.

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA
LIKE INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.CURATED.HD_MEMBERS_USA
LIKE INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.CURATED.HD_MEMBERS_PHIL
LIKE INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.CURATED.HD_MEMBERS_CAN
LIKE INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.CURATED.HD_MEMBERS_AU
LIKE INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;


-- Verify country target tables.

SHOW TABLES LIKE 'HD_MEMBERS_%'
IN SCHEMA INCUBYTE_DB.CURATED;


-- ============================================================================
-- 3. CHECK DUPLICATE MEMBER KEYS IN STAGING
-- ============================================================================

-- Expected for the supplied sample: zero rows.

SELECT
    UPPER(TRIM(MEMBER_NAME)) AS MEMBER_KEY,
    COUNT(*) AS RECORD_COUNT,
    LISTAGG(DISTINCT COUNTRY, ', ') AS COUNTRIES
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE MEMBER_NAME IS NOT NULL
  AND TRIM(MEMBER_NAME) <> ''
GROUP BY UPPER(TRIM(MEMBER_NAME))
HAVING COUNT(*) > 1
ORDER BY MEMBER_KEY;


-- ============================================================================
-- 4. CREATE LATEST MEMBER RECORD VIEW
-- ============================================================================

-- Select exactly one latest record per normalized member name.

CREATE OR REPLACE VIEW
INCUBYTE_DB.STAGING.VW_MEMBER_LATEST AS

SELECT *
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING

WHERE MEMBER_NAME IS NOT NULL
  AND TRIM(MEMBER_NAME) <> ''

QUALIFY ROW_NUMBER() OVER
(
    PARTITION BY UPPER(TRIM(MEMBER_NAME))

    ORDER BY
        INGESTION_TIMESTAMP DESC NULLS LAST,
        FILE_NAME DESC NULLS LAST,
        LINE_NUMBER DESC NULLS LAST
) = 1;


-- Verify latest-record selection.

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    COUNTRY,
    FILE_NAME,
    LINE_NUMBER,
    INGESTION_TIMESTAMP
FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST
ORDER BY UPPER(TRIM(MEMBER_NAME));


-- ============================================================================
-- 5. CREATE COUNTRY REFRESH STORED PROCEDURE
-- ============================================================================

-- Processing logic:
-- 1. Start a transaction.
-- 2. Remove members from country tables where their latest country changed.
-- 3. Merge the latest member records into the appropriate country tables.
-- 4. Commit the transaction.
-- 5. Roll back all changes if an error occurs.

CREATE OR REPLACE PROCEDURE
INCUBYTE_DB.CURATED.SP_REFRESH_COUNTRY_TABLES()

RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER

AS
$$
BEGIN

    BEGIN TRANSACTION;


    -- ------------------------------------------------------------------------
    -- 5.1 Remove members who no longer belong to India
    -- ------------------------------------------------------------------------

    DELETE FROM INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA T

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST S

        WHERE UPPER(TRIM(S.MEMBER_NAME)) =
              UPPER(TRIM(T.MEMBER_NAME))

          AND UPPER(TRIM(S.COUNTRY)) = 'IND'
    );


    -- ------------------------------------------------------------------------
    -- 5.2 Remove members who no longer belong to USA
    -- ------------------------------------------------------------------------

    DELETE FROM INCUBYTE_DB.CURATED.HD_MEMBERS_USA T

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST S

        WHERE UPPER(TRIM(S.MEMBER_NAME)) =
              UPPER(TRIM(T.MEMBER_NAME))

          AND UPPER(TRIM(S.COUNTRY)) = 'USA'
    );


    -- ------------------------------------------------------------------------
    -- 5.3 Remove members who no longer belong to Philippines
    -- ------------------------------------------------------------------------

    DELETE FROM INCUBYTE_DB.CURATED.HD_MEMBERS_PHIL T

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST S

        WHERE UPPER(TRIM(S.MEMBER_NAME)) =
              UPPER(TRIM(T.MEMBER_NAME))

          AND UPPER(TRIM(S.COUNTRY)) = 'PHIL'
    );


    -- ------------------------------------------------------------------------
    -- 5.4 Remove members who no longer belong to Canada
    -- ------------------------------------------------------------------------

    DELETE FROM INCUBYTE_DB.CURATED.HD_MEMBERS_CAN T

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST S

        WHERE UPPER(TRIM(S.MEMBER_NAME)) =
              UPPER(TRIM(T.MEMBER_NAME))

          AND UPPER(TRIM(S.COUNTRY)) = 'CAN'
    );


    -- ------------------------------------------------------------------------
    -- 5.5 Remove members who no longer belong to Australia
    -- ------------------------------------------------------------------------

    DELETE FROM INCUBYTE_DB.CURATED.HD_MEMBERS_AU T

    WHERE NOT EXISTS
    (
        SELECT 1
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST S

        WHERE UPPER(TRIM(S.MEMBER_NAME)) =
              UPPER(TRIM(T.MEMBER_NAME))

          AND UPPER(TRIM(S.COUNTRY)) = 'AU'
    );


    -- ------------------------------------------------------------------------
    -- 5.6 Merge latest India member records
    -- ------------------------------------------------------------------------

    MERGE INTO INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA T

    USING
    (
        SELECT *
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST
        WHERE UPPER(TRIM(COUNTRY)) = 'IND'
    ) S

    ON UPPER(TRIM(T.MEMBER_NAME)) =
       UPPER(TRIM(S.MEMBER_NAME))

    WHEN MATCHED THEN UPDATE SET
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
        T.AGE = S.AGE,
        T.STALE_MEMBER = S.STALE_MEMBER,
        T.FILE_NAME = S.FILE_NAME,
        T.LINE_NUMBER = S.LINE_NUMBER,
        T.INGESTION_TIMESTAMP = S.INGESTION_TIMESTAMP

    WHEN NOT MATCHED THEN INSERT
    (
        MEMBER_NAME, MEMBER_ID, ENROLLMENT_DATE,
        LAST_FLIGHT_DATE, TIER_CODE, AGENT_NAME,
        STATE, COUNTRY, POST_CODE, DOB, IS_ACTIVE,
        AGE, STALE_MEMBER, FILE_NAME, LINE_NUMBER,
        INGESTION_TIMESTAMP
    )

    VALUES
    (
        S.MEMBER_NAME, S.MEMBER_ID, S.ENROLLMENT_DATE,
        S.LAST_FLIGHT_DATE, S.TIER_CODE, S.AGENT_NAME,
        S.STATE, S.COUNTRY, S.POST_CODE, S.DOB, S.IS_ACTIVE,
        S.AGE, S.STALE_MEMBER, S.FILE_NAME, S.LINE_NUMBER,
        S.INGESTION_TIMESTAMP
    );


    -- ------------------------------------------------------------------------
    -- 5.7 Merge latest USA member records
    -- ------------------------------------------------------------------------

    MERGE INTO INCUBYTE_DB.CURATED.HD_MEMBERS_USA T

    USING
    (
        SELECT *
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST
        WHERE UPPER(TRIM(COUNTRY)) = 'USA'
    ) S

    ON UPPER(TRIM(T.MEMBER_NAME)) =
       UPPER(TRIM(S.MEMBER_NAME))

    WHEN MATCHED THEN UPDATE SET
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
        T.AGE = S.AGE,
        T.STALE_MEMBER = S.STALE_MEMBER,
        T.FILE_NAME = S.FILE_NAME,
        T.LINE_NUMBER = S.LINE_NUMBER,
        T.INGESTION_TIMESTAMP = S.INGESTION_TIMESTAMP

    WHEN NOT MATCHED THEN INSERT
    (
        MEMBER_NAME, MEMBER_ID, ENROLLMENT_DATE,
        LAST_FLIGHT_DATE, TIER_CODE, AGENT_NAME,
        STATE, COUNTRY, POST_CODE, DOB, IS_ACTIVE,
        AGE, STALE_MEMBER, FILE_NAME, LINE_NUMBER,
        INGESTION_TIMESTAMP
    )

    VALUES
    (
        S.MEMBER_NAME, S.MEMBER_ID, S.ENROLLMENT_DATE,
        S.LAST_FLIGHT_DATE, S.TIER_CODE, S.AGENT_NAME,
        S.STATE, S.COUNTRY, S.POST_CODE, S.DOB, S.IS_ACTIVE,
        S.AGE, S.STALE_MEMBER, S.FILE_NAME, S.LINE_NUMBER,
        S.INGESTION_TIMESTAMP
    );


    -- ------------------------------------------------------------------------
    -- 5.8 Merge latest Philippines member records
    -- ------------------------------------------------------------------------

    MERGE INTO INCUBYTE_DB.CURATED.HD_MEMBERS_PHIL T

    USING
    (
        SELECT *
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST
        WHERE UPPER(TRIM(COUNTRY)) = 'PHIL'
    ) S

    ON UPPER(TRIM(T.MEMBER_NAME)) =
       UPPER(TRIM(S.MEMBER_NAME))

    WHEN MATCHED THEN UPDATE SET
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
        T.AGE = S.AGE,
        T.STALE_MEMBER = S.STALE_MEMBER,
        T.FILE_NAME = S.FILE_NAME,
        T.LINE_NUMBER = S.LINE_NUMBER,
        T.INGESTION_TIMESTAMP = S.INGESTION_TIMESTAMP

    WHEN NOT MATCHED THEN INSERT
    (
        MEMBER_NAME, MEMBER_ID, ENROLLMENT_DATE,
        LAST_FLIGHT_DATE, TIER_CODE, AGENT_NAME,
        STATE, COUNTRY, POST_CODE, DOB, IS_ACTIVE,
        AGE, STALE_MEMBER, FILE_NAME, LINE_NUMBER,
        INGESTION_TIMESTAMP
    )

    VALUES
    (
        S.MEMBER_NAME, S.MEMBER_ID, S.ENROLLMENT_DATE,
        S.LAST_FLIGHT_DATE, S.TIER_CODE, S.AGENT_NAME,
        S.STATE, S.COUNTRY, S.POST_CODE, S.DOB, S.IS_ACTIVE,
        S.AGE, S.STALE_MEMBER, S.FILE_NAME, S.LINE_NUMBER,
        S.INGESTION_TIMESTAMP
    );


    -- ------------------------------------------------------------------------
    -- 5.9 Merge latest Canada member records
    -- ------------------------------------------------------------------------

    MERGE INTO INCUBYTE_DB.CURATED.HD_MEMBERS_CAN T

    USING
    (
        SELECT *
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST
        WHERE UPPER(TRIM(COUNTRY)) = 'CAN'
    ) S

    ON UPPER(TRIM(T.MEMBER_NAME)) =
       UPPER(TRIM(S.MEMBER_NAME))

    WHEN MATCHED THEN UPDATE SET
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
        T.AGE = S.AGE,
        T.STALE_MEMBER = S.STALE_MEMBER,
        T.FILE_NAME = S.FILE_NAME,
        T.LINE_NUMBER = S.LINE_NUMBER,
        T.INGESTION_TIMESTAMP = S.INGESTION_TIMESTAMP

    WHEN NOT MATCHED THEN INSERT
    (
        MEMBER_NAME, MEMBER_ID, ENROLLMENT_DATE,
        LAST_FLIGHT_DATE, TIER_CODE, AGENT_NAME,
        STATE, COUNTRY, POST_CODE, DOB, IS_ACTIVE,
        AGE, STALE_MEMBER, FILE_NAME, LINE_NUMBER,
        INGESTION_TIMESTAMP
    )

    VALUES
    (
        S.MEMBER_NAME, S.MEMBER_ID, S.ENROLLMENT_DATE,
        S.LAST_FLIGHT_DATE, S.TIER_CODE, S.AGENT_NAME,
        S.STATE, S.COUNTRY, S.POST_CODE, S.DOB, S.IS_ACTIVE,
        S.AGE, S.STALE_MEMBER, S.FILE_NAME, S.LINE_NUMBER,
        S.INGESTION_TIMESTAMP
    );


    -- ------------------------------------------------------------------------
    -- 5.10 Merge latest Australia member records
    -- ------------------------------------------------------------------------

    MERGE INTO INCUBYTE_DB.CURATED.HD_MEMBERS_AU T

    USING
    (
        SELECT *
        FROM INCUBYTE_DB.STAGING.VW_MEMBER_LATEST
        WHERE UPPER(TRIM(COUNTRY)) = 'AU'
    ) S

    ON UPPER(TRIM(T.MEMBER_NAME)) =
       UPPER(TRIM(S.MEMBER_NAME))

    WHEN MATCHED THEN UPDATE SET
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
        T.AGE = S.AGE,
        T.STALE_MEMBER = S.STALE_MEMBER,
        T.FILE_NAME = S.FILE_NAME,
        T.LINE_NUMBER = S.LINE_NUMBER,
        T.INGESTION_TIMESTAMP = S.INGESTION_TIMESTAMP

    WHEN NOT MATCHED THEN INSERT
    (
        MEMBER_NAME, MEMBER_ID, ENROLLMENT_DATE,
        LAST_FLIGHT_DATE, TIER_CODE, AGENT_NAME,
        STATE, COUNTRY, POST_CODE, DOB, IS_ACTIVE,
        AGE, STALE_MEMBER, FILE_NAME, LINE_NUMBER,
        INGESTION_TIMESTAMP
    )

    VALUES
    (
        S.MEMBER_NAME, S.MEMBER_ID, S.ENROLLMENT_DATE,
        S.LAST_FLIGHT_DATE, S.TIER_CODE, S.AGENT_NAME,
        S.STATE, S.COUNTRY, S.POST_CODE, S.DOB, S.IS_ACTIVE,
        S.AGE, S.STALE_MEMBER, S.FILE_NAME, S.LINE_NUMBER,
        S.INGESTION_TIMESTAMP
    );


    -- ------------------------------------------------------------------------
    -- 5.11 Commit country refresh
    -- ------------------------------------------------------------------------

    COMMIT;

    RETURN 'Country-wise incremental MERGE completed successfully.';

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RAISE;

END;
$$;


-- ============================================================================
-- 6. VERIFY STORED PROCEDURE
-- ============================================================================

SHOW PROCEDURES LIKE 'SP_REFRESH_COUNTRY_TABLES'
IN SCHEMA INCUBYTE_DB.CURATED;


-- ============================================================================
-- 7. EXECUTE COUNTRY REFRESH
-- ============================================================================

CALL INCUBYTE_DB.CURATED.SP_REFRESH_COUNTRY_TABLES();


-- ============================================================================
-- 8. VALIDATE COUNTRY-WISE MEMBER DISTRIBUTION
-- ============================================================================

SELECT 'INDIA' AS COUNTRY, COUNT(*) AS MEMBER_COUNT
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA

UNION ALL

SELECT 'USA', COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_USA

UNION ALL

SELECT 'PHIL', COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_PHIL

UNION ALL

SELECT 'CAN', COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_CAN

UNION ALL

SELECT 'AU', COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_AU

ORDER BY COUNTRY;


-- ============================================================================
-- 9. CHECK DUPLICATE MEMBERS ACROSS COUNTRY TABLES
-- ============================================================================

-- Expected result: zero rows.

SELECT
    UPPER(TRIM(MEMBER_NAME)) AS MEMBER_NAME_KEY,
    COUNT(*) AS COUNTRY_COUNT

FROM
(
    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_USA

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_PHIL

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_CAN

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_AU

) COUNTRY_MEMBERS

WHERE MEMBER_NAME IS NOT NULL
  AND TRIM(MEMBER_NAME) <> ''

GROUP BY UPPER(TRIM(MEMBER_NAME))

HAVING COUNT(*) > 1

ORDER BY MEMBER_NAME_KEY;


-- ============================================================================
-- 10. END OF COUNTRY TARGET TABLE SCRIPT
-- ============================================================================
