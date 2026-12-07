"""Pruebas unitarias para narrativa enriquecida, normalización climática y Plan del Día (3 franjas)."""

from datetime import datetime, timezone
from types import SimpleNamespace
from uuid import uuid4

from src.modules.ai_engine.recommender import construir_fallback_enriquecido
from src.modules.weather.schemas import ClimaActualResponse, RecomendacionResponse
from src.modules.weather.scoring import ResultadoRecomendacion
from src.modules.weather.service import (
    _construir_plan_del_dia,
    _normalizar_descripcion_clima,
)


def _clima_demo() -> ClimaActualResponse:
    ahora = datetime.now(timezone.utc)
    return ClimaActualResponse(
        destino="Ica",
        temperatura_actual=27.0,
        sensacion_termica=28.0,
        probabilidad_precipitacion=5.0,
        humedad=55.0,
        velocidad_viento=18.0,
        rafagas_viento=24.0,
        indice_uv=7.0,
        descripcion_clima="Muy nubloso",
        visibilidad=10.0,
        hora_amanecer=ahora,
        hora_atardecer=ahora,
        fecha_hora_pronostico=ahora,
        origen_api="test",
    )


def test_normalizar_descripcion_clima_muy_nuboso() -> None:
    assert _normalizar_descripcion_clima("Muy nuboso") == "Muy nubloso"
    assert _normalizar_descripcion_clima("muy nuboso con claros") == "Muy nubloso con claros"
    assert _normalizar_descripcion_clima("Despejado") == "Despejado"


def test_fallback_enriquecido_siempre_incluye_narrativa_y_consejos() -> None:
    res = ResultadoRecomendacion(
        score=0.92,
        nivel="excelente",
        texto="Base",
        factores={},
        consejos=[],
        perfil="aventura en desierto",
    )
    fb = construir_fallback_enriquecido(
        nombre_atractivo="Oasis de Huacachina",
        resultado=res,
        temperatura=28.0,
        uv=7.0,
        viento=12.0,
        idioma="es",
    )
    assert fb.source == "fallback"
    assert "Huacachina" in fb.summary
    assert len(fb.climate_justification) > 20
    assert len(fb.precautions) >= 1
    assert len(fb.clothing) >= 3


def test_construir_plan_del_dia_genera_tres_franjas_distintas() -> None:
    ahora = datetime.now(timezone.utc)
    a1 = SimpleNamespace(
        id=uuid4(),
        name="Islas Ballestas",
        latitude=-13.8341,
        longitude=-76.2488,
        categories=[SimpleNamespace(slug="naturaleza")],
    )
    a2 = SimpleNamespace(
        id=uuid4(),
        name="Oasis de Huacachina",
        latitude=-14.0875,
        longitude=-75.7630,
        categories=[SimpleNamespace(slug="aventura")],
    )
    a3 = SimpleNamespace(
        id=uuid4(),
        name="Bodega Tacama",
        latitude=-14.0017,
        longitude=-75.7168,
        categories=[SimpleNamespace(slug="enoturismo")],
    )
    ranking = [
        RecomendacionResponse(
            atractivo_id=a.id,
            atractivo_nombre=a.name,
            score=0.95 - idx * 0.05,
            nivel="excelente",
            recommendation_text="OK",
            consejos=[],
            generated_at=ahora,
        )
        for idx, a in enumerate([a2, a1, a3])
    ]
    bloques = _construir_plan_del_dia(
        ranking=ranking,
        atractivos_por_id={a1.id: a1, a2.id: a2, a3.id: a3},
        clima=_clima_demo(),
        idioma="es",
    )
    assert len(bloques) == 3
    assert [b.franja for b in bloques] == ["manana", "tarde", "noche"]
    assert len({b.atractivo_id for b in bloques}) == 3
    for b in bloques:
        assert b.horario_sugerido
        assert b.motivo
        assert len(b.objetos_recomendados) >= 3
    # Islas Ballestas nunca debe asignarse a la franja nocturna
    bloque_noche = next(b for b in bloques if b.franja == "noche")
    assert "ballestas" not in bloque_noche.atractivo_nombre.lower()


def test_seleccionar_perfil_islas_ballestas_es_naturaleza_marina() -> None:
    from src.modules.weather.rules import seleccionar_perfil

    perfil = seleccionar_perfil(["aventura", "naturaleza"], "Islas Ballestas")
    assert perfil.codigo_categoria == "naturaleza_marina"


def test_prompt_reevaluacion_plan_incluye_narrativa_previa_y_clima() -> None:
    from src.modules.ai_engine.prompts.prompt_reevaluacion_plan import (
        generar_prompt_reevaluacion_plan,
    )

    xml = generar_prompt_reevaluacion_plan(
        nombre_plan="Mi Sábado en Ica",
        recomendacion_anterior="Excelente clima en Huacachina ayer.",
        paradas_resumen=[
            {
                "franja": "manana",
                "horario_sugerido": "08:30 - 12:00",
                "atractivo_nombre": "Islas Ballestas",
                "estado": "reemplazar",
                "alternativa_nombre": "Museo Regional de Ica",
            }
        ],
        clima_anterior={"temperatura": 24, "viento": 10, "uv": 5, "descripcion": "Despejado"},
        clima_actual={"temperatura": 31, "viento": 42, "uv": 11, "humedad": 40, "descripcion": "Viento fuerte"},
        alertas_activas=["Paracas: Vientos Paracas > 40 km/h"],
        alternativas_disponibles=["Museo Regional de Ica", "Viña Tacama"],
        idioma="es",
    )
    assert "Mi Sábado en Ica" in xml
    assert "Excelente clima en Huacachina ayer." in xml
    assert "Museo Regional de Ica" in xml
    assert "42 km/h" in xml
