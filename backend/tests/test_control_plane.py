"""M025 control-plane rules, checked in the database itself (no application code uses them yet)."""
import psycopg
import pytest


@pytest.fixture()
def conn(pg_env):
    with psycopg.connect(pg_env) as c:
        yield c
        c.rollback()  # nothing a test does here stays


def firm(c, code):
    return c.execute("""INSERT INTO core_schema.tenants (tenant_code, company_name, company_email, company_mobile, subscription_plan, max_users, storage_limit_gb)
                        VALUES (%s, %s, %s, '9000000001', 'professional', 5, 1) RETURNING tenant_id""", (code, code + " firm", code.lower() + "@x.test")).fetchone()[0]


def subscription(c, t, code, start="2026-04-01", end="2027-03-31"):
    return c.execute("""INSERT INTO billing_schema.subscriptions (tenant_id, subscription_code, plan_name, plan_type, purchased_units, used_units, max_organizations,
                                                                 max_users, storage_limit_gb, billing_frequency, start_date, expiry_date, subscription_status, auto_renewal)
                        VALUES (%s, %s, 'Professional', 'professional', 5, 0, 5, 5, 1, 'annual', %s, %s, 'active', false) RETURNING subscription_id""",
                     (t, code, start, end)).fetchone()[0]


def test_new_firm_is_hosted_by_auditlens_and_has_a_public_id(conn):
    t = firm(conn, "CPA")
    row = conn.execute("""SELECT f.db_mode, f.aws_mode, f.db_status, f.external_id IS NOT NULL, t.public_id IS NOT NULL, t.status, t.country, t.fy_start_month
                            FROM platform_schema.firm_infrastructure f JOIN core_schema.tenants t USING (tenant_id) WHERE f.tenant_id = %s""", (t,)).fetchone()
    assert row == ("managed", "managed", "not_checked", True, True, "active", "India", 4)


def test_status_and_on_off_switch_follow_each_other(conn):
    t = firm(conn, "CPB")
    conn.execute("UPDATE core_schema.tenants SET is_active = false WHERE tenant_id = %s", (t,))
    assert conn.execute("SELECT status, is_active FROM core_schema.tenants WHERE tenant_id = %s", (t,)).fetchone() == ("suspended", False)
    conn.execute("UPDATE core_schema.tenants SET status = 'connection_unavailable' WHERE tenant_id = %s", (t,))
    assert conn.execute("SELECT status, is_active FROM core_schema.tenants WHERE tenant_id = %s", (t,)).fetchone() == ("connection_unavailable", True)
    conn.execute("UPDATE core_schema.tenants SET status = 'archived' WHERE tenant_id = %s", (t,))
    assert conn.execute("SELECT is_active FROM core_schema.tenants WHERE tenant_id = %s", (t,)).fetchone() == (False,)


@pytest.mark.parametrize("change", [
    "status = 'deleted'", "tan = 'BAD'", "pin_code = '12'", "fy_start_month = 13", "firm_type = 'trust'"])
def test_firm_details_are_checked(conn, change):
    t = firm(conn, "CPC")
    with pytest.raises(psycopg.errors.CheckViolation):
        conn.execute(f"UPDATE core_schema.tenants SET {change} WHERE tenant_id = %s", (t,))


def test_managed_hosting_cannot_carry_connection_details(conn):
    t = firm(conn, "CPD")
    with pytest.raises(psycopg.errors.CheckViolation):
        conn.execute("UPDATE platform_schema.firm_infrastructure SET db_host = 'db.example.com' WHERE tenant_id = %s", (t,))


def test_firm_hosting_rejects_a_bad_role_and_other_engines(conn):
    t = firm(conn, "CPE")
    conn.execute("""UPDATE platform_schema.firm_infrastructure SET db_mode = 'firm', db_engine = 'postgresql', db_host = 'db.example.com', db_port = 5432,
                    db_name = 'al', db_user = 'al_app', db_secret_ref = 'arn:aws:secretsmanager:ap-south-1:123456789012:secret:auditlens/x', db_tls_mode = 'verify-full',
                    aws_mode = 'firm', aws_account_id = '123456789012', aws_region = 'ap-south-1', s3_bucket = 'firm-bucket',
                    iam_role_arn = 'arn:aws:iam::123456789012:role/AuditLensAccess' WHERE tenant_id = %s""", (t,))
    for bad in ("db_engine = 'mysql'", "iam_role_arn = 'arn:aws:iam::123:root'", "s3_prefix = '../other'", "db_tls_mode = 'disable'"):
        conn.execute("SAVEPOINT s")
        with pytest.raises(psycopg.errors.CheckViolation):
            conn.execute(f"UPDATE platform_schema.firm_infrastructure SET {bad} WHERE tenant_id = %s", (t,))
        conn.execute("ROLLBACK TO SAVEPOINT s")


