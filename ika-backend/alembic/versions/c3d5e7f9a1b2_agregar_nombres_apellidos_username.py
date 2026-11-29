"""agregar users.first_name, users.last_name y users.username (edición de perfil)

Revision ID: c3d5e7f9a1b2
Revises: 4c8877ef9901
Create Date: 2026-11-28 00:00:00.000000

Edición de perfil:
- `first_name` / `last_name`: nombres y apellidos por separado (nulos en las
  cuentas existentes; `full_name` no se toca y se sigue usando para mostrar).
- `username`: nombre de usuario único, guardado en minúsculas. Nulo hasta que
  el usuario lo elige.

Solo agrega columnas nulables: no reescribe datos existentes (tampoco los
correos).
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = 'c3d5e7f9a1b2'
down_revision: Union[str, Sequence[str], None] = '4c8877ef9901'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column('users', sa.Column('first_name', sa.String(length=50), nullable=True))
    op.add_column('users', sa.Column('last_name', sa.String(length=50), nullable=True))
    op.add_column('users', sa.Column('username', sa.String(length=30), nullable=True))
    op.create_unique_constraint('uq_users_username', 'users', ['username'])


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_constraint('uq_users_username', 'users', type_='unique')
    op.drop_column('users', 'username')
    op.drop_column('users', 'last_name')
    op.drop_column('users', 'first_name')
