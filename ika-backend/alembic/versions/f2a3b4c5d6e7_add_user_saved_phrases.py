"""Tabla user_saved_phrases: el diccionario personal del turista.

Revision ID: f2a3b4c5d6e7
Revises: e1f2a3b4c5d6
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "f2a3b4c5d6e7"
down_revision: Union[str, None] = "e1f2a3b4c5d6"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # `IF NOT EXISTS` porque el arranque de la app crea esta misma tabla de
    # forma idempotente (ver `ciclo_de_vida` en src/main.py). Sin esto, el
    # orden entre el redeploy y la migracion decidiria si falla o no.
    op.execute(
        """
        CREATE TABLE IF NOT EXISTS user_saved_phrases (
            id UUID PRIMARY KEY,
            user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
            source_text TEXT NOT NULL,
            translated_text TEXT NOT NULL,
            source_lang VARCHAR(8) NOT NULL,
            target_lang VARCHAR(8) NOT NULL,
            created_at TIMESTAMPTZ NOT NULL DEFAULT now()
        );
        """
    )
    op.execute(
        "CREATE INDEX IF NOT EXISTS ix_user_saved_phrases_user_fecha "
        "ON user_saved_phrases (user_id, created_at);"
    )
    op.execute(
        "CREATE INDEX IF NOT EXISTS ix_user_saved_phrases_user_id "
        "ON user_saved_phrases (user_id);"
    )


def downgrade() -> None:
    op.execute("DROP TABLE IF EXISTS user_saved_phrases;")
