-- ============================================================
-- FILE NAME : 01_Create_Database.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Create database, schemas and compute warehouse
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. CREATE DATABASE
-- ============================================================

CREATE DATABASE IF NOT EXISTS INCUBYTE_DB;


-- ============================================================
-- 2. CREATE SCHEMAS
-- ============================================================

CREATE SCHEMA IF NOT EXISTS INCUBYTE_DB.RAW;

CREATE SCHEMA IF NOT EXISTS INCUBYTE_DB.STAGING;

CREATE SCHEMA IF NOT EXISTS INCUBYTE_DB.CURATED;


-- ============================================================
-- 3. CREATE COMPUTE WAREHOUSE
-- ============================================================

CREATE WAREHOUSE IF NOT EXISTS INCUBYTE_WH
WITH
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE;


-- ============================================================
-- 4. SET SESSION CONTEXT
-- ============================================================

USE WAREHOUSE INCUBYTE_WH;

USE DATABASE INCUBYTE_DB;

USE SCHEMA RAW;


-- ============================================================
-- 5. VERIFY DATABASE AND SCHEMAS
-- ============================================================

SHOW DATABASES LIKE 'INCUBYTE_DB';

SHOW SCHEMAS IN DATABASE INCUBYTE_DB;


-- ============================================================
-- 6. VERIFY WAREHOUSE
-- ============================================================

SHOW WAREHOUSES LIKE 'INCUBYTE_WH';


-- ============================================================
-- END OF SCRIPT
-- ============================================================