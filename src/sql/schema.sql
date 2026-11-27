-- ###########################################################################################################
-- PORTFOLIO WEBSITE: POSTGRESQL SCHEMA (CLEANED AND UPGRADED)
-- ###########################################################################################################
-- DEVELOPMENT RESET SCRIPT: it drops every table below, including users, messages and sessions.
-- Do NOT re-run it against a live database. Once the site is live, use incremental migrations instead.
-- ###########################################################################################################

BEGIN;

CREATE EXTENSION IF NOT EXISTS citext;


-- ###########################################################################################################
-- 0. Reset (children first, then parents)
-- ###########################################################################################################
DROP TABLE IF EXISTS media_assets         CASCADE;
DROP TABLE IF EXISTS project_technologies CASCADE;
DROP TABLE IF EXISTS messages             CASCADE;
DROP TABLE IF EXISTS session              CASCADE;
DROP TABLE IF EXISTS education            CASCADE;
DROP TABLE IF EXISTS projects             CASCADE;
DROP TABLE IF EXISTS technologies         CASCADE;
DROP TABLE IF EXISTS site_profile         CASCADE;
DROP TABLE IF EXISTS users                CASCADE;


-- ###########################################################################################################
-- 1. Administrator accounts
-- ###########################################################################################################
CREATE TABLE users (
    id            INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username      VARCHAR(50)  NOT NULL UNIQUE,
    email         CITEXT       NOT NULL UNIQUE
                      CHECK (char_length(email) <= 255),
    password_hash TEXT         NOT NULL,
    user_role     VARCHAR(20)  NOT NULL DEFAULT 'oducityAdmin'
                      CHECK (user_role = 'oducityAdmin'),
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- OPTIONAL: enforce that only ONE admin account can ever exist. Uncomment if that is your intent.
-- CREATE UNIQUE INDEX idx_users_single_admin ON users (user_role);


-- ###########################################################################################################
-- 2. Public portfolio profile (exactly one row)
-- ###########################################################################################################
CREATE TABLE site_profile (
    profile_id   SMALLINT PRIMARY KEY DEFAULT 1
                     CHECK (profile_id = 1),
    full_name    TEXT NOT NULL,
    headline     TEXT NOT NULL,
    biography    TEXT,
    github_url   TEXT CHECK (github_url   IS NULL OR github_url   ~* '^https?://'),
    linkedin_url TEXT CHECK (linkedin_url IS NULL OR linkedin_url ~* '^https?://'),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- ###########################################################################################################
-- 3. Projects
-- ###########################################################################################################
CREATE TABLE projects (
    id           INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title        VARCHAR(150) NOT NULL,
    slug         VARCHAR(160) NOT NULL UNIQUE
                     CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
    summary      VARCHAR(300) NOT NULL,
    description  TEXT,
    repo_url     TEXT CHECK (repo_url IS NULL OR repo_url ~* '^https?://'),
    live_url     TEXT CHECK (live_url IS NULL OR live_url ~* '^https?://'),

    project_type VARCHAR(100) NOT NULL
        CHECK (project_type IN (
            'software_development', 'ui_ux', 'mobile_app', 'ai_automation', 'other'
        )),

    status       VARCHAR(20) NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'published')),

    featured     BOOLEAN     NOT NULL DEFAULT FALSE,
    sort_order   INTEGER     NOT NULL DEFAULT 0,

    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- ###########################################################################################################
-- 4. Technologies (case-insensitive unique, so "Node.js" and "node.js" cannot both exist)
-- ###########################################################################################################
CREATE TABLE technologies (
    id        INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tech_name CITEXT NOT NULL UNIQUE
                  CHECK (char_length(tech_name) BETWEEN 1 AND 60)
);


-- ###########################################################################################################
-- 5. Project <-> technology relationships
-- ###########################################################################################################
CREATE TABLE project_technologies (
    project_id    INTEGER NOT NULL REFERENCES projects(id)     ON DELETE CASCADE,
    technology_id INTEGER NOT NULL REFERENCES technologies(id) ON DELETE CASCADE,
    PRIMARY KEY (project_id, technology_id)
);


-- ###########################################################################################################
-- 6. Education
-- ###########################################################################################################
CREATE TABLE education (
    id            INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    institution   VARCHAR(200) NOT NULL,
    program       VARCHAR(200) NOT NULL,
    qualification VARCHAR(100) NOT NULL,

    start_date    DATE,
    end_date      DATE,

    status        VARCHAR(20) NOT NULL DEFAULT 'in_progress'
        CHECK (status IN ('planned', 'in_progress', 'completed')),

    description   TEXT,
    is_visible    BOOLEAN     NOT NULL DEFAULT TRUE,
    sort_order    INTEGER     NOT NULL DEFAULT 0,

    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT education_date_order CHECK (
        start_date IS NULL OR end_date IS NULL OR end_date >= start_date
    )
);


-- ###########################################################################################################
-- 7. Cloudflare R2 asset metadata
-- ###########################################################################################################
CREATE TABLE media_assets (
    id                INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    project_id        INTEGER REFERENCES projects(id)  ON DELETE CASCADE,
    education_id      INTEGER REFERENCES education(id) ON DELETE CASCADE,

    object_key        TEXT         NOT NULL UNIQUE,

    asset_type        VARCHAR(20)  NOT NULL
        CHECK (asset_type IN ('image', 'document', 'resume', 'certificate', 'transcript')),

    original_filename VARCHAR(255) NOT NULL,
    mime_type         VARCHAR(100) NOT NULL,
    file_size_bytes   BIGINT       NOT NULL CHECK (file_size_bytes > 0),

    alt_text          VARCHAR(255),
    is_cover          BOOLEAN      NOT NULL DEFAULT FALSE,
    sort_order        INTEGER      NOT NULL DEFAULT 0,

    created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    -- An asset belongs to at most one parent
    CONSTRAINT media_assets_single_parent CHECK (
        project_id IS NULL OR education_id IS NULL
    ),

    -- No orphans: only a resume may stand alone
    CONSTRAINT media_assets_has_parent CHECK (
        asset_type = 'resume'
        OR project_id IS NOT NULL
        OR education_id IS NOT NULL
    ),

    -- Certificates and transcripts must belong to an education entry
    CONSTRAINT media_assets_education_asset CHECK (
        asset_type NOT IN ('certificate', 'transcript')
        OR education_id IS NOT NULL
    ),

    -- Images and documents are for projects, never for education entries
    CONSTRAINT media_assets_project_asset CHECK (
        asset_type NOT IN ('image', 'document')
        OR 
        (project_id IS NOT NULL AND education_id IS NULL)
    ),

    -- Only a project image can be a cover
    CONSTRAINT media_assets_cover_rule CHECK (
        NOT is_cover OR (project_id IS NOT NULL AND asset_type = 'image')
    ),

    CONSTRAINT media_assets_resume_standalone CHECK (
        asset_type <> 'resume' OR (project_id IS NULL AND education_id IS NULL)
    )
);


-- ###########################################################################################################
-- 8. Contact messages
-- ###########################################################################################################
CREATE TABLE messages (
    id                   INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name                 VARCHAR(100) NOT NULL CHECK (char_length(name) <= 100),
    email CITEXT NOT NULL
    CHECK (
        char_length(email) BETWEEN 3 AND 255
        AND position('@' IN email) > 1
        AND email !~ '\s'
    ),

    body                 TEXT         NOT NULL
    CHECK (
        char_length(body) BETWEEN 1 AND 5000
        AND body ~ '\S'
    ),

    ip_hash              TEXT,                        -- hashed IP, for rate limiting and spam control

    is_read              BOOLEAN      NOT NULL DEFAULT FALSE,
    emailed              BOOLEAN      NOT NULL DEFAULT FALSE,
    emailed_at           TIMESTAMPTZ,                 -- set when the Gmail notification succeeds
    appreciation_emailed BOOLEAN      NOT NULL DEFAULT FALSE,

    email_attempts       SMALLINT     NOT NULL DEFAULT 0 CHECK (email_attempts >= 0),

    appreciation_emailed_at TIMESTAMPTZ,

    appreciation_email_attempts SMALLINT NOT NULL DEFAULT 0
        CHECK (appreciation_email_attempts >= 0),

    created_at           TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);


-- ###########################################################################################################
-- 9. Express session store (compatible with connect-pg-simple, tableName: 'session')
-- ###########################################################################################################
CREATE TABLE session (
    sid    VARCHAR      NOT NULL COLLATE "default" PRIMARY KEY,
    sess   JSON         NOT NULL,
    expire TIMESTAMP(6) NOT NULL
);


-- ###########################################################################################################
-- INDEXES
-- ###########################################################################################################

-- Public project listing: published first, featured, ordered
CREATE INDEX idx_projects_public
    ON projects (status, featured, sort_order);

-- Technology lookups (reverse direction of the composite primary key)
CREATE INDEX idx_project_technologies_technology
    ON project_technologies (technology_id);

-- Education listing
CREATE INDEX idx_education_visible
    ON education (is_visible, sort_order);

-- Media lookups
CREATE INDEX idx_media_project
    ON media_assets (project_id, sort_order);

CREATE INDEX idx_media_education
    ON media_assets (education_id);

-- Only one cover image per project
CREATE UNIQUE INDEX idx_project_cover
    ON media_assets (project_id)
    WHERE is_cover = TRUE;

-- Admin dashboard: unread messages, newest first
CREATE INDEX idx_messages_unread
    ON messages (created_at DESC)
    WHERE is_read = FALSE;

-- Contact form rate limiting by hashed IP
CREATE INDEX idx_messages_ip_recent
    ON messages (ip_hash, created_at DESC)
    WHERE ip_hash IS NOT NULL;

-- Retry queue for notification emails that failed
CREATE INDEX idx_messages_unsent
    ON messages (created_at)
    WHERE emailed = FALSE;

-- Retry appreciation emails that failed
CREATE INDEX idx_messages_appreciation_unsent
    ON messages (created_at)
    WHERE appreciation_emailed = FALSE;

-- Session cleanup
CREATE INDEX idx_session_expire
    ON session (expire);


-- ###########################################################################################################
-- AUTOMATIC updated_at MAINTENANCE
-- ###########################################################################################################
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER projects_set_updated_at
    BEFORE UPDATE ON projects
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER site_profile_set_updated_at
    BEFORE UPDATE ON site_profile
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER education_set_updated_at
    BEFORE UPDATE ON education
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();


COMMIT;