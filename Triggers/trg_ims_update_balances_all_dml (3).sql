create or replace TRIGGER TRG_IMS_UPDATE_BALANCES_ALL_DML
AFTER INSERT OR UPDATE OR DELETE ON IMS_INVENTORY_TRANSACTIONS
FOR EACH ROW
DECLARE
    -- 1. دالة حساب التأثير
    FUNCTION get_quantity_delta(p_op_id NUMBER, p_qty NUMBER) RETURN NUMBER IS
        v_effect VARCHAR2(20);
    BEGIN
        SELECT INVENTORY_EFFECT INTO v_effect FROM IMS_OPERATION_TYPES WHERE OPERATION_TYPE_ID = p_op_id;
        IF v_effect IN ('INCREASE', 'زيادة', 'ADJUST', 'تسوية', 'TRANSFER') THEN 
            RETURN NVL(p_qty, 0);
        ELSIF v_effect IN ('DECREASE', 'نقصان') THEN 
            RETURN -1 * NVL(p_qty, 0);
        ELSE 
            RETURN 0; 
        END IF;
    EXCEPTION WHEN OTHERS THEN RETURN 0;
    END get_quantity_delta;

    -- 2. إجراء التحديث (مطابق للفهرس الفريد الخاص بك)
    PROCEDURE update_final_balances(p_wh NUMBER, p_item NUMBER, p_lot VARCHAR2, p_exp DATE, p_delta NUMBER, p_user NUMBER) IS
        v_base_uom NUMBER;
    BEGIN
        IF p_delta = 0 OR p_wh IS NULL OR p_item IS NULL THEN RETURN; END IF;

        SELECT BASE_UOM_ID INTO v_base_uom FROM IMS_ITEMS WHERE ITEM_ID = p_item;

        -- 💡 المطابقة هنا تتم بناءً على (المستودع + الصنف + التاريخ) فقط كما في الفهرس الفريد الخاص بك
        MERGE INTO IMS_LOT_BALANCES B
        USING DUAL ON (
            B.WAREHOUSE_ID = p_wh 
            AND B.ITEM_ID = p_item 
            AND (B.EXPIRATION_DATE = p_exp OR (B.EXPIRATION_DATE IS NULL AND p_exp IS NULL))
        )
        WHEN MATCHED THEN 
            UPDATE SET QUANTITY = QUANTITY + p_delta, 
                       LOT_NUMBER = NVL(p_lot, B.LOT_NUMBER), -- تحديث الرقم إذا وجد أو ترك القديم
                       LAST_UPDATE_DATE = SYSDATE
        WHEN NOT MATCHED THEN 
            INSERT (WAREHOUSE_ID, ITEM_ID, LOT_NUMBER, EXPIRATION_DATE, QUANTITY, UOM_ID, LAST_TRANSACTION_DATE, CREATED_BY)
            VALUES (p_wh, p_item, NVL(p_lot, '---'), p_exp, p_delta, v_base_uom, SYSDATE, p_user);

        -- تحديث الرصيد الإجمالي
        MERGE INTO IMS_INVENTORY_BALANCES B
        USING DUAL ON (B.WAREHOUSE_ID = p_wh AND B.ITEM_ID = p_item)
        WHEN MATCHED THEN 
            UPDATE SET QUANTITY = QUANTITY + p_delta, LAST_UPDATE_DATE = SYSDATE
        WHEN NOT MATCHED THEN 
            INSERT (WAREHOUSE_ID, ITEM_ID, QUANTITY, UOM_ID, LAST_TRANSACTION_DATE, CREATED_BY)
            VALUES (p_wh, p_item, p_delta, v_base_uom, SYSDATE, p_user);
    END update_final_balances;

BEGIN
    -- أ. عكس أثر الحركة القديمة
    IF UPDATING OR DELETING THEN
        update_final_balances(:OLD.WAREHOUSE_ID, :OLD.ITEM_ID, :OLD.LOT_NUMBER, :OLD.EXPIRATION_DATE, 
                              -1 * get_quantity_delta(:OLD.OPERATION_TYPE_ID, :OLD.BASE_QUANTITY), 
                              :OLD.CREATED_BY);
    END IF;

    -- ب. تطبيق أثر الحركة الجديدة
    IF INSERTING OR UPDATING THEN
        update_final_balances(:NEW.WAREHOUSE_ID, :NEW.ITEM_ID, :NEW.LOT_NUMBER, :NEW.EXPIRATION_DATE, 
                              get_quantity_delta(:NEW.OPERATION_TYPE_ID, :NEW.BASE_QUANTITY), 
                              :NEW.CREATED_BY);
    END IF;
END;
/