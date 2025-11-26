-- Setup replication configuration
-- This script configures pg_hba.conf for replication

\! echo "# PostgreSQL Client Authentication Configuration File" > /var/lib/postgresql/data/pg_hba.conf
\! echo "# TYPE  DATABASE        USER            ADDRESS                 METHOD" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "# Local connections" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "local   all             all                                     trust" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "host    all             all             127.0.0.1/32            trust" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "host    all             all             0.0.0.0/0               trust" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "host    all             all             ::1/128                 trust" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "# Replication connections" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "local   replication     all                                     trust" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "host    replication     all             127.0.0.1/32            trust" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "host    replication     all             0.0.0.0/0               trust" >> /var/lib/postgresql/data/pg_hba.conf
\! echo "host    replication     all             ::1/128                 trust" >> /var/lib/postgresql/data/pg_hba.conf

-- Reload configuration
SELECT pg_reload_conf();

DO $$
BEGIN
    RAISE NOTICE 'Replication configuration updated';
END $$;