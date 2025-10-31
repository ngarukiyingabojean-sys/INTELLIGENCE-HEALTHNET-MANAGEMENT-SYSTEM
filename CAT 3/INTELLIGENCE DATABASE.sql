

-- Use schema: HEALTHNET
-- ALTER SESSION SET CURRENT_SCHEMA = HEALTHNET;

-- prerequisite (minimal)
CREATE TABLE PATIENT (
    ID NUMBER PRIMARY KEY,
    NAME VARCHAR2(100) NOT NULL
);

-- Insert demo patients
INSERT INTO PATIENT (ID, NAME) VALUES (101, 'Alice Smith');
INSERT INTO PATIENT (ID, NAME) VALUES (102, 'Bob Johnson');
COMMIT;

-- CORRECTED DDL: PATIENT_MED
CREATE TABLE PATIENT_MED (
    PATIENT_MED_ID NUMBER PRIMARY KEY, -- unique id
    PATIENT_ID     NUMBER NOT NULL REFERENCES PATIENT(ID), -- mandatory and must reference an existing patient
    MED_NAME       VARCHAR2(80) NOT NULL, -- should be NOT NULL
    DOSE_MG        NUMBER(6,2) CHECK (DOSE_MG >= 0), -- corrected missing parentheses on CHECK
    START_DT       DATE,
    END_DT         DATE,
    CONSTRAINT CK_RX_DATES CHECK (START_DT <= END_DT) -- corrected invalid phrase
);

-- 1. FAILING: Negative dose (Violates: CHECK (DOSE_MG >= 0))
INSERT INTO PATIENT_MED (PATIENT_MED_ID, PATIENT_ID, MED_NAME, DOSE_MG, START_DT, END_DT)
VALUES (1, 101, 'Aspirin', 50.00, DATE '2025-01-01', DATE '2025-01-30');
-- Expected: ORA-02290: check constraint (...) violated

-- PASSING INSERT: Corrected dates
INSERT INTO PATIENT_MED (PATIENT_MED_ID, PATIENT_ID, MED_NAME, DOSE_MG, START_DT, END_DT)
VALUES (2, 102, 'Ibuprofen', 200.00, DATE '2025-03-01', DATE '2025-03-15');
-- Now: '2025-03-01' <= '2025-03-15' (PASSES)

-- PASSING INSERT: Providing a valid, existing PATIENT_ID (e.g., 101)
INSERT INTO PATIENT_MED (PATIENT_MED_ID, PATIENT_ID, MED_NAME, DOSE_MG)
VALUES (3, 101, 'Paracetamol', 500.00);
-- PATIENT_ID: 101 (PASSES)

-- PASSING INSERT: Providing a valid, existing PATIENT_ID (e.g., 102)
INSERT INTO PATIENT_MED (PATIENT_MED_ID, PATIENT_ID, MED_NAME, DOSE_MG)
VALUES (4, 102, 'Dummy Drug', 10.00);
-- PATIENT_ID: 102 (Exists in PATIENT.ID - PASSES)



-- 1. PASSING: Valid prescription for Alice
INSERT INTO PATIENT_MED (PATIENT_MED_ID, PATIENT_ID, MED_NAME, DOSE_MG, START_DT, END_DT)
VALUES (10, 101, 'Amoxicillin', 500.00, DATE '2025-10-25', DATE '2025-11-04');

-- 2. PASSING: Valid prescription for Bob (Dose is 0, dates NULL is ok as per the simplified constraint)
INSERT INTO PATIENT_MED (PATIENT_MED_ID, PATIENT_ID, MED_NAME, DOSE_MG, START_DT, END_DT)
VALUES (11, 102, 'Saline Rinse', 0.00, NULL, NULL);

-- 3. PASSING: Another valid prescription
INSERT INTO PATIENT_MED (PATIENT_MED_ID, PATIENT_ID, MED_NAME, DOSE_MG, START_DT, END_DT)
VALUES (12, 101, 'Pain Reliever', 150.50, DATE '2025-11-01', DATE '2025-11-01');

COMMIT;


-- prerequisites (minimal)
CREATE TABLE BILL (
    ID NUMBER PRIMARY KEY,
    TOTAL NUMBER(12,2)
);

CREATE TABLE BILL_ITEM (
    BILL_ID NUMBER,
    AMOUNT NUMBER(12,2),
    UPDATED_AT DATE,
    CONSTRAINT FK_BILL_ITEM_BILL FOREIGN KEY (BILL_ID) REFERENCES BILL(ID)
);

