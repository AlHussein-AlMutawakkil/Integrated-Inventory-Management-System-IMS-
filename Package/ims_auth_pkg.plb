create or replace PACKAGE BODY IMS_AUTH_PKG IS
  FUNCTION AUTHENTICATE(p_username IN VARCHAR2, p_password IN VARCHAR2) RETURN BOOLEAN IS
    v_role IMS_USERS.USER_ROLE%TYPE;
    v_USERNAME IMS_USERS.USERNAME%TYPE;
    v_USER_ID IMS_USERS.USER_ID%TYPE;
    v_FULL_NAME IMS_USERS.FULL_NAME%TYPE;
    v_battalion_id IMS_USERS.BATTALION_ID%TYPE;
    v_location_id IMS_USERS.LOCATION_ID%TYPE;
    v_DEPARTMENT_ID IMS_USERS.DEPARTMENT_ID%TYPE;
    v_WAREHOUSE_ID IMS_USERS.WAREHOUSE_ID%TYPE;
    v_status IMS_USERS.USER_STATUS%TYPE;
    v_CORRECT_PASSWORD VARCHAR2(4000);
  BEGIN
    -- تحقق من وجود المستخدم وكلمة المرور الصحيحة
    BEGIN
      -- تعديل داخل دالة AUTHENTICATE
SELECT 
    m.ROLE_NO, -- نجلب الرقم بدلاً من النص
    u.BATTALION_ID, u.LOCATION_ID, u.USER_STATUS, 
    u.FULL_NAME, u.DEPARTMENT_ID, u.WAREHOUSE_ID, u.USER_ID
INTO 
    v_role, v_battalion_id, v_location_id, v_status, 
    v_FULL_NAME, v_DEPARTMENT_ID, v_WAREHOUSE_ID, v_USER_ID
FROM IMS_USERS u
LEFT JOIN PM_USER_ROLE_MAP m ON u.USER_ID = m.USER_NO -- ربط لجلب رقم الدور
WHERE UPPER(u.USERNAME) = UPPER(p_username)
  AND u.PASSWORD = p_password;


      IF v_status = 'ACTIVE' THEN
        -- نجاح الدخول
        APEX_UTIL.SET_SESSION_STATE('APP_USER_ROLE', v_role);
        APEX_UTIL.SET_SESSION_STATE('APP_USERNAME', v_USERNAME);
        APEX_UTIL.SET_SESSION_STATE('APP_FULL_NAME', v_FULL_NAME);
        APEX_UTIL.SET_SESSION_STATE('APP_BATTALION_ID', v_battalion_id);
        APEX_UTIL.SET_SESSION_STATE('APP_LOCATION_ID', v_location_id);
        APEX_UTIL.SET_SESSION_STATE('APP_DEPARTMENT_ID', v_DEPARTMENT_ID);
        APEX_UTIL.SET_SESSION_STATE('APP_WAREHOUSE_ID', v_WAREHOUSE_ID);
        APEX_UTIL.SET_SESSION_STATE('APP_USER_ID', v_USER_ID);


        INSERT INTO LOGIN_LOG_USERS (
          SYSTEM_CODE,
          USERNAME,
          LOGIN_DATE,
          LOGIN_STATUS,
          USER_NOTE
        ) VALUES (
          'IMS',
          p_username,
          current_timestamp,
          'Y',
          'نجح تسجيل الدخول'
        );

        RETURN TRUE;
      ELSE
        -- الحساب غير مفعل
        INSERT INTO LOGIN_LOG_USERS (
          SYSTEM_CODE,
          USERNAME,
          LOGIN_DATE,
          LOGIN_STATUS,
          USER_NOTE
        ) VALUES (
          'IMS',
          p_username,
          current_timestamp,
          'N',
          'فشل تسجيل الدخول: الحساب غير مفعل'
        );

        RETURN FALSE;
      END IF;

    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        -- تحقق هل اسم المستخدم موجود أصلاً
        BEGIN
          SELECT USERNAME, PASSWORD
          INTO v_USERNAME, v_CORRECT_PASSWORD
          FROM IMS_USERS
          WHERE USERNAME = p_username;

          -- المستخدم موجود لكن كلمة المرور خاطئة
          INSERT INTO LOGIN_LOG_USERS (
            SYSTEM_CODE,
            USERNAME,
            LOGIN_DATE,
            LOGIN_STATUS,
            USER_NOTE
          ) VALUES (
            'IMS',
            p_username,
            current_timestamp,
            'N',
            'فشل تسجيل الدخول: كلمة المرور خاطئة'
          );

          RETURN FALSE;
        EXCEPTION
          WHEN NO_DATA_FOUND THEN
            -- المستخدم غير موجود تمامًا
            INSERT INTO LOGIN_LOG_USERS (
              SYSTEM_CODE,
              USERNAME,
              LOGIN_DATE,
              LOGIN_STATUS,
              USER_NOTE
            ) VALUES (
              'IMS',
              p_username,
              current_timestamp,
              'N',
              'فشل تسجيل الدخول: المستخدم غير موجود'
            );

            RETURN FALSE;
        END;
      WHEN OTHERS THEN
        -- خطأ غير متوقع
        INSERT INTO LOGIN_LOG_USERS (
          SYSTEM_CODE,
          USERNAME,
          LOGIN_DATE,
          LOGIN_STATUS,
          USER_NOTE
        ) VALUES (
          'IMS',
          p_username,
          current_timestamp,
          'E',
          'حدث خطأ غير متوقع في تسجيل الدخول'
        );

        RETURN FALSE;
    END;
  END AUTHENTICATE;
END IMS_AUTH_PKG;
/