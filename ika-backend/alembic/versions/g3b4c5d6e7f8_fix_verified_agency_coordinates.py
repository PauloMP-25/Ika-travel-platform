"""Corrige y completa coordenadas GPS verificadas en tierra para las agencias DIRCETUR de Ica y Paracas.

Revision ID: g3b4c5d6e7f8
Revises: f2a3b4c5d6e7
Create Date: 2026-12-07
"""

from __future__ import annotations

import sqlalchemy as sa
from alembic import op

revision: str = "g3b4c5d6e7f8"
down_revision: str | None = "f2a3b4c5d6e7"
branch_labels = None
depends_on = None

# Coordenadas verificadas en tierra firme (OpenStreetMap / Google Maps / fuentes web de agencias)
_COORDENADAS_VERIFICADAS: list[tuple[str, float, float]] = [
    # Paracas (El Chaco — tierra firme)
    ("20494587115", -13.831199, -76.246675),  # Ballestas Expeditions Travel Agency S.R.L.
    ("20494796202", -13.834270, -76.249250),  # Paracas Explorer S.A.C.
    ("20452616549", -13.832336, -76.247150),  # Paracas Overland S.A.C.
    ("20494562716", -13.832850, -76.248450),  # Paracas Sight & Tours S.A.C.
    # Ica (Av. La Angostura y Cercado — tierra firme)
    ("20452606233", -14.049418, -75.753946),  # Candelabro Travel S.A.C.
    ("20279428570", -14.049680, -75.754250),  # Huacachina Tours S.A.C.
    ("20600495519", -14.065200, -75.728550),  # Ica Trip Agency S.A.C.
    ("20601775540", -14.063582, -75.729218),  # Inversiones Turísticas Ica S.A.C.
    ("20600883446", -14.084655, -75.731650),  # Oro Travel Peru S.A.C.
    ("20604989958", -14.071836, -75.727962),  # Turismo Ica Peru E.I.R.L.
]


def upgrade() -> None:
    conn = op.get_bind()
    for ruc, lat, lon in _COORDENADAS_VERIFICADAS:
        conn.execute(
            sa.text(
                "UPDATE agency SET latitude = :lat, longitude = :lon WHERE ruc = :ruc"
            ),
            {"lat": lat, "lon": lon, "ruc": ruc},
        )


def downgrade() -> None:
    pass