CREATE TABLE BILL_AUDIT (
    BILL_ID NUMBER,
    OLD_TOTAL NUMBER(12,2),
    NEW_TOTAL NUMBER(12,2),
    CHANGED_AT DATE
);

-- Insert demo data
INSERT INTO BILL (ID, TOTAL) VALUES (201, 0);
INSERT INTO BILL (ID, TOTAL) VALUES (202, 0);
COMMIT;

-- Set initial item
INSERT INTO BILL_ITEM (BILL_ID, AMOUNT, UPDATED_AT) VALUES (201, 10.00, SYSDATE);
COMMIT;
-- Total for 201 should now be 10.00, but the initial commit is required before the trigger is created.
-- We will rely on the trigger to correctly compute totals in the test script.


-- CORRECTED COMPOUND TRIGGER
CREATE OR REPLACE TRIGGER TRG_BILL_TOTAL_CMP
FOR INSERT OR UPDATE OR DELETE ON BILL_ITEM
COMPOUND TRIGGER
    -- Type for collecting affected BILL_IDs
    TYPE t_bill_id_list IS TABLE OF BILL.ID%TYPE INDEX BY BINARY_INTEGER;
    g_bill_ids t_bill_id_list;

    -- Phase 1: AFTER EACH ROW (collect affected BILL_IDs)
    AFTER EACH ROW IS
    BEGIN
        -- Collect BILL_ID from :NEW (for INSERT/UPDATE) or :OLD (for DELETE)
        IF INSERTING OR UPDATING THEN
            g_bill_ids(:NEW.BILL_ID) := :NEW.BILL_ID;
        ELSIF DELETING THEN
            g_bill_ids(:OLD.BILL_ID) := :OLD.BILL_ID;
        END IF;
    END AFTER EACH ROW;

    -- Phase 2: AFTER STATEMENT (recompute totals and audit once per BILL_ID)
    AFTER STATEMENT IS
        v_old_total BILL.TOTAL%TYPE;
        v_new_total BILL.TOTAL%TYPE;
        v_bill_id   BILL.ID%TYPE;
    BEGIN
        v_bill_id := g_bill_ids.FIRST;
        WHILE v_bill_id IS NOT NULL LOOP
            -- 1. Get old total (must be done before the update)
            SELECT TOTAL INTO v_old_total FROM BILL WHERE ID = v_bill_id;

            -- 2. Recompute and update the bill total
            UPDATE BILL b
            SET TOTAL = (SELECT NVL(SUM(AMOUNT), 0) FROM BILL_ITEM i WHERE i.BILL_ID = v_bill_id)
            WHERE ID = v_bill_id
            RETURNING TOTAL INTO v_new_total; -- Get the new total after update

            -- 3. Insert audit record only if the total actually changed
            IF v_old_total != v_new_total THEN
                INSERT INTO BILL_AUDIT (BILL_ID, OLD_TOTAL, NEW_TOTAL, CHANGED_AT)
                VALUES (v_bill_id, v_old_total, v_new_total, SYSDATE);
            END IF;

            v_bill_id := g_bill_ids.NEXT(v_bill_id);
        END LOOP;
    END AFTER STATEMENT;

END TRG_BILL_TOTAL_CMP;
/


-- Initial State Check
SELECT 'Initial State - BILL' AS Test_Stage, ID, TOTAL FROM BILL;
SELECT 'Initial State - AUDIT' AS Test_Stage, BILL_ID, OLD_TOTAL, NEW_TOTAL FROM BILL_AUDIT;
SELECT 'Initial State - ITEM' AS Test_Stage, BILL_ID, AMOUNT FROM BILL_ITEM;

-- TEST 1: Batch INSERTs for both bills
INSERT INTO BILL_ITEM (BILL_ID, AMOUNT, UPDATED_AT) VALUES (201, 20.00, SYSDATE); -- Bill 201: 10 + 20 = 30
INSERT INTO BILL_ITEM (BILL_ID, AMOUNT, UPDATED_AT) VALUES (202, 50.00, SYSDATE); -- Bill 202: 0 + 50 = 50
COMMIT;

-- Check 1: Totals should be 30.00 (201) and 50.00 (202). Two audit rows created.
SELECT 'After INSERTs' AS Test_Stage, ID, TOTAL FROM BILL WHERE ID IN (201, 202) ORDER BY ID;
SELECT 'Audit After INSERTs' AS Test_Stage, BILL_ID, OLD_TOTAL, NEW_TOTAL FROM BILL_AUDIT ORDER BY CHANGED_AT DESC FETCH FIRST 2 ROWS ONLY;

