-- =====================================================================
-- PHASE 1 & 2
-- =====================================================================

-- GGR381_Group_6_Script.sql
-- Requires psql and shp2pgsql
-- shp2pgsql creates GIST spatial indices automatically (plus one manual index, for a total of 4)
-- Format is derived from load_lec05.sql

-- Data in data package:
-- Interchange shapefile: interchanges/Interchange (EPSG:4269)
-- Road names table: roads/ORN_OFFICIAL_STREET_NAME.csv
-- Ontario Road Network (ORN) shapefile: roads/ORN_ROAD_NET_ELEMENT (EPSG:4269)
-- Municipal boundaries shapefile: municipal_bounds/Municipal_Boundary_-_Lower_and_Single_Tier (EPSG:4269)
-- Bridge conditions table: bridge_condition_open_data_2020_en.csv
-- Traffic volume table: Traffic_Volumes_1988-2024.csv

-- In psql, run the following commands:
-- \cd (path to data package folder)
-- \i (path to script)/GGR381_Group_6_Script.sql

-- Initial setup
\set ON_ERROR_STOP on
CREATE DATABASE ggr381_group_6; -- comment out if re-using
\c ggr381_group_6
CREATE EXTENSION IF NOT EXISTS postgis;

-- If re-using, start fresh
DROP TABLE IF EXISTS
  interchanges, municipal_bounds, roads, street_names,
  bridge_conditions, traffic_volume, highway_codes
  CASCADE;

-- =====================================================================
-- Highway Lookup Table
-- =====================================================================
CREATE TABLE highway_codes (
code TEXT PRIMARY KEY,
description TEXT
);
INSERT INTO highway_codes (code, description) VALUES
('401', 'Highway 401'),
('400', 'Highway 400'),
('403', 'Highway 403'),
('404', 'Highway 404'),
('410', 'Highway 410'),
('427', 'Highway 427');

-- =====================================================================
-- Load interchanges
-- =====================================================================
\! shp2pgsql -D -s 4269 -g geom -I "interchanges/Interchange.shp" interchanges > interchanges.sql
\i interchanges.sql

-- Pre-processing
-- Clean up highway references
UPDATE interchanges set highway = '401' WHERE highway = '409/401'; -- Hwy 409 is not relevant
UPDATE interchanges set highway = '400' WHERE highway = 'Hwy 400';
-- Remove irrelevant interchanges
DELETE FROM interchanges WHERE highway NOT IN ('401', '400', '403', '404', '410', '427') OR highway IS NULL;
-- Add highway constraint
-- NOTE: foreign key MUST come after delete statement, else it would probably take hours to execute
ALTER TABLE interchanges ADD CONSTRAINT highways_fk FOREIGN KEY (highway) REFERENCES highway_codes (code);

-- =====================================================================
-- Load street_names
-- =====================================================================
CREATE TABLE street_names (
event_id INTEGER,
orn_road_net_element_id INTEGER,
from_measure NUMERIC, to_measure NUMERIC,
full_street_name TEXT,
agency_name TEXT,
effective_datetime TEXT, system_datetime TEXT,
object_id INTEGER PRIMARY KEY
);
\copy street_names FROM 'roads/ORN_OFFICIAL_STREET_NAME.csv' CSV HEADER DELIMITER ';' ENCODING 'UTF8'

