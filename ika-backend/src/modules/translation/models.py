"""Diccionario personal de frases traducidas ("Mis frases").

Cada turista guarda las frases que le sirven para no volver a traducirlas, y
las recupera desde cualquier teléfono porque viven en la base de datos y no
solo en el aparato.
"""
import uuid
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Index, String, Text, Uuid
from sqlalchemy.orm import Mapped, mapped_column
from sqlalchemy.sql import func

from src.core.database import Base


class UserSavedPhrase(Base):
    __tablename__ = "user_saved_phrases"
    __table_args__ = (
        # Se consulta siempre "las frases de este usuario, las ultimas
        # primero": sin este indice la lista crece y la consulta se arrastra.
        Index("ix_user_saved_phrases_user_fecha", "user_id", "created_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(
        Uuid, ForeignKey("users.id", ondelete="CASCADE"), index=True, nullable=False
    )
    source_text: Mapped[str] = mapped_column(Text, nullable=False)
    translated_text: Mapped[str] = mapped_column(Text, nullable=False)
    source_lang: Mapped[str] = mapped_column(String(8), nullable=False)
    target_lang: Mapped[str] = mapped_column(String(8), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
