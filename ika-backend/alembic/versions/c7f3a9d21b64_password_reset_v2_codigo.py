"""password_reset v2: attempts + tabla password_reset_authorizations (RF-03 v2)

Revision ID: c7f3a9d21b64
Revises: 4c8877ef9901
Create Date: 2026-11-28 00:00:00.000000

RF-03 v2 · Recuperación de contraseña por código de 6 dígitos:
- `password_reset_tokens.attempts`: intentos fallidos de verificación del
  código vigente (máximo 3; el incremento es un UPDATE condicional atómico).
- Invalidación controlada de los códigos antiguos (flujo por enlace) al
  migrar: se fija `used_at` a los que seguían activos; no se borra ninguna
  fila ni ningún usuario.
- `password_reset_authorizations`: autorización temporal opaca que solo se
  emite al validar el código; se guarda **solo** su HMAC-SHA256 (jamás el
  valor en claro), con expiración (10 min) y marca de uso (un solo uso).
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = 'c7f3a9d21b64'
down_revision: Union[str, Sequence[str], None] = '4c8877ef9901'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    # 1) Contador de intentos fallidos del código (0 por defecto).
    op.add_column(
        'password_reset_tokens',
        sa.Column('attempts', sa.Integer(), nullable=False, server_default='0'),
    )

    # 2) Invalidación controlada de los códigos del flujo anterior (por
    #    enlace): los que seguían activos quedan marcados como usados.
    #    No se borra ninguna fila ni ningún usuario.
    op.execute(
        sa.text(
            "UPDATE password_reset_tokens SET used_at = now() "
            "WHERE used_at IS NULL"
        )
    )

    # 3) Autorización temporal (un solo uso, 10 minutos, solo hash).
    op.create_table(
        'password_reset_authorizations',
        sa.Column('id', sa.Uuid(), nullable=False),
        sa.Column('user_id', sa.Uuid(), nullable=False),
        sa.Column('code_id', sa.Uuid(), nullable=True),
        sa.Column('token_hash', sa.String(length=64), nullable=False),
        sa.Column(
            'created_at',
            sa.DateTime(timezone=True),
            server_default=sa.text('now()'),
            nullable=False,
        ),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('used_at', sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(['user_id'], ['users.id'], ondelete='CASCADE'),
        sa.ForeignKeyConstraint(
            ['code_id'], ['password_reset_tokens.id'], ondelete='SET NULL'
        ),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint(
            'token_hash', name='uq_password_reset_authorizations_token_hash'
        ),
    )
    op.create_index(
        'ix_password_reset_authorizations_user_id',
        'password_reset_authorizations',
        ['user_id'],
        unique=False,
    )


def downgrade() -> None:
    """Downgrade schema (reversible: deshace exactamente lo del upgrade)."""
    op.drop_index(
        'ix_password_reset_authorizations_user_id',
        table_name='password_reset_authorizations',
    )
    op.drop_table('password_reset_authorizations')

    # No se restauran los `used_at` de los códigos invalidados (no hay forma
    # segura de conocer su estado previo); sí se elimina la columna.
    op.drop_column('password_reset_tokens', 'attempts')