-- Pre-processing
-- This ORN element does not exist, remove to avoid issues
DELETE FROM street_names WHERE orn_road_net_element_id = 8162840;
-- We're classifying highways by number only for consistency, this road happens to share a number and must be removed ahead of time
DELETE FROM street_names WHERE full_street_name = '403';
-- Aggregate and rename highways for consistency
UPDATE street_names set full_street_name = '400' WHERE full_street_name IN (
'HIGHWAY 400', 'HIGHWAY 400 & 12', 'HIGHWAY 400 & 69', 'HIGHWAY 400 COLLECTOR'
);
UPDATE street_names set full_street_name = '401' WHERE full_street_name IN (
'HIGHWAY 401', 'HIGHWAY 401 & ALLEN EXPRESSWAY', 'HIGHWAY 401 & HIGHWAY 401 COLLECTOR', 'HIGHWAY 401 & YORKDALE ROAD', 'HIGHWAY 401 COLLECTOR',
'HIGHWAY 401 COLLECTOR & HIGHWAY 2A', 'HIGHWAY 401 COLLECTOR & PORT UNION ROAD'
);
UPDATE street_names set full_street_name = '403' WHERE full_street_name IN (
'HIGHWAY 403', 'HIGHWAY 403 & EGLINTON AVENUE EAST', 'HIGHWAY 403 & HIGHWAY 407', 'HIGHWAY 403 & HIGHWAY 6' -- Hwy 407 is not relevant
);
UPDATE street_names set full_street_name = '404' WHERE full_street_name IN (
'HIGHWAY 404', 'HIGHWAY 404 COLLECTOR'
);
UPDATE street_names set full_street_name = '410' WHERE full_street_name IN (
'HIGHWAY 410'
);
UPDATE street_names set full_street_name = '427' WHERE full_street_name IN (
'HIGHWAY 409 & HIGHWAY 427', 'HIGHWAY 427', 'HIGHWAY 427 COLLECTOR', 'HIGHWAY 427 COLLECTOR & THE QUEENSWAY' -- Hwy 409 is not relevant
);
-- Remove irrelevant entries
DELETE FROM street_names WHERE full_street_name NOT IN ('401', '400', '403', '404', '410', '427') OR full_street_name IS NULL;
-- Add highway constraint
-- NOTE: foreign key MUST come after delete statement, else it would probably take weeks to execute
ALTER TABLE street_names ADD CONSTRAINT highways_fk FOREIGN KEY (full_street_name) REFERENCES highway_codes (code);

-- =====================================================================
-- Load roads
-- =====================================================================
\! shp2pgsql -D -s 4269 -g geom -I "roads/ORN_ROAD_NET_ELEMENT.shp" roads > roads.sql
\i roads.sql

-- Pre-processing
-- Remove irrelevant roads (may take a minute)
DELETE FROM roads WHERE gid IN (SELECT DISTINCT r.gid FROM roads AS r LEFT JOIN street_names AS s ON r.ogf_id = s.orn_road_net_element_id WHERE s.object_id IS NULL);
-- Add foreign key to pair road geometry with street names
-- NOTE: foreign key MUST come after delete statement, else it would probably take weeks to execute
ALTER TABLE roads ADD UNIQUE (ogf_id);
ALTER TABLE street_names ADD CONSTRAINT street_name_fk FOREIGN KEY (orn_road_net_element_id) REFERENCES roads (ogf_id);

-- =====================================================================
-- Load municipal_bounds
-- =====================================================================
\! shp2pgsql -D -s 4269 -g geom -I "municipal_bounds/Municipal_Boundary_-_Lower_and_Single_Tier.shp" municipal_bounds > municipal_bounds.sql
\i municipal_bounds.sql

-- Pre-processing
-- Rename columns
ALTER TABLE municipal_bounds RENAME COLUMN municipal_ TO mun_tier;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_1 TO mun_tier_fr;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_2 TO mun_full_name;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_3 TO mun_full_name_fr;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_4 TO mun_land;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_5 TO mun_land_fr;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_6 TO mun_name_1;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_7 TO mun_name_1_fr;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_8 TO mun_name_2;
ALTER TABLE municipal_bounds RENAME COLUMN municipa_9 TO mun_name_2_fr;
ALTER TABLE municipal_bounds RENAME COLUMN upper_ti_1 TO upper_tier_name;
ALTER TABLE municipal_bounds RENAME COLUMN upper_ti_2 TO upper_tier_name_fr;
ALTER TABLE municipal_bounds RENAME COLUMN effective_ TO effective_date;
ALTER TABLE municipal_bounds RENAME COLUMN system_dat TO system_date;
-- Remove irrelevant municipalities
DELETE FROM municipal_bounds WHERE gid IN (SELECT DISTINCT m.gid FROM municipal_bounds AS m LEFT JOIN roads AS r ON ST_Intersects(m.geom, r.geom) WHERE r.gid IS NULL);

