create or replace PACKAGE BODY IMS_AUTH_PKG IS

  FUNCTION AUTHENTICATE(p_username IN VARCHAR2, p_password IN VARCHAR2) RETURN BOOLEAN IS
    -- تعريف المتغيرات المحلية لتخزين بيانات المستخدم
    v_role           IMS_USERS.USER_ROLE%TYPE;
    v_USERNAME       IMS_USERS.USERNAME%TYPE;
    v_USER_ID        IMS_USERS.USER_ID%TYPE;
    v_FULL_NAME      IMS_USERS.FULL_NAME%TYPE;
    v_battalion_id   IMS_USERS.BATTALION_ID%TYPE;
    v_location_id    IMS_USERS.LOCATION_ID%TYPE;
    v_DEPARTMENT_ID  IMS_USERS.DEPARTMENT_ID%TYPE;
    v_WAREHOUSE_ID   IMS_USERS.WAREHOUSE_ID%TYPE;
    v_status         IMS_USERS.USER_STATUS%TYPE;
    v_CORRECT_PASSWORD VARCHAR2(4000);
  BEGIN
    -- 1. محاولة جلب بيانات المستخدم بناءً على الاسم وكلمة المرور
    BEGIN
      SELECT 
          m.ROLE_NO, 
          u.BATTALION_ID, 
          u.LOCATION_ID, 
          u.USER_STATUS, 
          u.FULL_NAME, 
          u.DEPARTMENT_ID, 
          u.WAREHOUSE_ID, 
          u.USER_ID,
          u.USERNAME
      INTO 
          v_role, 
          v_battalion_id, 
          v_location_id, 
          v_status, 
          v_FULL_NAME, 
          v_DEPARTMENT_ID, 
          v_WAREHOUSE_ID, 
          v_USER_ID,
          v_USERNAME
      FROM IMS_USERS u
      LEFT JOIN PM_USER_ROLE_MAP m ON u.USER_ID = m.USER_NO
      WHERE UPPER(u.USERNAME) = UPPER(p_username)
        AND u.PASSWORD = p_password;

      -- 2. التحقق من حالة الحساب
      IF v_status = 'ACTIVE' THEN
        -- أولاً: تحديث تاريخ آخر تسجيل دخول في جدول المستخدمين
        UPDATE IMS_USERS 
           SET LAST_LOGIN_DATE = CURRENT_TIMESTAMP 
         WHERE USER_ID = v_USER_ID;

        -- ثانياً: ضبط متغيرات الجلسة في APEX
        APEX_UTIL.SET_SESSION_STATE('APP_USER_ROLE', v_role);
        APEX_UTIL.SET_SESSION_STATE('APP_USERNAME', v_USERNAME);
        APEX_UTIL.SET_SESSION_STATE('APP_FULL_NAME', v_FULL_NAME);
        APEX_UTIL.SET_SESSION_STATE('APP_BATTALION_ID', v_battalion_id);
        APEX_UTIL.SET_SESSION_STATE('APP_LOCATION_ID', v_location_id);
        APEX_UTIL.SET_SESSION_STATE('APP_DEPARTMENT_ID', v_DEPARTMENT_ID);
        APEX_UTIL.SET_SESSION_STATE('APP_WAREHOUSE_ID', v_WAREHOUSE_ID);
        APEX_UTIL.SET_SESSION_STATE('APP_USER_ID', v_USER_ID);

        -- ثالثاً: تسجيل حركة دخول ناجحة في جدول السجلات
        INSERT INTO LOGIN_LOG_USERS (
          SYSTEM_CODE, USER_ID, USERNAME, LOGIN_DATE, LOGIN_STATUS, USER_NOTE
        ) VALUES (
          'IMS', v_USER_ID, p_username, CURRENT_TIMESTAMP, 'Y', 'نجح تسجيل الدخول'
        );

        RETURN TRUE;
      ELSE
        -- الحساب موجود ولكن غير مفعل (Inactive)
        INSERT INTO LOGIN_LOG_USERS (
          SYSTEM_CODE, USER_ID, USERNAME, LOGIN_DATE, LOGIN_STATUS, USER_NOTE
        ) VALUES (
          'IMS', v_USER_ID, p_username, CURRENT_TIMESTAMP, 'N', 'فشل تسجيل الدخول: الحساب غير مفعل'
        );

        RETURN FALSE;
      END IF;

    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        -- 3. في حالة فشل المطابقة (اسم مستخدم أو كلمة مرور خطأ)
        BEGIN
          -- نتحقق هل اسم المستخدم صحيح أصلاً؟
          SELECT USER_ID, USERNAME 
            INTO v_USER_ID, v_USERNAME 
            FROM IMS_USERS 
           WHERE UPPER(USERNAME) = UPPER(p_username);

          -- إذا وجده، يعني أن المشكلة في كلمة المرور فقط
          INSERT INTO LOGIN_LOG_USERS (
            SYSTEM_CODE, USER_ID, USERNAME, LOGIN_DATE, LOGIN_STATUS, USER_NOTE
          ) VALUES (
            'IMS', v_USER_ID, p_username, CURRENT_TIMESTAMP, 'N', 'فشل تسجيل الدخول: كلمة المرور خاطئة'
          );

          RETURN FALSE;
        EXCEPTION
          WHEN NO_DATA_FOUND THEN
            -- المستخدم غير موجود نهائياً في النظام
            INSERT INTO LOGIN_LOG_USERS (
              SYSTEM_CODE, USER_ID, USERNAME, LOGIN_DATE, LOGIN_STATUS, USER_NOTE
            ) VALUES (
              'IMS', NULL, p_username, CURRENT_TIMESTAMP, 'N', 'فشل تسجيل الدخول: المستخدم غير موجود'
            );

            RETURN FALSE;
        END;
      WHEN OTHERS THEN
        -- خطأ تقني غير متوقع
        INSERT INTO LOGIN_LOG_USERS (
          SYSTEM_CODE, USER_ID, USERNAME, LOGIN_DATE, LOGIN_STATUS, USER_NOTE
        ) VALUES (
          'IMS', NULL, p_username, CURRENT_TIMESTAMP, 'E', 'حدث خطأ غير متوقع: ' 
        );

        RETURN FALSE;
    END;
  END AUTHENTICATE;

END IMS_AUTH_PKG;
/