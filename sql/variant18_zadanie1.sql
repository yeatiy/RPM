-- Учебная нормализованная схема.
-- PostgreSQL 15+
-- Скрипт создаёт отдельную схему, не изменяя основную sportclub.

CREATE SCHEMA IF NOT EXISTS normalization_demo;

CREATE TABLE normalization_demo.clients (
    client_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name    TEXT NOT NULL,
    phone        TEXT,
    email        TEXT
);

CREATE TABLE normalization_demo.membership_types (
    membership_type_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    type_name          TEXT NOT NULL UNIQUE,
    duration_days      INTEGER NOT NULL CHECK (duration_days > 0),
    list_price         NUMERIC(10,2) NOT NULL CHECK (list_price >= 0)
);

CREATE TABLE normalization_demo.memberships (
    membership_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id          BIGINT NOT NULL REFERENCES normalization_demo.clients,
    membership_type_id BIGINT NOT NULL
        REFERENCES normalization_demo.membership_types,
    start_date         DATE NOT NULL,
    end_date           DATE NOT NULL,
    price_at_purchase  NUMERIC(10,2) NOT NULL CHECK (price_at_purchase >= 0),
    CHECK (end_date >= start_date)
);

CREATE TABLE normalization_demo.services (
    service_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_name TEXT NOT NULL UNIQUE,
    description  TEXT
);

CREATE TABLE normalization_demo.halls (
    hall_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    hall_name TEXT NOT NULL UNIQUE,
    capacity  INTEGER NOT NULL CHECK (capacity > 0)
);

CREATE TABLE normalization_demo.trainers (
    trainer_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name      TEXT NOT NULL,
    specialization TEXT
);

CREATE TABLE normalization_demo.visits (
    visit_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id     BIGINT NOT NULL REFERENCES normalization_demo.clients,
    membership_id BIGINT NOT NULL REFERENCES normalization_demo.memberships,
    service_id    BIGINT NOT NULL REFERENCES normalization_demo.services,
    hall_id       BIGINT REFERENCES normalization_demo.halls,
    trainer_id    BIGINT REFERENCES normalization_demo.trainers,
    visit_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE normalization_demo.payments (
    payment_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    membership_id  BIGINT NOT NULL REFERENCES normalization_demo.memberships,
    amount         NUMERIC(10,2) NOT NULL CHECK (amount >= 0),
    paid_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    payment_method TEXT NOT NULL
);

CREATE TABLE normalization_demo.membership_freezes (
    freeze_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    membership_id BIGINT NOT NULL REFERENCES normalization_demo.memberships,
    start_date    DATE NOT NULL,
    end_date      DATE NOT NULL,
    reason        TEXT,
    CHECK (end_date >= start_date)
);

-- Декомпозиция устраняет повторное хранение клиента, типа абонемента,
-- названия услуги, зала и тренера в каждой строке посещения.
