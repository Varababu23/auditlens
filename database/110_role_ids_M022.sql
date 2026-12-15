-- =====================================================================
-- M022  Role-based user ids: sup_001, adm_001, art_001, cli_001 ...
--       Stored in core_schema.users.employee_code and given by the database itself, so every user always has one.
--       user_id stays a uuid: it links the tables, and text such as adm_001 cannot be stored in a uuid column.
-- Run after 100. A number is never used twice, also not after a user is deleted. A user who gets another role gets an id of that role.
-- =====================================================================
BEGIN;

ALTER TABLE core_schema.roles ADD COLUMN last_user_number integer NOT NULL DEFAULT 0;
COMMENT ON COLUMN core_schema.roles.last_user_number IS 'Last number given to a user of this role (12 = adm_012)';

CREATE FUNCTION core_schema.give_role_id() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.role_id = OLD.role_id THEN
      NEW.employee_code := OLD.employee_code;  -- it cannot be changed by hand
      RETURN NEW;
    END IF;
  END IF;
  UPDATE core_schema.roles SET last_user_number = last_user_number + 1 WHERE role_id = NEW.role_id
    RETURNING left(role_code, 3) || '_' || lpad(last_user_number::text, GREATEST(3, length(last_user_number::text)), '0') INTO NEW.employee_code;
  RETURN NEW;
END $$;

-- people who are already there: numbered per role, in the order of their user_id
UPDATE core_schema.users SET employee_code = NULL;
UPDATE core_schema.users u SET employee_code = n.code
  FROM (SELECT x.user_id, left(r.role_code, 3) || '_' || lpad(x.no::text, GREATEST(3, length(x.no::text)), '0') AS code
          FROM (SELECT user_id, role_id, row_number() OVER (PARTITION BY role_id ORDER BY user_id) AS no FROM core_schema.users) x
          JOIN core_schema.roles r USING (role_id)) n
 WHERE n.user_id = u.user_id;
UPDATE core_schema.roles r SET last_user_number = (SELECT count(*) FROM core_schema.users u WHERE u.role_id = r.role_id);

ALTER TABLE core_schema.users ALTER COLUMN employee_code SET NOT NULL;
COMMENT ON COLUMN core_schema.users.employee_code IS 'Role-based id shown in the application: sup_001, adm_001, art_001, cli_001';
CREATE TRIGGER give_role_id BEFORE INSERT OR UPDATE OF role_id, employee_code ON core_schema.users FOR EACH ROW EXECUTE FUNCTION core_schema.give_role_id();

COMMIT;
