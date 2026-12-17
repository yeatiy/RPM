-- Бизнес-логика, отчёт и представления.
SET search_path TO sportclub, public;

-- Запрещаем записать вход, если абонемент не принадлежит клиенту,
-- не активен, просрочен или заморожен на дату посещения.
CREATE OR REPLACE FUNCTION check_membership_before_entry()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_visit_date DATE;
    v_membership RECORD;
BEGIN
    v_visit_date := NEW.visit_at::date;

    SELECT m.client_id, m.start_date, m.end_date, m.status
      INTO v_membership
      FROM memberships AS m
     WHERE m.membership_id = NEW.membership_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Абонемент % не найден', NEW.membership_id;
    END IF;

    IF v_membership.client_id <> NEW.client_id THEN
        RAISE EXCEPTION 'Абонемент не принадлежит указанному клиенту';
    END IF;

    IF v_membership.status <> 'active' THEN
        RAISE EXCEPTION 'Абонемент не активен';
    END IF;

    IF v_visit_date < v_membership.start_date
       OR v_visit_date > v_membership.end_date THEN
        RAISE EXCEPTION 'Абонемент не действует на дату посещения';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM membership_freezes AS f
         WHERE f.membership_id = NEW.membership_id
           AND v_visit_date BETWEEN f.start_date AND f.end_date
    ) THEN
        RAISE EXCEPTION 'Абонемент заморожен на дату посещения';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_check_membership_before_entry
BEFORE INSERT ON visits
FOR EACH ROW
EXECUTE FUNCTION check_membership_before_entry();

-- Удержание по месячным когортам.
-- Когорта = месяц первого начала абонемента клиента.
-- Активность = хотя бы одно посещение клиента в месяце.
CREATE OR REPLACE VIEW v_client_retention_by_month AS
WITH first_membership AS (
    SELECT client_id, MIN(start_date) AS first_start_date
    FROM memberships
    GROUP BY client_id
),
cohorts AS (
    SELECT
        client_id,
        date_trunc('month', first_start_date)::date AS cohort_month
    FROM first_membership
),
cohort_sizes AS (
    SELECT cohort_month, COUNT(*) AS cohort_size
    FROM cohorts
    GROUP BY cohort_month
),
activity AS (
    SELECT DISTINCT
        client_id,
        date_trunc('month', visit_at)::date AS activity_month
    FROM visits
),
periods AS (
    SELECT
        cs.cohort_month,
        cs.cohort_size,
        n.month_number,
        (cs.cohort_month + make_interval(months => n.month_number))::date
            AS report_month
    FROM cohort_sizes AS cs
    CROSS JOIN LATERAL generate_series(
        0,
        GREATEST(
            0,
            (
                (date_part('year', age(date_trunc('month', CURRENT_DATE),
                                      cs.cohort_month)) * 12)
                + date_part('month', age(date_trunc('month', CURRENT_DATE),
                                        cs.cohort_month))
            )::integer
        )
    ) AS n(month_number)
)
SELECT
    p.cohort_month,
    p.month_number,
    p.report_month,
    p.cohort_size,
    COUNT(DISTINCT a.client_id) AS retained_clients,
    ROUND(
        100.0 * COUNT(DISTINCT a.client_id)
        / NULLIF(p.cohort_size, 0),
        2
    ) AS retention_percent
FROM periods AS p
LEFT JOIN cohorts AS c
       ON c.cohort_month = p.cohort_month
LEFT JOIN activity AS a
       ON a.client_id = c.client_id
      AND a.activity_month = p.report_month
GROUP BY
    p.cohort_month,
    p.month_number,
    p.report_month,
    p.cohort_size;

-- Администраторское представление не содержит медицинских сведений.
CREATE OR REPLACE VIEW v_admin_clients
WITH (security_barrier = true) AS
SELECT client_id, full_name, phone, email, created_at, is_active
FROM clients;

-- В отдельном представлении медицинские сведения доступны только
-- сотрудникам, которым это разрешено политикой организации.
CREATE OR REPLACE VIEW v_trainer_client_health
WITH (security_barrier = true) AS
SELECT
    c.client_id,
    c.full_name,
    h.health_notes,
    h.updated_at
FROM clients AS c
JOIN client_health AS h USING (client_id);

-- Пример настройки ролей. Создание ролей может требовать прав
-- администратора PostgreSQL. Выполнять при необходимости.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sportclub_admin') THEN
        CREATE ROLE sportclub_admin NOLOGIN;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sportclub_trainer') THEN
        CREATE ROLE sportclub_trainer NOLOGIN;
    END IF;
END;
$$;

REVOKE ALL ON client_health FROM PUBLIC;
REVOKE ALL ON v_trainer_client_health FROM PUBLIC;

GRANT USAGE ON SCHEMA sportclub TO sportclub_admin, sportclub_trainer;
GRANT SELECT ON v_admin_clients TO sportclub_admin;
GRANT SELECT ON v_admin_clients TO sportclub_trainer;
GRANT SELECT ON v_trainer_client_health TO sportclub_trainer;

-- Администраторской роли намеренно не выдаётся SELECT на client_health.
