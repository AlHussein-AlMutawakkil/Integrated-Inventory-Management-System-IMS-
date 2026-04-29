
  CREATE TABLE "IMS_DOCUMENT_LINES" 
   (	"LINE_ID" NUMBER(10,0), 
	"DOC_ID" NUMBER(10,0) NOT NULL ENABLE, 
	"LINE_NUMBER" NUMBER(5,0), 
	"ITEM_ID" NUMBER(10,0) NOT NULL ENABLE, 
	"QUANTITY" NUMBER(10,2) NOT NULL ENABLE, 
	"UOM_ID" NUMBER(10,0) NOT NULL ENABLE, 
	"BASE_QUANTITY" NUMBER(10,2) NOT NULL ENABLE, 
	"UNIT_COST" NUMBER(10,2), 
	"TOTAL_COST" NUMBER(10,2), 
	"LOT_NUMBER" VARCHAR2(50), 
	"EXPIRATION_DATE" DATE, 
	"NOTES" VARCHAR2(500), 
	"CREATION_DATE" DATE DEFAULT SYSDATE, 
	"LAST_UPDATE_DATE" DATE, 
	"CREATED_BY" NUMBER(10,0), 
	"UPDATED_BY" NUMBER(10,0), 
	"DEPARTMENT_ID" NUMBER, 
	 PRIMARY KEY ("LINE_ID")
  USING INDEX  ENABLE, 
	 CONSTRAINT "UK_IMS_DOC_LINE" UNIQUE ("DOC_ID", "LINE_NUMBER") DISABLE
   ) ;

  ALTER TABLE "IMS_DOCUMENT_LINES" ADD CONSTRAINT "FK_IMS_DOC_LINE_CREATED" FOREIGN KEY ("CREATED_BY")
	  REFERENCES "IMS_USERS" ("USER_ID") ENABLE;
  ALTER TABLE "IMS_DOCUMENT_LINES" ADD CONSTRAINT "FK_IMS_DOC_LINE_ITEM" FOREIGN KEY ("ITEM_ID")
	  REFERENCES "IMS_ITEMS" ("ITEM_ID") ENABLE;
  ALTER TABLE "IMS_DOCUMENT_LINES" ADD CONSTRAINT "FK_IMS_DOC_LINE_UOM" FOREIGN KEY ("UOM_ID")
	  REFERENCES "IMS_UOM" ("UOM_ID") ENABLE;
  ALTER TABLE "IMS_DOCUMENT_LINES" ADD CONSTRAINT "FK_IMS_DOC_LINE_UPDATED" FOREIGN KEY ("UPDATED_BY")
	  REFERENCES "IMS_USERS" ("USER_ID") ENABLE;
  ALTER TABLE "IMS_DOCUMENT_LINES" ADD CONSTRAINT "IMS_DOCUMENT_LINES_CON" FOREIGN KEY ("DOC_ID")
	  REFERENCES "IMS_DOCUMENT_HEADERS" ("DOC_ID") ON DELETE CASCADE ENABLE;

  CREATE INDEX "IDX_IMS_DOC_LINE_ITEM" ON "IMS_DOCUMENT_LINES" ("ITEM_ID") 
  ;

  CREATE INDEX "IDX_IMS_DOC_LINE_HDR" ON "IMS_DOCUMENT_LINES" ("DOC_ID") 
  ;

  CREATE OR REPLACE EDITIONABLE TRIGGER "TRG_IMS_CHK_STOCK_LINES" 
BEFORE INSERT OR UPDATE ON IMS_DOCUMENT_LINES
FOR EACH ROW
FOLLOWS TRG_IMS_DOCUMENT_LINES_BIU
DECLARE
    v_direction      VARCHAR2(10);
    v_effect         VARCHAR2(10);
    v_warehouse_id   NUMBER;
    v_available_qty  NUMBER := 0;
    v_real_available NUMBER := 0; -- المتغير الجديد لحساب الرصيد الحقيقي
    v_item_name      VARCHAR2(200);
    v_requires_lot   VARCHAR2(1);
    v_qty_to_check   NUMBER;
