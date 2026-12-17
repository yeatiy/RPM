-- Миграция для уведомлений об окончании абонементов.
-- Выполняется после zadanie2 и zadanie3.
SET search_path TO sportclub, public;

BEGIN;

-- Согласие клиента на сообщения: без него уведомления не ставятся в очередь.
ALTER TABLE clients
    ADD COLUMN IF NOT EXISTS notification_consent BOOLEAN NOT NULL DEFAULT FALSE;

CREATE TABLE IF NOT EXISTS notification_outbox (
    notification_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    membership_id   BIGINT NOT NULL
        REFERENCES memberships(membership_id) ON DELETE CASCADE,
    client_id       BIGINT NOT NULL REFERENCES clients(client_id),
    template_code   TEXT NOT NULL
        CHECK (template_code IN ('membership_expiry_7d', 'membership_expiry_1d')),
    channel         TEXT NOT NULL DEFAULT 'email'
        CHECK (channel IN ('email', 'sms', 'push')),
    scheduled_at    TIMESTAMPTZ NOT NULL,
    status          TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'sent', 'failed', 'cancelled')),
    sent_at         TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (membership_id, template_code)
);

CREATE INDEX IF NOT EXISTS idx_notification_outbox_pending
    ON notification_outbox (scheduled_at, notification_id)
    WHERE status = 'pending';

CREATE INDEX IF NOT EXISTS idx_memberships_active_end_date
    ON memberships (end_date, client_id)
    WHERE status = 'active';

-- Процедура ставит в очередь уведомления за 7 и за 1 день до окончания.
-- Внешний сервис должен регулярно вызывать эту процедуру и отправлять
-- записи из notification_outbox.
CREATE OR REPLACE PROCEDURE enqueue_expiring_membership_notifications(
    p_as_of DATE DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO notification_outbox (
        membership_id,
        client_id,
        template_code,
        channel,
        scheduled_at
    )
    SELECT
        m.membership_id,
        m.client_id,
        CASE
            WHEN m.end_date = p_as_of + 7 THEN 'membership_expiry_7d'
            ELSE 'membership_expiry_1d'
        END,
        CASE
            WHEN c.email IS NOT NULL THEN 'email'
            WHEN c.phone IS NOT NULL THEN 'sms'
            ELSE 'push'
        END,
        now()
    FROM memberships AS m
    JOIN clients AS c ON c.client_id = m.client_id
    WHERE m.status = 'active'
      AND c.notification_consent = TRUE
      AND m.end_date IN (p_as_of + 7, p_as_of + 1)
      AND (c.email IS NOT NULL OR c.phone IS NOT NULL)
    ON CONFLICT (membership_id, template_code) DO NOTHING;
END;
$$;

COMMIT;

-- Пример ручного запуска:
-- CALL sportclub.enqueue_expiring_membership_notifications(CURRENT_DATE);
--
-- Проверка очереди:
-- SELECT * FROM sportclub.notification_outbox
-- WHERE status = 'pending'
-- ORDER BY scheduled_at;