-- =====================================================================
-- Load bridge_conditions
-- =====================================================================
CREATE TABLE bridge_conditions (
id_site_number TEXT,
structure_name TEXT, french_name TEXT,
highway_name TEXT,
latitude DOUBLE PRECISION, longitude DOUBLE PRECISION,
category TEXT, subcategory TEXT,
type TEXT,
material TEXT,
year_built INTEGER,
last_major_rehab INTEGER, last_minor_rehab INTEGER,
number_of_span_cells INTEGER, span_details_m TEXT,
deck_culverts_length_m DOUBLE PRECISION,
width_total_m DOUBLE PRECISION,
region TEXT, county TEXT,
operation_status TEXT,
owner TEXT,
last_inspection_date TEXT,
current_bci DOUBLE PRECISION, bci_2020 DOUBLE PRECISION, bci_2019 DOUBLE PRECISION, bci_2018 DOUBLE PRECISION, bci_2017 DOUBLE PRECISION,
bci_2016 DOUBLE PRECISION, bci_2015 DOUBLE PRECISION, bci_2014 DOUBLE PRECISION, bci_2013 DOUBLE PRECISION, bci_2012 DOUBLE PRECISION,
bci_2011 DOUBLE PRECISION, bci_2010 TEXT, bci_2009 DOUBLE PRECISION, bci_2008 DOUBLE PRECISION, bci_2007 DOUBLE PRECISION,
bci_2006 DOUBLE PRECISION, bci_2005 DOUBLE PRECISION, bci_2004 DOUBLE PRECISION, bci_2003 DOUBLE PRECISION, bci_2002 DOUBLE PRECISION,
bci_2001 DOUBLE PRECISION, bci_2000 DOUBLE PRECISION
);
\copy bridge_conditions FROM 'bridge_condition_open_data_2020_en.csv' CSV HEADER ENCODING 'UTF8'
ALTER TABLE bridge_conditions ADD gid SERIAL PRIMARY KEY;

-- Pre-processing
-- Remove irrelevant bridges
DELETE FROM bridge_conditions WHERE highway_name NOT IN ('401', '400', '403', '404', '410', '427') OR highway_name IS NULL;
-- Clean up BCI data
UPDATE bridge_conditions SET bci_2010 = NULL WHERE bci_2010 = 'NULL';
ALTER TABLE bridge_conditions ALTER COLUMN bci_2010 TYPE DOUBLE PRECISION USING bci_2010::DOUBLE PRECISION;
-- Cast inspection date to date format
UPDATE bridge_conditions SET last_inspection_date = REPLACE(last_inspection_date, '/', ' ');
ALTER TABLE bridge_conditions ALTER COLUMN last_inspection_date TYPE DATE USING TO_DATE(last_inspection_date, 'MM DD YYYY');
-- Create geometry
ALTER TABLE bridge_conditions ADD geom GEOMETRY(Point, 4269); -- I loaded the data in ArcGIS and found NAD is more accurate than WGS here
UPDATE bridge_conditions SET geom = ST_Point(longitude, latitude, 4269); -- The raw data doesn't say which one it is anywhere (no metadata, no info on website, etc.)
CREATE INDEX ON bridge_conditions USING GIST (geom);
-- Add highway constraint
-- NOTE: foreign key MUST come after delete statement, else it would probably take hours to execute
ALTER TABLE bridge_conditions ADD CONSTRAINT highways_fk FOREIGN KEY (highway_name) REFERENCES highway_codes (code);