BEGIN
    -- 1. جلب بيانات الرأس
    BEGIN
        SELECT h.WAREHOUSE_ID, op.OPERATION_DIRECTION, op.INVENTORY_EFFECT
        INTO v_warehouse_id, v_direction, v_effect
        FROM IMS_DOCUMENT_HEADERS h
        JOIN IMS_OPERATION_TYPES op ON h.OPERATION_TYPE_ID = op.OPERATION_TYPE_ID
        WHERE h.DOC_ID = :NEW.DOC_ID;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN RETURN; 
    END;

    -- 2. التحقق من اتجاه العملية
    IF UPPER(v_direction) = 'OUT' OR v_effect = '-' THEN
        
        BEGIN
            SELECT ITEM_NAME, NVL(REQUIRES_LOT_TRACKING, 'N') 
            INTO v_item_name, v_requires_lot 
            FROM IMS_ITEMS WHERE ITEM_ID = :NEW.ITEM_ID;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN 
                v_item_name := 'الصنف ' || :NEW.ITEM_ID;
                v_requires_lot := 'N';
        END;

        -- 3. جلب الرصيد من المخزن
        IF v_requires_lot = 'Y' THEN
            v_available_qty := GET_ITEM_BALANCE(:NEW.ITEM_ID, v_warehouse_id, :NEW.EXPIRATION_DATE);
        ELSE
            v_available_qty := GET_ITEM_BALANCE(:NEW.ITEM_ID, v_warehouse_id, NULL);
        END IF;

        -- =======================================================
        -- 🌟 4. السحر هنا: معالجة حالة التعديل (UPDATE) بذكاء 🌟
        -- =======================================================
        -- إذا كانت العملية تعديل، ولم نقم بتغيير الصنف نفسه
        IF UPDATING AND :NEW.ITEM_ID = :OLD.ITEM_ID THEN
            -- الرصيد الحقيقي = رصيد المخزن الحالي + الكمية القديمة المحجوزة في هذا السطر
            v_real_available := NVL(v_available_qty, 0) + NVL(:OLD.BASE_QUANTITY, 0);
        ELSE
            -- في حالة الإدخال الجديد، الرصيد المتاح هو نفسه رصيد المخزن
            v_real_available := NVL(v_available_qty, 0);
        END IF;

        -- تحديد الكمية التي سنفحصها
        v_qty_to_check := NVL(:NEW.BASE_QUANTITY, :NEW.QUANTITY);

        -- 5. إيقاف الحفظ فوراً إذا كانت الكمية المطلوبة أكبر من الرصيد الحقيقي المتاح
        IF v_qty_to_check > v_real_available THEN
            RAISE_APPLICATION_ERROR(-20001, 
                'الكمية غير كافٍ للصنف (' || v_item_name || '). ' ||
                'المطلوب: ' || v_qty_to_check || ' ، المتوفر: ' || v_real_available);
        END IF;
        
    END IF;
END;
/
ALTER TRIGGER "TRG_IMS_CHK_STOCK_LINES" ENABLE;
  CREATE OR REPLACE EDITIONABLE TRIGGER "TRG_IMS_DOCUMENT_LINES_BIU" 
BEFORE INSERT OR UPDATE ON IMS_DOCUMENT_LINES
FOR EACH ROW
DECLARE
    v_base_uom_id NUMBER;
    v_requires_lot VARCHAR2(1);
BEGIN
    -- تعيين القيم الأولية عند الإدخال أو التحديث
    IF INSERTING THEN
        IF :NEW.LINE_ID IS NULL THEN
            SELECT IMS_DOCUMENT_LINES_SEQ.NEXTVAL INTO :NEW.LINE_ID FROM DUAL;
        END IF;
        :NEW.CREATION_DATE := SYSDATE;
    ELSIF UPDATING THEN
        :NEW.LAST_UPDATE_DATE := SYSDATE;
    END IF;

    -- جلب بيانات الصنف الأساسية (الوحدة الأساسية ومتطلب الدفعة)
    BEGIN
        SELECT REQUIRES_LOT_TRACKING, BASE_UOM_ID 
        INTO v_requires_lot, v_base_uom_id
        FROM IMS_ITEMS
        WHERE ITEM_ID = :NEW.ITEM_ID;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20005, 'الصنف ' || :NEW.ITEM_ID || ' غير موجود في جدول الأصناف.');
    END;

    -- التحقق من متطلبات تتبع الدفعة وتاريخ الانتهاء
    IF v_requires_lot = 'Y' THEN
        --IF :NEW.LOT_NUMBER IS NULL THEN
        --    RAISE_APPLICATION_ERROR(-20003, 'الصنف ' || :NEW.ITEM_ID || ' يتطلب رقم دفعة.');
        --END IF;
        
        --ملاحظة:** قم بإزالة علامات التعليق أدناه إذا كان تاريخ الانتهاء إلزاميًا دائمًا مع الدفعة
        IF :NEW.EXPIRATION_DATE IS NULL THEN
             RAISE_APPLICATION_ERROR(-20004, 'الصنف ' || :NEW.ITEM_ID || ' يتطلب تاريخ انتهاء صلاحية.');
        END IF;
    END IF;

    -- حساب الكمية بالوحدة الأساسية (المنطق الذكي)
    IF INSERTING OR (:NEW.QUANTITY != :OLD.QUANTITY OR :NEW.UOM_ID != :OLD.UOM_ID) THEN
        IF :NEW.UOM_ID = v_base_uom_id THEN
            -- إذا كانت الوحدة هي الأساسية، لا حاجة للتحويل
            :NEW.BASE_QUANTITY := :NEW.QUANTITY;
        ELSE
            -- إذا كانت الوحدة مختلفة، قم بالتحويل بعد التأكد من وجود وحدة أساسية
            IF v_base_uom_id IS NULL THEN
                 RAISE_APPLICATION_ERROR(-20006, 'الصنف ' || :NEW.ITEM_ID || ' ليس له وحدة أساسية محددة في جدول الأصناف.');
            END IF;
            :NEW.BASE_QUANTITY := IMS_CONVERT_ITEM_QUANTITY(:NEW.ITEM_ID, :NEW.QUANTITY, :NEW.UOM_ID, v_base_uom_id);
        END IF;
    END IF;

    -- حساب التكلفة الإجمالية
    IF INSERTING OR (:NEW.QUANTITY != :OLD.QUANTITY OR :NEW.UNIT_COST != :OLD.UNIT_COST) THEN
        :NEW.TOTAL_COST := :NEW.QUANTITY * NVL(:NEW.UNIT_COST, 0);
    END IF;
