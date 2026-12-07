"""Agregar latitude y longitude a agency para visualización en mapa.

Revision ID: e1f2a3b4c5d6
Revises: d9e8f7a6b5c4
Create Date: 2026-12-07 00:36:00.000000
"""

from typing import Sequence, Union

from alembic import op

revision: str = "e1f2a3b4c5d6"
down_revision: Union[str, None] = "d9e8f7a6b5c4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute(
        "ALTER TABLE agency "
        "ADD COLUMN IF NOT EXISTS latitude DOUBLE PRECISION, "
        "ADD COLUMN IF NOT EXISTS longitude DOUBLE PRECISION;"
    )


def downgrade() -> None:
    op.execute(
        "ALTER TABLE agency "
        "DROP COLUMN IF EXISTS longitude, "
        "DROP COLUMN IF EXISTS latitude;"
    )