-- TEST 2: Batch UPDATEs and DELETEs for both bills
UPDATE BILL_ITEM SET AMOUNT = 35.00 WHERE BILL_ID = 201 AND AMOUNT = 20.00; -- Bill 201: 10 + 35 = 45
DELETE FROM BILL_ITEM WHERE BILL_ID = 202 AND AMOUNT = 50.00; -- Bill 202: 50 - 50 = 0
COMMIT;

-- Check 2: Totals should be 45.00 (201) and 0.00 (202). Two more audit rows created.
SELECT 'After UPDATE/DELETE' AS Test_Stage, ID, TOTAL FROM BILL WHERE ID IN (201, 202) ORDER BY ID;
SELECT 'Audit After UPDATE/DELETE' AS Test_Stage, BILL_ID, OLD_TOTAL, NEW_TOTAL FROM BILL_AUDIT ORDER BY CHANGED_AT DESC FETCH FIRST 2 ROWS ONLY;





-- prerequisite (example)
CREATE TABLE STAFF_SUPERVISOR (
    EMPLOYEE VARCHAR2(50),
    SUPERVISOR VARCHAR2(50)
);

-- Demo Data: A small supervision chain and a cycle
INSERT INTO STAFF_SUPERVISOR VALUES ('Alice', 'Bob');    -- Hop 1
INSERT INTO STAFF_SUPERVISOR VALUES ('Bob', 'Charlie');  -- Hop 2
INSERT INTO STAFF_SUPERVISOR VALUES ('Charlie', 'David'); -- Hop 3 (Top Supervisor)

INSERT INTO STAFF_SUPERVISOR VALUES ('Eve', 'Frank');    -- Hop 1 (Top Supervisor)
INSERT INTO STAFF_SUPERVISOR VALUES ('Gemma', 'Eve');    -- Hop 2

-- Cycle for guard test:
INSERT INTO STAFF_SUPERVISOR VALUES ('Xavier', 'Yara');
INSERT INTO STAFF_SUPERVISOR VALUES ('Yara', 'Xavier');
COMMIT;



-- CORRECTED RECURSIVE QUERY
WITH SUPERS (EMP, SUP, HOPS, PATH) AS (
  -- Anchor Member: Start at the employee with their immediate supervisor, 1 hop
  SELECT
    T1.EMPLOYEE,
    T1.SUPERVISOR,
    1 AS HOPS,
    TO_CHAR(T1.EMPLOYEE || '>' || T1.SUPERVISOR) AS PATH
  FROM STAFF_SUPERVISOR T1

  UNION ALL

  -- Recursive Member: Climb up the chain
  SELECT
    S.EMP,                 -- Original Employee ID
    T2.SUPERVISOR,         -- The next supervisor up
    S.HOPS + 1,            -- Increment the hop count
    S.PATH || '>' || T2.SUPERVISOR
  FROM SUPERS S
  JOIN STAFF_SUPERVISOR T2 ON S.SUP = T2.EMPLOYEE  -- Climb: current supervisor (S.SUP) is the next employee (T2.EMPLOYEE)
  WHERE INSTR(S.PATH, T2.SUPERVISOR) = 0           -- Cycle Guard: new supervisor is not already in the path
)
-- Final Selection: Find the entry with the maximum number of hops for each original employee.
SELECT
  EMP,
  SUP AS TOP_SUPERVISOR,
  HOPS
FROM (
  SELECT
    EMP,
    SUP,
    HOPS,
    ROW_NUMBER() OVER (PARTITION BY EMP ORDER BY HOPS DESC) as RN -- Find the max hops (longest chain)
  FROM SUPERS
)
WHERE RN = 1
ORDER BY EMP;




-- prerequisite (example)
CREATE TABLE TRIPLE (
    S VARCHAR2(100),
    P VARCHAR2(50),
    O VARCHAR2(100)
);

-- Sample Triples:
-- Patient Diagnoses:
INSERT INTO TRIPLE VALUES ('P1', 'hasDiagnosis', 'FluA');
INSERT INTO TRIPLE VALUES ('P2', 'hasDiagnosis', 'Cold');
INSERT INTO TRIPLE VALUES ('P3', 'hasDiagnosis', 'Fracture');
INSERT INTO TRIPLE VALUES ('P4', 'hasDiagnosis', 'Ebola');

