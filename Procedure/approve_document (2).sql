create or replace PROCEDURE APPROVE_DOCUMENT (
    p_doc_id IN NUMBER,
    p_user_id IN NUMBER
) AS
    v_doc_status         VARCHAR2(20);
    v_op_type_id         NUMBER;
    v_op_code            VARCHAR2(50);
    v_source_wh_id       NUMBER;
    v_to_wh_id           NUMBER; 
    v_dept_id            NUMBER;
    v_is_group           VARCHAR2(1);   -- مضاف للتمييز بين الفردي والجماعي
    v_head_party         VARCHAR2(50);  -- مضاف لجلب الطرف من الرأس
    
    v_op_out_id          NUMBER; 
    v_op_in_id           NUMBER;  
BEGIN
    -- 1. جلب بيانات المستند (أضفنا IS_GROUP و PARTY_CODE للرؤية الشاملة)
    SELECT H.DOC_STATUS, H.OPERATION_TYPE_ID, T.OPERATION_TYPE_CODE, 
           H.WAREHOUSE_ID, H.TO_WAREHOUSE_ID, H.DEPARTMENT_ID,
           NVL(H.IS_GROUP, 'N'), H.PARTY_CODE  -- مضاف
    INTO v_doc_status, v_op_type_id, v_op_code, 
         v_source_wh_id, v_to_wh_id, v_dept_id,
         v_is_group, v_head_party              -- مضاف
    FROM IMS_DOCUMENT_HEADERS H
    JOIN IMS_OPERATION_TYPES T ON H.OPERATION_TYPE_ID = T.OPERATION_TYPE_ID
    WHERE H.DOC_ID = p_doc_id;

    -- 2. تنظيف الحركات القديمة لضمان دقة الرصيد والمزامنة
    DELETE FROM IMS_INVENTORY_TRANSACTIONS WHERE DOC_ID = p_doc_id;

    -- 3. جلب معرفات التحويل (نفس منطقك الأصلي)
    IF v_op_code = 'TRANSFER' THEN
        BEGIN
            SELECT OPERATION_TYPE_ID INTO v_op_out_id FROM IMS_OPERATION_TYPES WHERE OPERATION_TYPE_CODE = 'TRANSFER-OUT';
            SELECT OPERATION_TYPE_ID INTO v_op_in_id FROM IMS_OPERATION_TYPES WHERE OPERATION_TYPE_CODE = 'TRANSFER-IN';
        EXCEPTION 
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20109, 'خطأ إداري: أكواد التحويل غير معرفة في النظام.');
        END;
    END IF;

    -- 4. إدراج الحركات (نظام المسارات الموحد)
    FOR line_rec IN (SELECT * FROM IMS_DOCUMENT_LINES WHERE DOC_ID = p_doc_id) LOOP
        
        -- المسار الأول: الصرف الجماعي (توزيع على عدة أشخاص)
        IF v_is_group = 'Y' THEN
            FOR party_rec IN (SELECT PARTY_CODE FROM IMS_GROUP_DISTRIBUTION_DETAILS WHERE DOC_ID = p_doc_id) LOOP
                INSERT INTO IMS_INVENTORY_TRANSACTIONS (
                    DOC_ID, LINE_ID, OPERATION_TYPE_ID, WAREHOUSE_ID, ITEM_ID, 
                    QUANTITY, UOM_ID, BASE_QUANTITY, TRANSACTION_DATE, CREATED_BY,
                    PARTY_CODE, EXPIRATION_DATE -- الحقول الجديدة للمزامنة
                ) VALUES (
                    p_doc_id, line_rec.LINE_ID, v_op_type_id, v_source_wh_id, line_rec.ITEM_ID, 
                    line_rec.QUANTITY, line_rec.UOM_ID, line_rec.BASE_QUANTITY, SYSDATE, p_user_id,
                    party_rec.PARTY_CODE, line_rec.EXPIRATION_DATE
                );
            END LOOP;
        
        -- المسار الثاني: (صرف فردي / توريد / تحويل) كما في كودك السابق
        ELSE
            -- السجل الأول: الأساسي
            INSERT INTO IMS_INVENTORY_TRANSACTIONS (
                DOC_ID, LINE_ID, OPERATION_TYPE_ID, WAREHOUSE_ID, ITEM_ID, 
                QUANTITY, UOM_ID, BASE_QUANTITY, TRANSACTION_DATE, CREATED_BY,
                PARTY_CODE, EXPIRATION_DATE -- الحقول الجديدة
            ) VALUES (
                p_doc_id, line_rec.LINE_ID, 
                CASE WHEN v_op_code = 'TRANSFER' THEN v_op_out_id ELSE v_op_type_id END, 
                v_source_wh_id, line_rec.ITEM_ID, line_rec.QUANTITY, line_rec.UOM_ID, 
                line_rec.BASE_QUANTITY, SYSDATE, p_user_id,
                v_head_party, line_rec.EXPIRATION_DATE
            );

            -- السجل الثاني: (خاص بالتحويل فقط)
            IF v_op_code = 'TRANSFER' AND v_to_wh_id IS NOT NULL THEN
                INSERT INTO IMS_INVENTORY_TRANSACTIONS (
                    DOC_ID, LINE_ID, OPERATION_TYPE_ID, WAREHOUSE_ID, ITEM_ID, 
                    QUANTITY, UOM_ID, BASE_QUANTITY, TRANSACTION_DATE, CREATED_BY,
                    PARTY_CODE, EXPIRATION_DATE
                ) VALUES (
                    p_doc_id, line_rec.LINE_ID, v_op_in_id, v_to_wh_id, 
                    line_rec.ITEM_ID, line_rec.QUANTITY, line_rec.UOM_ID, 
                    line_rec.BASE_QUANTITY, SYSDATE, p_user_id,
                    v_head_party, line_rec.EXPIRATION_DATE
                );
            END IF;
        END IF;
    END LOOP;

    -- 5. تحديث حالة المستند
    UPDATE IMS_DOCUMENT_HEADERS SET DOC_STATUS = 'APPROVED', APPROVAL_DATE = SYSDATE WHERE DOC_ID = p_doc_id;

    COMMIT;
END;
/