END;
/
ALTER TRIGGER "TRG_IMS_DOCUMENT_LINES_BIU" ENABLE;
  CREATE OR REPLACE EDITIONABLE TRIGGER "TRG_MAINTAIN_LINES_COUNT" 
AFTER INSERT OR DELETE ON IMS_DOCUMENT_LINES
FOR EACH ROW
BEGIN
    -- في حالة إضافة سطر جديد
    IF INSERTING THEN
        UPDATE IMS_DOCUMENT_HEADERS
        SET LINES_COUNT = NVL(LINES_COUNT, 0) + 1
        WHERE DOC_ID = :NEW.DOC_ID;
        
    -- في حالة حذف سطر
    ELSIF DELETING THEN
        UPDATE IMS_DOCUMENT_HEADERS
        SET LINES_COUNT = NVL(LINES_COUNT, 0) - 1
        WHERE DOC_ID = :OLD.DOC_ID;
    END IF;
END;
/
ALTER TRIGGER "TRG_MAINTAIN_LINES_COUNT" ENABLE;
  CREATE OR REPLACE EDITIONABLE TRIGGER "TRG_SYNC_LINES_TO_INVENTORY" 
AFTER INSERT OR UPDATE OR DELETE ON IMS_DOCUMENT_LINES
FOR EACH ROW
DECLARE
    -- متغيرات جلب البيانات من الرأس (مدمجة من الملفين 1 و 2)
    v_doc_status      VARCHAR2(20);
    v_op_type_id      NUMBER;
    v_wh_id           NUMBER;
    v_to_wh_id        NUMBER;
    v_op_code         VARCHAR2(50);
    v_is_group        VARCHAR2(1);   -- مضاف للتمييز
    v_head_party      VARCHAR2(50);  -- مضاف لجلب طرف الرأس
    
    -- متغيرات التحويل (من الملف رقم 1)
    v_op_out_id       NUMBER;
    v_op_in_id        NUMBER;
    v_doc_id          NUMBER;
