 HealthNet Intelligence Database Assignments by Oracle SQL

 Overview

This repository contains a sample Oracle SQL project for **INTELLIGENCE HEALTHNET**, a healthcare management system. It demonstrates key database concepts such as:

- Table creation and data constraints
- Referential integrity (foreign keys)
- CHECK constraints for data validation
- Compound triggers for automatic auditing
- Recursive queries for hierarchies
- Spatial queries using Oracle SDO_GEOMETRY

 Key Tables

1. PATIENT
Stores basic patient information for patient.

 2. PATIENT_MED
Stores prescriptions, doses, and treatment dates. Includes **CHECK constraints**.

 3. BILL and BILL_ITEM
Represents billing data. `BILL_ITEM` updates `BILL.TOTAL` automatically using a compound trigger.

 4. STAFF_SUPERVISOR
Represents hierarchical staff relationships. Recursive queries can find the **top supervisor**.

 5. TRIPLE
Stores ontology-like relationships (`subject`, `predicate`, `object`). Recursive queries allow reasoning over `isA` hierarchies.

 6. CLINIC and Spatial Queries
Stores clinic locations using `SDO_GEOMETRY`. Supports proximity and nearest-neighbor queries.


Active Databases: Bill Totals That Stay Correct

Syntax Feature, Description 

COMPOUND TRIGGER,
"Allows separating trigger logic into discrete timing sections (BEFORE, AFTER ROW, AFTER STATEMENT)."

AFTER EACH ROW,
"Collects the BILL_IDs affected by the DML operation (INSERT, UPDATE, or DELETE) into a global PL/SQL collection (g_bill_ids)."

AFTER STATEMENT,
"Fires once after the entire DML statement finishes. It iterates over the collected BILL_IDs, recomputes the TOTAL for each, and inserts an audit record."

RETURNING ... INTO,
Used in the UPDATE statement to capture the newly calculated TOTAL (v_new_total) directly into a variable for use in the audit logic.


CREATE OR REPLACE TRIGGER TRG_BILL_TOTAL_CMP
FOR INSERT OR UPDATE OR DELETE ON BILL_ITEM
COMPOUND TRIGGER
    TYPE t_bill_id_list IS TABLE OF BILL.ID%TYPE INDEX BY BINARY_INTEGER;
    g_bill_ids t_bill_id_list;

    AFTER EACH ROW IS
    BEGIN
        IF INSERTING OR UPDATING THEN
            g_bill_ids(:NEW.BILL_ID) := :NEW.BILL_ID;
        ELSIF DELETING THEN
            g_bill_ids(:OLD.BILL_ID) := :OLD.BILL_ID;
        END IF;
    END AFTER EACH ROW;

    AFTER STATEMENT IS
    BEGIN
            END AFTER STATEMENT;
END TRG_BILL_TOTAL_CMP;
/



Deductive Databases: Referral/Supervision Chain

Syntax Feature, Description


WITH ... AS,

Defines the CTE (named SUPERS) which includes the Anchor (starting) and Recursive members.

Anchor Member,

The non-recursive part. It selects direct relationships and establishes the starting hop count (HOPS = 1).
Recursive Member,
The part that references the CTE itself (SUPERS).

 It joins the current level (SUPERS S) to the base table (STAFF_SUPERVISOR T2) to climb one level up (S.SUP = T2.EMPLOYEE).

"INSTR(PATH, ...)",

A simple cycle guard to prevent infinite loops by checking if the next supervisor is already in the traversed PATH strin

ROW_NUMBER() OVER (...),

An analytic function used in the final query to efficiently find the record corresponding to the maximum HOPS (the end of the chain) for each employee.

WITH SUPERS (EMP, SUP, HOPS, PATH) AS (
    ...
    UNION ALL
    SELECT S.EMP, T2.SUPERVISOR, S.HOPS + 1, S.PATH || '>' || T2.SUPERVISOR
    FROM SUPERS S
    JOIN STAFF_SUPERVISOR T2 ON S.SUP = T2.EMPLOYEE
    WHERE INSTR(S.PATH, T2.SUPERVISOR) = 0
)
SELECT EMP, SUP AS TOP_SUPERVISOR, HOPS
FROM (
    SELECT EMP, SUP, HOPS,
           ROW_NUMBER() OVER (PARTITION BY EMP ORDER BY HOPS DESC) as RN
    FROM SUPERS
)
WHERE RN = 1;


Knowledge Bases: Infectious-Disease Roll-Up

Syntax Feature	Description


TRIPLE(S, P, O)
	
The standard subject-predicate-object representation for facts and ontology edges.

WITH ISA (CHILD, ANCESTOR) AS (...)	

The CTE is designed to map lower-level entities (CHILD) to all their higher-level categories (ANCESTOR) via the isA predicate.

Recursive Join Logic	

The join is structured to climb the hierarchy: ... JOIN ISA I ON T.P = 'isA' AND T.O = I.CHILD. This links a parent (T.O) to its grandparent (I.ANCESTOR) via the
recursive step.

Final Filtering	

The diagnosis fact (hasDiagnosis) is joined to the ISA closure to filter where the diagnosis's ancestor equals 'InfectiousDisease'.



WITH ISA (CHILD, ANCESTOR) AS (
  SELECT S, O FROM TRIPLE WHERE P = 'isA'   UNION ALL

  SELECT T.S, I.ANCESTOR
  FROM TRIPLE T
  JOIN ISA I ON T.P = 'isA' AND T.O = I.CHILD INFECTIOUS_PATIENTS AS (
  SELECT DISTINCT T.S
  FROM TRIPLE T
  JOIN ISA ON T.O = ISA.CHILD
  WHERE T.P = 'hasDiagnosis'
    AND ISA.ANCESTOR = 'InfectiousDisease') 
SELECT S AS PATIENT_ID FROM INFECTIOUS_PATIENTS;


Spatial Databases: Radius & Nearest-3

Syntax Feature Description  

SDO_GEOMETRY 

The Oracle datatype used to store geometry data (points, lines, polygons).

SRID 4326

Specifies the WGS 84 coordinate system, standard for GPS (Longitude/Latitude). Crucially, points must be defined as $x, y$ or (Longitude, Latitude).

SDO_WITHIN_DISTANCE

A spatial operator used in the WHERE clause to filter objects within a specified radius.

'distance=1 unit=KM'

A mandatory parameter string to define the distance value and units (Kilometers).

SDO_GEOM.SDO_DISTANCE(...)

A spatial function that calculates the shortest distance between two geometries, returning the result in the specified units.


DEFINE AMB_POINT = 'SDO_GEOMETRY(2001, 4326, SDO_POINT_TYPE(30.0600, -1.9570, NULL), NULL, NULL)';

SELECT C.ID, C.NAME,
       SDO_GEOM.SDO_DISTANCE(C.GEOM, &AMB_POINT, 0.005, 'unit=KM') AS DISTANCE_KM
FROM CLINIC C
ORDER BY DISTANCE_KM
FETCH FIRST 3 ROWS ONLY;

 Highlights

- Validates data with CHECK constraints (e.g., non-negative doses, valid date ranges)
- Demonstrates compound triggers for billing and audit automation
- Uses recursive CTEs for staff hierarchy and ontology reasoning
- Shows spatial queries using Oracle SDO_GEOMETRY
- Includes sample inserts and test queries for demonstration

This project serves as a learning resource for advanced Oracle SQL concepts in healthcare database management.