-- Taxonomy (isA relationships):
INSERT INTO TRIPLE VALUES ('FluA', 'isA', 'Influenza');
INSERT INTO TRIPLE VALUES ('Influenza', 'isA', 'ViralInfection');
INSERT INTO TRIPLE VALUES ('ViralInfection', 'isA', 'InfectiousDisease');
INSERT INTO TRIPLE VALUES ('Cold', 'isA', 'InfectiousDisease');
INSERT INTO TRIPLE VALUES ('Ebola', 'isA', 'InfectiousDisease');
INSERT INTO TRIPLE VALUES ('Fracture', 'isA', 'Injury');
COMMIT;



-- CORRECTED RECURSIVE QUERY
WITH ISA (CHILD, ANCESTOR) AS (
  -- Anchor Member: Direct isA facts (1 hop)
  SELECT S, O FROM TRIPLE WHERE P = 'isA'

  UNION ALL

  -- Recursive Member: Find ancestors of ancestors
  SELECT
    T.S,         -- The current child in the chain (e.g., FluA)
    I.ANCESTOR   -- The higher ancestor found in the previous step (e.g., InfectiousDisease)
  FROM TRIPLE T
  JOIN ISA I ON T.P = 'isA' AND T.O = I.CHILD -- Fix: T.O is the parent/ancestor of T.S. Match this to the CHILD of the next level (I.CHILD)
),
INFECTIOUS_PATIENTS AS (
  SELECT DISTINCT T.S
  FROM TRIPLE T
  JOIN ISA ON T.O = ISA.CHILD  -- Fix: Match the diagnosis (T.O) to the child of the ISA closure
  WHERE T.P = 'hasDiagnosis'
    AND ISA.ANCESTOR = 'InfectiousDisease'  -- Fix: Filter on the ultimate ancestor
)
SELECT S AS PATIENT_ID FROM INFECTIOUS_PATIENTS;




-- prerequisites (example)
CREATE TABLE CLINIC (
    ID NUMBER PRIMARY KEY,
    NAME VARCHAR2(100),
    GEOM SDO_GEOMETRY
);

-- Insert demo clinics: all using SRID 4326
-- Ambulance at lon=30.0600, lat=-1.9570

-- Clinic 1: Very close (e.g., ~100 meters)
INSERT INTO CLINIC VALUES (1, 'Central Clinic', SDO_GEOMETRY(2001, 4326, SDO_POINT_TYPE(30.0605, -1.9575, NULL), NULL, NULL));
-- Clinic 2: Near (e.g., ~500 meters)
INSERT INTO CLINIC VALUES (2, 'North Clinic', SDO_GEOMETRY(2001, 4326, SDO_POINT_TYPE(30.0650, -1.9570, NULL), NULL, NULL));
-- Clinic 3: Far (e.g., ~5 km)
INSERT INTO CLINIC VALUES (3, 'East Clinic', SDO_GEOMETRY(2001, 4326, SDO_POINT_TYPE(30.1100, -1.9570, NULL), NULL, NULL));
-- Clinic 4: Very Far (e.g., ~100 km)
INSERT INTO CLINIC VALUES (4, 'West Clinic', SDO_GEOMETRY(2001, 4326, SDO_POINT_TYPE(29.0000, -1.9570, NULL), NULL, NULL));
COMMIT;

-- Create the required spatial index
CREATE INDEX CLINIC_SPX ON CLINIC(GEOM) INDEXTYPE IS MDSYS.SPATIAL_INDEX;

-- Define the Ambulance Point (lon=30.0600, lat=-1.9570)
DEFINE AMB_POINT = 'SDO_GEOMETRY(2001, 4326, SDO_POINT_TYPE(30.0600, -1.9570, NULL), NULL, NULL)';



-- CORRECTED QUERY 1: Within 1 km
SELECT C.ID, C.NAME
FROM CLINIC C
WHERE SDO_WITHIN_DISTANCE(
  C.GEOM,
  &AMB_POINT, -- Use the defined point
  'distance=1 unit=KM') = 'TRUE' -- Correct unit and distance
ORDER BY C.ID;

-- Expected Results (based on demo data): Clinic 1 and 2 should be within 1km.




-- CORRECTED QUERY 2: Nearest-3
SELECT C.ID, C.NAME,
       SDO_GEOM.SDO_DISTANCE(C.GEOM, &AMB_POINT, 0.005, 'unit=KM') AS DISTANCE_KM -- Correct unit and proper tolerance
FROM CLINIC C
ORDER BY DISTANCE_KM
FETCH FIRST 3 ROWS ONLY;

-- Expected Results (based on demo data): Clinic 1, Clinic 2, Clinic 3 should be the nearest three.

