-- =====================================================================
-- Load traffic_volume
-- =====================================================================
CREATE TABLE traffic_volume (
lhrs INTEGER,
offset_dist DOUBLE PRECISION,
year INTEGER,
highway_number TEXT, highway_number_suffix TEXT, highway_type TEXT, -- Hwy number could be integer, but isn't (for consistency and constraint)
description TEXT,
station_number INTEGER,
region TEXT,
section_length DOUBLE PRECISION,
connection_link_length DOUBLE PRECISION,
secondary_description TEXT,
pdcs_number INTEGER, pdcs_pattern_description TEXT,
dhv_percent INTEGER, dhds_percent INTEGER, dhdshv_direction TEXT,
annual_adt TEXT, summer_adt TEXT, summer_awdt TEXT, winter_adt TEXT,
truck_percentage DOUBLE PRECISION, truck_annual_adt TEXT,
alpha_code TEXT, count_code INTEGER
);
\copy traffic_volume FROM 'Traffic_Volumes_1988-2024.csv' CSV HEADER ENCODING 'SQL_ASCII'
ALTER TABLE traffic_volume ADD gid SERIAL PRIMARY KEY;

-- Pre-processing
-- Remove irrelevant entries
DELETE FROM traffic_volume WHERE highway_number NOT IN ('401', '400', '403', '404', '410', '427') OR highway_number IS NULL;
-- Convert text ADT data to integers
UPDATE traffic_volume SET annual_adt = NULL WHERE annual_adt = 'N/A';
UPDATE traffic_volume SET annual_adt = REPLACE(annual_adt, ',', '');
ALTER TABLE traffic_volume ALTER COLUMN annual_adt TYPE INTEGER USING annual_adt::INTEGER;
UPDATE traffic_volume SET summer_adt = REPLACE(summer_adt, ',', '');
ALTER TABLE traffic_volume ALTER COLUMN summer_adt TYPE INTEGER USING summer_adt::INTEGER;
UPDATE traffic_volume SET summer_awdt = REPLACE(summer_awdt, ',', '');
ALTER TABLE traffic_volume ALTER COLUMN summer_awdt TYPE INTEGER USING summer_awdt::INTEGER;
UPDATE traffic_volume SET winter_adt = REPLACE(winter_adt, ',', '');
ALTER TABLE traffic_volume ALTER COLUMN winter_adt TYPE INTEGER USING winter_adt::INTEGER;
UPDATE traffic_volume SET truck_annual_adt = REPLACE(truck_annual_adt, ',', '');
ALTER TABLE traffic_volume ALTER COLUMN truck_annual_adt TYPE INTEGER USING truck_annual_adt::INTEGER;
-- Add highway constraint
-- NOTE: foreign key MUST come after delete statement, else it would probably take days to execute
ALTER TABLE traffic_volume ADD CONSTRAINT highways_fk FOREIGN KEY (highway_number) REFERENCES highway_codes (code);

-- =====================================================================
-- PHASE 3 & 4
-- =====================================================================

--phase3
-- 1. Poor-Condition Bridge Count by Highway
SELECT highway_name, COUNT(*) AS poor_bridge_count
FROM bridge_conditions
WHERE current_bci < 60
GROUP BY highway_name
ORDER BY poor_bridge_count DESC;

-- 2. Top-Quartile Traffic Volumes by Highway (2024)
WITH ranked_traffic AS (
  SELECT highway_number, station_number, description, annual_adt,
         NTILE(4) OVER (
           PARTITION BY highway_number
           ORDER BY annual_adt DESC
         ) AS traffic_quartile
  FROM traffic_volume
  WHERE year = 2024
    AND annual_adt IS NOT NULL
)
SELECT highway_number, station_number, description, annual_adt
FROM ranked_traffic
WHERE traffic_quartile = 1
ORDER BY highway_number, annual_adt DESC;

