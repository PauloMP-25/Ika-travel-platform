"""Agregar facebook_url y tiktok_url en agency, e is_verified en users.

Revision ID: d9e8f7a6b5c4
Revises: c7f3a9d21b64
Create Date: 2026-12-06 23:25:00.000000
"""

from typing import Sequence, Union

from alembic import op

revision: str = "d9e8f7a6b5c4"
down_revision: Union[str, None] = "c7f3a9d21b64"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute(
        "ALTER TABLE agency "
        "ADD COLUMN IF NOT EXISTS facebook_url VARCHAR(300), "
        "ADD COLUMN IF NOT EXISTS tiktok_url VARCHAR(300);"
    )
    op.execute(
        "ALTER TABLE users "
        "ADD COLUMN IF NOT EXISTS is_verified BOOLEAN NOT NULL DEFAULT true;"
    )


def downgrade() -> None:
    op.execute("ALTER TABLE users DROP COLUMN IF EXISTS is_verified;")
    op.execute(
        "ALTER TABLE agency "
        "DROP COLUMN IF EXISTS tiktok_url, "
        "DROP COLUMN IF EXISTS facebook_url;"
    )