def test_a_pan_counts_once_per_firm_but_separately_in_each_firm(conn):
    a, b = firm(conn, "CPF"), firm(conn, "CPG")
    add = "INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, expires_at) VALUES (%s, 'ABCDE1234F', 'reserved', now() + interval '15 minutes')"
    conn.execute(add, (a,))
    conn.execute(add, (b,))  # another firm: allowed
    with pytest.raises(psycopg.errors.UniqueViolation):
        conn.execute(add, (a,))


def test_a_released_pan_can_be_used_again(conn):
    a = firm(conn, "CPH")
    conn.execute("""INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, reserved_at, released_at, release_reason)
                    VALUES (%s, 'ABCDE1234F', 'released', now(), now(), 'client removed')""", (a,))
    conn.execute("INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, expires_at) VALUES (%s, 'ABCDE1234F', 'reserved', now() + interval '15 minutes')", (a,))


@pytest.mark.parametrize("pan, status, extra", [
    ("abcde1234f", "reserved", "now() + interval '1 hour', NULL"),   # not normalised
    ("ABCDE1234F", "reserved", "NULL, NULL"),                        # a reservation must expire
    ("ABCDE1234F", "active", "NULL, NULL"),                          # active needs the client
])
def test_ledger_rows_are_checked(conn, pan, status, extra):
    a = firm(conn, "CPI")
    with pytest.raises(psycopg.errors.CheckViolation):
        conn.execute(f"INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, expires_at, organization_id) VALUES (%s, %s, %s, {extra})", (a, pan, status))


def test_one_current_subscription_per_firm(conn):
    a = firm(conn, "CPJ")
    subscription(conn, a, "SUB-CPJ-1")
    with pytest.raises(psycopg.errors.UniqueViolation):
        subscription(conn, a, "SUB-CPJ-2")


def test_subscription_dates_are_checked(conn):
    a = firm(conn, "CPK")
    with pytest.raises(psycopg.errors.CheckViolation):
        subscription(conn, a, "SUB-CPK", "2027-04-01", "2027-03-31")


def test_subscription_status_is_checked(conn):
    s = subscription(conn, firm(conn, "CPO"), "SUB-CPO")
    with pytest.raises(psycopg.errors.CheckViolation):
        conn.execute("UPDATE billing_schema.subscriptions SET subscription_status = 'free' WHERE subscription_id = %s", (s,))


def test_payment_must_belong_to_an_invoice_of_the_same_firm(conn):
    a, b = firm(conn, "CPL"), firm(conn, "CPM")
    s = subscription(conn, a, "SUB-CPL")
    inv = conn.execute("""INSERT INTO billing_schema.subscription_invoices (tenant_id, subscription_id, invoice_no, amount, due_date)
                          VALUES (%s, %s, 'INV-CPL-1', 1000, '2026-04-10') RETURNING invoice_id""", (a, s)).fetchone()[0]
    conn.execute("INSERT INTO billing_schema.payments (tenant_id, invoice_id, amount, paid_on, mode, reference) VALUES (%s, %s, 1000, '2026-04-05', 'upi', 'UPI-1')", (a, inv))
    conn.execute("SAVEPOINT s")
    with pytest.raises(psycopg.errors.UniqueViolation):  # the same reference twice
        conn.execute("INSERT INTO billing_schema.payments (tenant_id, invoice_id, amount, paid_on, mode, reference) VALUES (%s, %s, 1, '2026-04-05', 'upi', 'UPI-1')", (a, inv))
    conn.execute("ROLLBACK TO SAVEPOINT s")
    with pytest.raises(psycopg.errors.ForeignKeyViolation):  # another firm's invoice
        conn.execute("INSERT INTO billing_schema.payments (tenant_id, invoice_id, amount, paid_on, mode) VALUES (%s, %s, 1, '2026-04-05', 'upi')", (b, inv))


def test_invitation_keeps_only_a_hash_and_one_open_link(conn):
    t = firm(conn, "CPN")
    role = conn.execute("INSERT INTO core_schema.roles (role_name, role_code, permissions) VALUES ('Test', 'cp_test', '{}') RETURNING role_id").fetchone()[0]
    u = conn.execute("""INSERT INTO core_schema.users (tenant_id, role_id, employee_code, first_name, full_name, email, mobile, password_hash, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active)
                        VALUES (%s, %s, 'E1', 'New', 'New Admin', 'new@cpn.test', '9000000002', 'x', 0, false, false, false, true) RETURNING user_id""", (t, role)).fetchone()[0]
    add = "INSERT INTO core_schema.user_invitations (tenant_id, user_id, purpose, token_hash, expires_at) VALUES (%s, %s, 'activation', %s, now() + interval '72 hours')"
    conn.execute("SAVEPOINT s")
    with pytest.raises(psycopg.errors.CheckViolation):  # a plain token is refused
        conn.execute(add, (t, u, "plain-token-not-a-hash-plain-token-not-a-hash-plain-token-not-ab"))
    conn.execute("ROLLBACK TO SAVEPOINT s")
    conn.execute(add, (t, u, "a" * 64))
    with pytest.raises(psycopg.errors.UniqueViolation):  # only one open link per purpose
        conn.execute(add, (t, u, "b" * 64))
