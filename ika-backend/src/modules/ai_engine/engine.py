"""Cliente y ejecutor de Google Gemini AI para el módulo meteorológico de Ica."""

from __future__ import annotations

import asyncio
import logging
import time
from typing import Optional

from google import genai
from google.genai import types

from src.core.config import configuracion
from src.modules.ai_engine.schemas import (
    NarrativaReevaluacionPlan,
    RecomendacionEnriquecida,
)
from src.shared.ai_logging import registrar_consumo_tokens

logger = logging.getLogger(__name__)


class MotorGeminiClima:
    """Ejecutor de llamadas a Gemini utilizando Structured Outputs."""

    def __init__(self, api_key: str, modelo: str = "gemini-3.1-flash-lite", timeout_segundos: float = 8.0) -> None:
        self._api_key = api_key
        self._modelo = modelo
        self._timeout_segundos = timeout_segundos
        self._client: genai.Client | None = None

    def _obtener_cliente(self) -> genai.Client:
        if self._client is None:
            self._client = genai.Client(api_key=self._api_key)
        return self._client

    async def generar_recomendacion_estructurada(
        self, prompt_xml: str, idioma: str = "es"
    ) -> Optional[RecomendacionEnriquecida]:
        """Invoca a Gemini con Structured Outputs en base al prompt XML estructurado.

        Si el modelo principal falla (p. ej. 404/no disponible), intenta con modelos
        estables de respaldo antes de delegar al fallback determinista.
        """
        if not self._api_key:
            logger.info("[GEMINI-CLIMA] No hay GEMINI_API_KEY configurada; se usará fallback.")
            return None

        modelos_a_probar: list[str] = [self._modelo]
        for candidato in (
            "gemini-flash-lite-latest",
            "gemini-3.5-flash-lite",
            "gemini-3.1-flash-lite",
            "gemini-flash-latest",
        ):
            if candidato not in modelos_a_probar:
                modelos_a_probar.append(candidato)

        client = self._obtener_cliente()
        for modelo_actual in modelos_a_probar:
            t0 = time.time()
            try:
                resp = await asyncio.wait_for(
                    client.aio.models.generate_content(
                        model=modelo_actual,
                        contents=prompt_xml,
                        config=types.GenerateContentConfig(
                            temperature=0.2,
                            response_mime_type="application/json",
                            response_schema=RecomendacionEnriquecida,
                        ),
                    ),
                    timeout=self._timeout_segundos,
                )

                duracion = time.time() - t0

                if not resp.text:
                    logger.warning("[GEMINI-CLIMA] Gemini (%s) devolvió respuesta vacía.", modelo_actual)
                    continue

                registrar_consumo_tokens(
                    operacion="Recomendación Meteorológica Inteligente",
                    modelo=modelo_actual,
                    tiempo_segundos=duracion,
                    usage_metadata=getattr(resp, "usage_metadata", None),
                    detalles_extra=f"Idioma: {idioma} | Salida: JSON estructurado",
                )

                rec = RecomendacionEnriquecida.model_validate_json(resp.text)
                idioma_norm = idioma.strip().lower()
                if idioma_norm in ("jp", "jpn", "ja"):
                    rec.language = "ja"
                elif idioma_norm in ("zh", "zh-cn", "zh-tw", "cn"):
                    rec.language = "zh"
                elif idioma_norm.startswith("en"):
                    rec.language = "en"
                else:
                    rec.language = "es"
                rec.source = "gemini"
                return rec

            except Exception as exc:
                logger.warning(
                    "[GEMINI-CLIMA] Excepción con modelo %s (%s): %s",
                    modelo_actual,
                    type(exc).__name__,
                    exc,
                )
                continue

        return None

    async def reevaluar_plan_estructurado(
        self, prompt_xml: str, idioma: str = "es"
    ) -> Optional[NarrativaReevaluacionPlan]:
        """Invoca a Gemini con el prompt dedicado de re-evaluación de planes guardados."""
        if not self._api_key:
            return None

        modelos_a_probar: list[str] = [self._modelo]
        for candidato in (
            "gemini-flash-lite-latest",
            "gemini-3.5-flash-lite",
            "gemini-3.1-flash-lite",
            "gemini-flash-latest",
        ):
            if candidato not in modelos_a_probar:
                modelos_a_probar.append(candidato)

        client = self._obtener_cliente()
        for modelo_actual in modelos_a_probar:
            t0 = time.time()
            try:
                resp = await asyncio.wait_for(
                    client.aio.models.generate_content(
                        model=modelo_actual,
                        contents=prompt_xml,
                        config=types.GenerateContentConfig(
                            temperature=0.2,
                            response_mime_type="application/json",
                            response_schema=NarrativaReevaluacionPlan,
                        ),
                    ),
                    timeout=self._timeout_segundos,
                )
                if not resp.text:
                    continue
                registrar_consumo_tokens(
                    operacion="Re-evaluación Climática de Plan Guardado",
                    modelo=modelo_actual,
                    tiempo_segundos=time.time() - t0,
                    usage_metadata=getattr(resp, "usage_metadata", None),
                    detalles_extra=f"Idioma: {idioma}",
                )
                return NarrativaReevaluacionPlan.model_validate_json(resp.text)
            except Exception as exc:
                logger.warning(
                    "[GEMINI-PLAN] Excepción con modelo %s (%s): %s",
                    modelo_actual,
                    type(exc).__name__,
                    exc,
                )
                continue
        return None
