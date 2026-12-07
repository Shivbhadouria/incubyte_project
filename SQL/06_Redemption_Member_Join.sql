-- ============================================================
-- FILE NAME : 06_Redemption_Member_Join.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Join redemption transactions with member profiles,
--             validate redemption data and quarantine invalid
--             or unmatched records.
-- DATABASE  : INCUBYTE_DB
-- SCHEMAS   : STAGING, RAW
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA STAGING;


-- ============================================================
-- 2. JOIN REDEMPTIONS WITH MEMBER PROFILES
-- ============================================================

SELECT
    R.MEMBER_ID,
    M.MEMBER_NAME,
    M.COUNTRY,
    R.FEED_DATE,
    R.REDEMPTION_ID,
    R.TXN_DATE,
    R.PARTNER,
    R.MILES_REDEEMED,
    R.STATUS,

    CASE
        WHEN M.MEMBER_ID IS NOT NULL THEN 'MATCHED'
        ELSE 'UNMATCHED'
    END AS MEMBER_MATCH_STATUS

FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING AS R

LEFT JOIN INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING AS M
    ON TRIM(R.MEMBER_ID) = TRIM(M.MEMBER_ID)

ORDER BY R.TXN_DATE;


-- ============================================================
-- 3. VALIDATE REDEMPTION DATA QUALITY
-- ============================================================

SELECT
    REDEMPTION_ID,
    MEMBER_ID,
    MILES_REDEEMED,
    STATUS,

    CASE
        WHEN REDEMPTION_ID IS NULL
             OR TRIM(REDEMPTION_ID) = ''
            THEN 'MISSING_TRANSACTION_ID'

        WHEN MEMBER_ID IS NULL
             OR TRIM(MEMBER_ID) = ''
            THEN 'MISSING_MEMBER_ID'

        WHEN MILES_REDEEMED IS NULL
             OR MILES_REDEEMED < 0
            THEN 'INVALID_MILES'

        WHEN STATUS IS NULL
             OR UPPER(TRIM(STATUS)) NOT IN ('COMPLETED', 'PENDING')
            THEN 'INVALID_STATUS'

        ELSE 'VALID'
    END AS VALIDATION_STATUS

FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING;


-- ============================================================
-- 4. CHECK DUPLICATE REDEMPTION TRANSACTION IDs
-- ============================================================

SELECT
    REDEMPTION_ID,
    COUNT(*) AS RECORD_COUNT

FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING

GROUP BY REDEMPTION_ID

HAVING COUNT(*) > 1;


-- ============================================================
-- 5. CREATE REDEMPTION QUARANTINE TABLE
-- ============================================================

CREATE TABLE IF NOT EXISTS INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE (
    MEMBER_ID           VARCHAR(50),
    FEED_DATE           DATE,
    REDEMPTION_ID       VARCHAR(100),
    TXN_DATE            DATE,
    PARTNER             VARCHAR(255),
    MILES_REDEEMED      NUMBER,
    STATUS              VARCHAR(50),
    INGESTION_TIMESTAMP TIMESTAMP_NTZ,
    ERROR_REASON        VARCHAR(500),
    QUARANTINE_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);


-- ============================================================
-- 6. QUARANTINE INVALID REDEMPTION RECORDS
-- ============================================================

INSERT INTO INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE (
    MEMBER_ID,
    FEED_DATE,
    REDEMPTION_ID,
    TXN_DATE,
    PARTNER,
    MILES_REDEEMED,
    STATUS,
    INGESTION_TIMESTAMP,
    ERROR_REASON
)

SELECT
    R.MEMBER_ID,
    R.FEED_DATE,
    R.REDEMPTION_ID,
    R.TXN_DATE,
    R.PARTNER,
    R.MILES_REDEEMED,
    R.STATUS,
    R.INGESTION_TIMESTAMP,

    CONCAT_WS(
        ' | ',

        IFF(
            R.REDEMPTION_ID IS NULL
            OR TRIM(R.REDEMPTION_ID) = '',
            'MISSING_TRANSACTION_ID',
            NULL
        ),

        IFF(
            R.MEMBER_ID IS NULL
            OR TRIM(R.MEMBER_ID) = '',
            'MISSING_MEMBER_ID',
            NULL
        ),

        IFF(
            R.MILES_REDEEMED IS NULL
            OR R.MILES_REDEEMED < 0,
            'INVALID_MILES',
            NULL
        ),

        IFF(
            R.STATUS IS NULL
            OR UPPER(TRIM(R.STATUS)) NOT IN ('COMPLETED', 'PENDING'),
            'INVALID_STATUS',
            NULL
        )
    ) AS ERROR_REASON

FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING AS R

WHERE
       R.REDEMPTION_ID IS NULL
    OR TRIM(R.REDEMPTION_ID) = ''

    OR R.MEMBER_ID IS NULL
    OR TRIM(R.MEMBER_ID) = ''

    OR R.MILES_REDEEMED IS NULL
    OR R.MILES_REDEEMED < 0

    OR R.STATUS IS NULL
    OR UPPER(TRIM(R.STATUS)) NOT IN ('COMPLETED', 'PENDING')

    -- Prevent repeated quarantine entries on reruns.
    AND NOT EXISTS (
        SELECT 1
        FROM INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE AS Q
        WHERE
            EQUAL_NULL(Q.REDEMPTION_ID, R.REDEMPTION_ID)
            AND Q.ERROR_REASON = CONCAT_WS(
                ' | ',
                IFF(
                    R.REDEMPTION_ID IS NULL
                    OR TRIM(R.REDEMPTION_ID) = '',
                    'MISSING_TRANSACTION_ID',
                    NULL
                ),
                IFF(
                    R.MEMBER_ID IS NULL
                    OR TRIM(R.MEMBER_ID) = '',
                    'MISSING_MEMBER_ID',
                    NULL
                ),
                IFF(
                    R.MILES_REDEEMED IS NULL
                    OR R.MILES_REDEEMED < 0,
                    'INVALID_MILES',
                    NULL
                ),
                IFF(
                    R.STATUS IS NULL
                    OR UPPER(TRIM(R.STATUS)) NOT IN ('COMPLETED', 'PENDING'),
                    'INVALID_STATUS',
                    NULL
                )
            )
    );


-- ============================================================
-- 7. VERIFY INVALID RECORDS IN QUARANTINE
-- ============================================================

SELECT
    MEMBER_ID,
    REDEMPTION_ID,
    MILES_REDEEMED,
    STATUS,
    ERROR_REASON,
    QUARANTINE_TIMESTAMP

FROM INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE

ORDER BY QUARANTINE_TIMESTAMP DESC;


-- ============================================================
-- 8. QUARANTINE REDEMPTIONS WITH UNMATCHED MEMBERS
-- ============================================================

INSERT INTO INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE (
    MEMBER_ID,
    FEED_DATE,
    REDEMPTION_ID,
    TXN_DATE,
    PARTNER,
    MILES_REDEEMED,
    STATUS,
    INGESTION_TIMESTAMP,
    ERROR_REASON
)

SELECT
    R.MEMBER_ID,
    R.FEED_DATE,
    R.REDEMPTION_ID,
    R.TXN_DATE,
    R.PARTNER,
    R.MILES_REDEEMED,
    R.STATUS,
    R.INGESTION_TIMESTAMP,
    'MEMBER_NOT_FOUND' AS ERROR_REASON

FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING AS R

LEFT JOIN INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING AS M
    ON TRIM(R.MEMBER_ID) = TRIM(M.MEMBER_ID)

WHERE M.MEMBER_ID IS NULL

-- Avoid duplicate unmatched-member quarantine entries.
AND NOT EXISTS (
    SELECT 1
    FROM INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE AS Q
    WHERE
        EQUAL_NULL(Q.REDEMPTION_ID, R.REDEMPTION_ID)
        AND Q.ERROR_REASON = 'MEMBER_NOT_FOUND'
);


-- ============================================================
-- 9. VERIFY UNMATCHED-MEMBER QUARANTINE
-- ============================================================

SELECT
    MEMBER_ID,
    REDEMPTION_ID,
    ERROR_REASON,
    QUARANTINE_TIMESTAMP

FROM INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE

WHERE ERROR_REASON = 'MEMBER_NOT_FOUND'

ORDER BY QUARANTINE_TIMESTAMP DESC;


-- ============================================================
-- 10. FINAL REDEMPTION VALIDATION SUMMARY
-- ============================================================

SELECT
    COUNT(*) AS TOTAL_QUARANTINED_RECORDS,

    COUNT_IF(ERROR_REASON <> 'MEMBER_NOT_FOUND')
        AS INVALID_DATA_RECORDS,

    COUNT_IF(ERROR_REASON = 'MEMBER_NOT_FOUND')
        AS UNMATCHED_MEMBER_RECORDS

FROM INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE;


-- ============================================================
-- END OF SCRIPT
-- ============================================================