BEGIN
    v_doc_id := NVL(:NEW.DOC_ID, :OLD.DOC_ID);

    -- 1. جلب بيانات الرأس الشاملة (دمج منطق الملفين 1 و 2)
    BEGIN
        SELECT H.DOC_STATUS, H.OPERATION_TYPE_ID, H.WAREHOUSE_ID, H.TO_WAREHOUSE_ID, 
               T.OPERATION_TYPE_CODE, NVL(H.IS_GROUP, 'N'), H.PARTY_CODE
        INTO v_doc_status, v_op_type_id, v_wh_id, v_to_wh_id, v_op_code, v_is_group, v_head_party
        FROM IMS_DOCUMENT_HEADERS H
        JOIN IMS_OPERATION_TYPES T ON H.OPERATION_TYPE_ID = T.OPERATION_TYPE_ID
        WHERE H.DOC_ID = v_doc_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN RETURN; END;

    -- 2. المزامنة تتم فقط إذا كان المستند معتمداً (شرط مشترك في الملفين)
    IF v_doc_status = 'APPROVED' THEN
        
        -- حذف الحركات القديمة لضمان "نظافة" التعديل (المسح قبل الإضافة)
        DELETE FROM IMS_INVENTORY_TRANSACTIONS WHERE LINE_ID = :OLD.LINE_ID;

        IF INSERTING OR UPDATING THEN
            
            -- المسار الأول: التحويل المخزني (المنطق الممتاز من الملف رقم 1)
            IF v_op_code = 'TRANSFER' THEN
                BEGIN
                    SELECT OPERATION_TYPE_ID INTO v_op_out_id FROM IMS_OPERATION_TYPES WHERE OPERATION_TYPE_CODE = 'TRANSFER-OUT';
                    SELECT OPERATION_TYPE_ID INTO v_op_in_id FROM IMS_OPERATION_TYPES WHERE OPERATION_TYPE_CODE = 'TRANSFER-IN';

                    -- سجل الصادر
                    INSERT INTO IMS_INVENTORY_TRANSACTIONS (
                        DOC_ID, LINE_ID, OPERATION_TYPE_ID, WAREHOUSE_ID, ITEM_ID, 
                        QUANTITY, BASE_QUANTITY, UOM_ID, EXPIRATION_DATE, TRANSACTION_DATE, PARTY_CODE, NOTES
                    ) VALUES (
                        v_doc_id, :NEW.LINE_ID, v_op_out_id, v_wh_id, :NEW.ITEM_ID, 
                        :NEW.QUANTITY, :NEW.BASE_QUANTITY, :NEW.UOM_ID, :NEW.EXPIRATION_DATE, SYSDATE, v_head_party, 'مزامنة صادر تحويل'
                    );

                    -- سجل الوارد
                    IF v_to_wh_id IS NOT NULL THEN
                        INSERT INTO IMS_INVENTORY_TRANSACTIONS (
                            DOC_ID, LINE_ID, OPERATION_TYPE_ID, WAREHOUSE_ID, ITEM_ID, 
                            QUANTITY, BASE_QUANTITY, UOM_ID, EXPIRATION_DATE, TRANSACTION_DATE, PARTY_CODE, NOTES
                        ) VALUES (
                            v_doc_id, :NEW.LINE_ID, v_op_in_id, v_to_wh_id, :NEW.ITEM_ID, 
                            :NEW.QUANTITY, :NEW.BASE_QUANTITY, :NEW.UOM_ID, :NEW.EXPIRATION_DATE, SYSDATE, v_head_party, 'مزامنة وارد تحويل'
                        );
                    END IF;
                EXCEPTION WHEN NO_DATA_FOUND THEN NULL; END;

            -- المسار الثاني: الصرف الجماعي (منطق التوزيع من الملف رقم 2)
            ELSIF v_is_group = 'Y' THEN
                -- الدوران على المستفيدين لتوليد حركات متعددة
                FOR p IN (SELECT PARTY_CODE FROM IMS_GROUP_DISTRIBUTION_DETAILS WHERE DOC_ID = v_doc_id) LOOP
                    INSERT INTO IMS_INVENTORY_TRANSACTIONS (
                        DOC_ID, LINE_ID, OPERATION_TYPE_ID, WAREHOUSE_ID, ITEM_ID, 
                        QUANTITY, BASE_QUANTITY, UOM_ID, EXPIRATION_DATE, TRANSACTION_DATE, PARTY_CODE, NOTES
                    ) VALUES (
                        v_doc_id, :NEW.LINE_ID, v_op_type_id, v_wh_id, :NEW.ITEM_ID, 
                        :NEW.QUANTITY, :NEW.BASE_QUANTITY, :NEW.UOM_ID, :NEW.EXPIRATION_DATE, SYSDATE, p.PARTY_CODE, 'تزامن جماعي'
                    );
                END LOOP;

            -- المسار الثالث: الصرف الفردي أو التوريد (المنطق الافتراضي)
            ELSE
                INSERT INTO IMS_INVENTORY_TRANSACTIONS (
                    DOC_ID, LINE_ID, OPERATION_TYPE_ID, WAREHOUSE_ID, ITEM_ID, 
                    QUANTITY, BASE_QUANTITY, UOM_ID, EXPIRATION_DATE, TRANSACTION_DATE, PARTY_CODE, NOTES
                ) VALUES (
                    v_doc_id, :NEW.LINE_ID, v_op_type_id, v_wh_id, :NEW.ITEM_ID, 
                    :NEW.QUANTITY, :NEW.BASE_QUANTITY, :NEW.UOM_ID, :NEW.EXPIRATION_DATE, SYSDATE, v_head_party, 'تزامن تلقائي'
                );
            END IF;
        END IF;
    END IF;
END;
/
ALTER TRIGGER "TRG_SYNC_LINES_TO_INVENTORY" ENABLE;