-- 3. Bridge Distance to Nearest Interchange 
WITH ranked_traffic AS (
  SELECT highway_number, annual_adt,
         substring(upper(description)
                   FROM $$\mIC[[:space:]-]*([0-9]{1,3}[A-Z]?)\M$$) AS exit_number,
         NTILE(4) OVER (PARTITION BY highway_number ORDER BY annual_adt DESC) AS traffic_quartile
  FROM traffic_volume
  WHERE year = 2024 AND annual_adt IS NOT NULL
)
SELECT b.gid, b.structure_name, b.highway_name, b.current_bci,
       n.exit AS nearest_exit, t.annual_adt,
       ROUND(n.distance_m::numeric, 0) AS nearest_interchange_m
FROM bridge_conditions b
CROSS JOIN LATERAL (
  SELECT i.exit,
         ST_Distance(b.geom::geography, i.geom::geography) AS distance_m
  FROM interchanges i
  WHERE i.highway = b.highway_name
    AND i.geom IS NOT NULL
  ORDER BY distance_m
  LIMIT 1
) n
JOIN ranked_traffic t
  ON t.highway_number = b.highway_name
 AND t.exit_number = upper(trim(n.exit))
 AND t.traffic_quartile = 1
WHERE b.highway_name IN ('400','401','403','404','410','427')
  AND b.current_bci < 60
ORDER BY nearest_interchange_m;

-- 4. Bridge Counts by Municipality
SELECT m.mun_full_name AS municipality,
       COUNT(*) AS total_bridges,
       COUNT(*) FILTER (WHERE b.current_bci < 60) AS poor_condition_bridges
FROM bridge_conditions b
JOIN municipal_bounds m ON ST_Within(b.geom, m.geom)
WHERE b.highway_name IN ('400', '401', '403', '404', '410', '427')
GROUP BY m.mun_full_name
ORDER BY poor_condition_bridges DESC, municipality;

-- 5. Poor-Condition Bridges Within 1 km of an Interchange
SELECT b.highway_name,
       COUNT(DISTINCT b.gid) AS poor_bridges_within_1km
FROM bridge_conditions b
JOIN interchanges i
  ON i.highway = b.highway_name
 AND ST_DWithin(b.geom::geography, i.geom::geography, 1000)
WHERE b.highway_name IN ('400', '401', '403', '404', '410', '427')
  AND b.current_bci < 60
GROUP BY b.highway_name
ORDER BY poor_bridges_within_1km DESC, b.highway_name;

-- 6. Bridge Condition Near and Far from Interchanges by Municipality
WITH bridge_groups AS (
  SELECT m.mun_full_name AS municipality,
         b.current_bci,
         CASE
           WHEN nearest.distance_m <= 1000 THEN 'Within 1 km'
           ELSE 'Beyond 1 km'
         END AS distance_group
  FROM bridge_conditions b
  JOIN municipal_bounds m ON ST_Within(b.geom, m.geom)
  CROSS JOIN LATERAL (
    SELECT MIN(ST_Distance(b.geom::geography, i.geom::geography)) AS distance_m
    FROM interchanges i
    WHERE i.highway = b.highway_name
      AND i.geom IS NOT NULL
  ) nearest
  WHERE b.highway_name IN ('400', '401', '403', '404', '410', '427')
    AND b.current_bci IS NOT NULL
    AND nearest.distance_m IS NOT NULL
)
SELECT municipality,
       distance_group,
       COUNT(*) AS bridges_with_bci,
       COUNT(*) FILTER (WHERE current_bci < 60) AS poor_condition_bridges,
       ROUND(100.0 * COUNT(*) FILTER (WHERE current_bci < 60)
             / COUNT(*), 1) AS poor_condition_pct
FROM bridge_groups
GROUP BY municipality, distance_group
ORDER BY municipality, distance_group DESC;

