
  CREATE TABLE "IMS_PARTIES" 
   (	"PARTY_ID" NUMBER(10,0), 
	"PARTY_CODE" VARCHAR2(50) NOT NULL ENABLE, 
	"PARTY_NAME" VARCHAR2(200) NOT NULL ENABLE, 
	"PARTY_TYPE" VARCHAR2(20) NOT NULL ENABLE, 
	"DEPARTMENT_ID" NUMBER, 
	"PHONE" VARCHAR2(20), 
	"ADDRESS" VARCHAR2(500), 
	"NOTES" VARCHAR2(1000), 
	"CREATION_DATE" DATE DEFAULT SYSDATE, 
	"CREATED_BY" NUMBER, 
	 PRIMARY KEY ("PARTY_ID")
  USING INDEX  ENABLE, 
	 UNIQUE ("PARTY_CODE")
  USING INDEX  ENABLE
   ) ;

  CREATE OR REPLACE EDITIONABLE TRIGGER "TRG_IMS_PARTIES_BI" 
BEFORE INSERT ON IMS_PARTIES
FOR EACH ROW
DECLARE
    v_next_val NUMBER;
BEGIN
    -- 1. جلب القيمة التالية من التسلسل (Sequence)
    SELECT IMS_PARTIES_SEQ.NEXTVAL INTO v_next_val FROM DUAL;

    -- 2. تعبئة المعرف الرقمي (المفتاح الأساسي)
    IF :NEW.PARTY_ID IS NULL THEN
        :NEW.PARTY_ID := v_next_val;
    END IF;

    -- 3. تعبئة الكود النصي (الفهرسة التلقائية P_)
    -- تأكد من أن قيمة PARTY_TYPE هي 'PERSON' عند الإدخال
    IF :NEW.PARTY_CODE IS NULL AND :NEW.PARTY_TYPE = 'PERSON' THEN
        :NEW.PARTY_CODE := 'P_' || TO_CHAR(v_next_val);
    ELSIF :NEW.PARTY_CODE IS NULL THEN
        -- اختيارياً: كود افتراضي للأنواع الأخرى
        :NEW.PARTY_CODE := 'G_' || TO_CHAR(v_next_val);
    END IF;

    -- 4. تسجيل تاريخ الإنشاء (تلقائي)
    :NEW.CREATION_DATE := SYSDATE;

    -- 5. تسجيل من قام بالإدخال (تلقائي من مستخدم APEX أو النظام)
    :NEW.CREATED_BY := NVL(V('APP_USER'), USER);

END;
/
ALTER TRIGGER "TRG_IMS_PARTIES_BI" ENABLE;