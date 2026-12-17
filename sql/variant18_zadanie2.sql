-- Основная схема предметной области.
-- PostgreSQL 15+

CREATE SCHEMA IF NOT EXISTS sportclub;
SET search_path TO sportclub, public;

CREATE TABLE clients (
    client_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name   TEXT NOT NULL,
    phone       TEXT,
    email       TEXT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active   BOOLEAN NOT NULL DEFAULT TRUE
);

-- Медицинские данные отделены от обычной карточки клиента.
CREATE TABLE client_health (
    client_id    BIGINT PRIMARY KEY REFERENCES clients(client_id)
        ON DELETE CASCADE,
    health_notes TEXT NOT NULL,
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE employees (
    employee_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name   TEXT NOT NULL,
    role_name   TEXT NOT NULL
        CHECK (role_name IN ('administrator', 'trainer', 'manager')),
    phone       TEXT,
    is_active   BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE trainers (
    trainer_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_id     BIGINT NOT NULL UNIQUE REFERENCES employees(employee_id),
    specialization TEXT
);

CREATE TABLE halls (
    hall_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    hall_name TEXT NOT NULL UNIQUE,
    capacity  INTEGER NOT NULL CHECK (capacity > 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE services (
    service_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_name TEXT NOT NULL UNIQUE,
    description  TEXT,
    is_active    BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE membership_types (
    membership_type_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    type_name          TEXT NOT NULL UNIQUE,
    duration_days      INTEGER NOT NULL CHECK (duration_days > 0),
    list_price         NUMERIC(10,2) NOT NULL CHECK (list_price >= 0),
    is_active          BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE discounts (
    discount_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    discount_name TEXT NOT NULL UNIQUE,
    percent_off   NUMERIC(5,2) NOT NULL
        CHECK (percent_off > 0 AND percent_off <= 100),
    valid_from    DATE,
    valid_to      DATE,
    is_active     BOOLEAN NOT NULL DEFAULT TRUE,
    CHECK (valid_to IS NULL OR valid_from IS NULL OR valid_to >= valid_from)
);

CREATE TABLE membership_type_discounts (
    membership_type_id BIGINT NOT NULL
        REFERENCES membership_types(membership_type_id) ON DELETE CASCADE,
    discount_id BIGINT NOT NULL
        REFERENCES discounts(discount_id) ON DELETE CASCADE,
    PRIMARY KEY (membership_type_id, discount_id)
);

CREATE TABLE memberships (
    membership_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id          BIGINT NOT NULL REFERENCES clients(client_id),
    membership_type_id BIGINT NOT NULL
        REFERENCES membership_types(membership_type_id),
    start_date         DATE NOT NULL,
    end_date           DATE NOT NULL,
    price_at_purchase  NUMERIC(10,2) NOT NULL CHECK (price_at_purchase >= 0),
    status             TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'cancelled', 'suspended')),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (end_date >= start_date)
);

CREATE TABLE membership_freezes (
    freeze_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    membership_id BIGINT NOT NULL
        REFERENCES memberships(membership_id) ON DELETE CASCADE,
    start_date    DATE NOT NULL,
    end_date      DATE NOT NULL,
    reason        TEXT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (end_date >= start_date)
);

CREATE TABLE payments (
    payment_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    membership_id  BIGINT NOT NULL REFERENCES memberships(membership_id),
    amount         NUMERIC(10,2) NOT NULL CHECK (amount >= 0),
    paid_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    payment_method TEXT NOT NULL
        CHECK (payment_method IN ('cash', 'card', 'online', 'other')),
    payment_status TEXT NOT NULL DEFAULT 'paid'
        CHECK (payment_status IN ('paid', 'refunded', 'pending'))
);

CREATE TABLE visits (
    visit_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id     BIGINT NOT NULL REFERENCES clients(client_id),
    membership_id BIGINT NOT NULL REFERENCES memberships(membership_id),
    service_id    BIGINT REFERENCES services(service_id),
    hall_id       BIGINT REFERENCES halls(hall_id),
    trainer_id    BIGINT REFERENCES trainers(trainer_id),
    visit_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    entry_result  TEXT NOT NULL DEFAULT 'allowed'
        CHECK (entry_result IN ('allowed'))
);

CREATE TABLE group_classes (
    class_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id   BIGINT NOT NULL REFERENCES services(service_id),
    trainer_id   BIGINT NOT NULL REFERENCES trainers(trainer_id),
    hall_id      BIGINT NOT NULL REFERENCES halls(hall_id),
    class_name   TEXT NOT NULL,
    capacity     INTEGER NOT NULL CHECK (capacity > 0),
    is_active    BOOLEAN NOT NULL DEFAULT TRUE
);

-- День недели: 1 = понедельник, 7 = воскресенье.
CREATE TABLE class_schedule (
    schedule_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    class_id    BIGINT NOT NULL REFERENCES group_classes(class_id)
        ON DELETE CASCADE,
    weekday     SMALLINT NOT NULL CHECK (weekday BETWEEN 1 AND 7),
    start_time  TIME NOT NULL,
    end_time    TIME NOT NULL,
    valid_from  DATE NOT NULL,
    valid_to    DATE,
    CHECK (end_time > start_time),
    CHECK (valid_to IS NULL OR valid_to >= valid_from)
);

CREATE TABLE class_bookings (
    booking_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    class_id   BIGINT NOT NULL REFERENCES group_classes(class_id),
    client_id  BIGINT NOT NULL REFERENCES clients(client_id),
    booked_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    status     TEXT NOT NULL DEFAULT 'booked'
        CHECK (status IN ('booked', 'cancelled', 'attended')),
    UNIQUE (class_id, client_id, booked_at)
);

CREATE TABLE inventory_items (
    item_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    item_name    TEXT NOT NULL UNIQUE,
    quantity     NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    unit_name    TEXT NOT NULL,
    location     TEXT,
    is_active    BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE inventory_movements (
    movement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    item_id     BIGINT NOT NULL REFERENCES inventory_items(item_id),
    employee_id BIGINT REFERENCES employees(employee_id),
    quantity    NUMERIC(12,2) NOT NULL CHECK (quantity <> 0),
    movement_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    note        TEXT
);

CREATE INDEX idx_memberships_client_dates
    ON memberships (client_id, start_date, end_date);

CREATE INDEX idx_memberships_end_date
    ON memberships (end_date)
    WHERE status = 'active';

CREATE INDEX idx_visits_client_time
    ON visits (client_id, visit_at);

CREATE INDEX idx_visits_membership_time
    ON visits (membership_id, visit_at);

CREATE INDEX idx_payments_membership_paid_at
    ON payments (membership_id, paid_at);

CREATE INDEX idx_freezes_membership_dates
    ON membership_freezes (membership_id, start_date, end_date);

CREATE INDEX idx_schedule_class_weekday
    ON class_schedule (class_id, weekday, start_time);

CREATE INDEX idx_bookings_class_status
    ON class_bookings (class_id, status);