-- 7. Median Distance to the Nearest Interchange by Region
WITH bridge_distances AS (
  SELECT COALESCE(NULLIF(TRIM(m.upper_tier_name), ''), m.mun_full_name) AS region,
         b.current_bci,
         nearest.distance_m
  FROM bridge_conditions b
  JOIN municipal_bounds m ON ST_Within(b.geom, m.geom)
  CROSS JOIN LATERAL (
    SELECT MIN(ST_Distance(b.geom::geography, i.geom::geography)) AS distance_m
    FROM interchanges i
    WHERE i.highway = b.highway_name
      AND i.geom IS NOT NULL
  ) nearest
  WHERE b.highway_name IN ('400', '401', '403', '404', '410', '427')
    AND b.current_bci IS NOT NULL
    AND nearest.distance_m IS NOT NULL
)
SELECT region,
       COUNT(*) FILTER (WHERE current_bci < 60) AS poor_condition_bridges,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY distance_m)
              FILTER (WHERE current_bci < 60))::numeric, 1) AS poor_bridge_median_m,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY distance_m)
              FILTER (WHERE current_bci >= 60))::numeric, 1) AS other_bridge_median_m
FROM bridge_distances
GROUP BY region
ORDER BY poor_condition_bridges DESC, region;

-- 8. Poor-Condition Bridges Near High-Traffic Exits by Municipality
WITH ranked_traffic AS (
  SELECT highway_number,
         substring(upper(description)
                   FROM $$\mIC[[:space:]-]*([0-9]{1,3}[A-Z]?)\M$$) AS exit_number,
         ntile(4) OVER (
           PARTITION BY highway_number ORDER BY annual_adt DESC, gid
         ) AS traffic_quartile
  FROM traffic_volume
  WHERE year = 2024 AND annual_adt IS NOT NULL
),
interchange_exits AS (
  SELECT gid, highway, upper(trim(exit)) AS exit_number, geom,
         count(*) OVER (
           PARTITION BY highway, upper(trim(exit))
         ) AS exit_count
  FROM interchanges
  WHERE geom IS NOT NULL
)
SELECT m.mun_full_name AS municipality,
       count(DISTINCT b.gid) AS nearby_bridges_with_bci,
       count(DISTINCT b.gid) FILTER (WHERE b.current_bci < 60)
         AS poor_condition_bridges
FROM bridge_conditions b
JOIN municipal_bounds m ON ST_Within(b.geom, m.geom)
JOIN LATERAL (
  SELECT i.exit_number, i.exit_count,
         ST_Distance(b.geom::geography, i.geom::geography) AS distance_m
  FROM interchange_exits i
  WHERE i.highway = b.highway_name
  ORDER BY distance_m, i.gid
  LIMIT 1
) nearest ON nearest.distance_m <= 1000
WHERE b.highway_name IN ('400', '401', '403', '404', '410', '427')
  AND b.current_bci IS NOT NULL
  AND nearest.exit_count = 1
  AND EXISTS (
    SELECT 1
    FROM ranked_traffic t
    WHERE t.highway_number = b.highway_name
      AND t.exit_number = nearest.exit_number
      AND t.traffic_quartile = 1
  )
GROUP BY m.mun_full_name
ORDER BY poor_condition_bridges DESC, municipality;

-- Query 9: Highway Segments Within Municipal Boundaries
SELECT
    m.mun_full_name AS municipality,
    s.full_street_name AS highway_name,
    COUNT(DISTINCT r.gid) AS highway_segments
FROM roads r
JOIN street_names s
    ON r.ogf_id = s.orn_road_net_element_id
JOIN municipal_bounds m
    ON ST_Contains(m.geom, r.geom)
WHERE s.full_street_name ~
    '(^|[^0-9])(400|401|403|404|410|427)([^0-9]|$)'
GROUP BY
    m.mun_full_name,
    s.full_street_name
ORDER BY
    municipality,
    highway_name;