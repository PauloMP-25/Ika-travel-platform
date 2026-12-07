# -*- coding: utf-8 -*-
"""Asigna a cada atractivo sus fotos reales, alojadas en Cloudinary.

Por que existe este script y no basta con el seed: el seed solo repone
imagenes cuando la ficha no tiene ninguna o cuando apuntan a placehold.co.
Aqui hay que **sustituir** fotos que si existen pero son de otro sitio (la
Plaza de Armas mostraba sandboarding y una foto del Senor de Luren; Playa Roja,
La Mina y Marcona compartian las mismas fotos de la Reserva).

Y por que Cloudinary y no raw.githubusercontent.com, que es lo que habia:
GitHub limita las peticiones por volumen y no tiene cache de borde. Al
comprobar 36 imagenes seguidas empezo a rechazarlas, asi que con varios
turistas a la vez las fotos dejarian de cargar.

Es idempotente: se puede ejecutar las veces que haga falta.

    python -m scripts.asignar_imagenes            # aplica los cambios
    python -m scripts.asignar_imagenes --simular  # solo dice que haria
"""
import asyncio
import sys

from sqlalchemy import select
from sqlalchemy.orm import selectinload

from src.core.database import SesionAsincronaLocal, motor
from src.modules.catalog.models import Attraction, AttractionImage, Category

# Nombre exacto del atractivo en la base de datos -> sus fotos, en orden.
# La primera es la portada.
# Solo formatos que Flutter sabe dibujar: JPEG, PNG, GIF o WebP. Una foto en
# AVIF o HEIC no da error, simplemente sale el hueco en blanco, que es lo que
# pasaba con la portada de la Bodega Sotelo.
FOTOS: dict[str, list[str]] = {
    "Plaza de Armas de Ica": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647655/ika-travel/plaza-de-armas-de-ica/01-captura-de-pantalla-2025-12-13-110534.png",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647656/ika-travel/plaza-de-armas-de-ica/02-obeliscos-representando-culturas-nazca-y-paracas.webp",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647657/ika-travel/plaza-de-armas-de-ica/03-images-1.jpg",
    ],
    "Playa Roja": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647658/ika-travel/playa-roja/01-caption.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647659/ika-travel/playa-roja/02-images.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647660/ika-travel/playa-roja/03-images-3.jpg",
    ],
    "Playa La Mina": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647661/ika-travel/playa-la-mina/01-playa-mina.webp",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647662/ika-travel/playa-la-mina/02-me-encanto-tanto-este.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647670/ika-travel/playa-la-mina/03-xs3ejwepxbd4jhhe4pasge7q5e.png",
    ],
    "Cañón de los Perdidos": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647671/ika-travel/canon-de-los-perdidos/01-ca%C3%B1on-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647672/ika-travel/canon-de-los-perdidos/02-ca%C3%B1on-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647674/ika-travel/canon-de-los-perdidos/03-ca%C3%B1on-3.jpg",
    ],
    "Palmera de las 7 Cabezas (Cachiche)": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647675/ika-travel/palmera-de-las-7-cabezas/01-cachiche-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647676/ika-travel/palmera-de-las-7-cabezas/02-cachiche-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647678/ika-travel/palmera-de-las-7-cabezas/03-cachiche-3.jpg",
    ],
    "Bodega y Viñedos Sotelo (Subtanjalla)": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647680/ika-travel/bodega-y-vinedos-sotelo/02-images.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647681/ika-travel/bodega-y-vinedos-sotelo/03-images-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647682/ika-travel/bodega-y-vinedos-sotelo/04-images-2.jpg",
    ],
    "Bodega Tres Generaciones (Subtanjalla)": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647683/ika-travel/bodega-tres-generaciones/01-vi%C3%B1edo-piscos-artesanales-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647684/ika-travel/bodega-tres-generaciones/02-vi%C3%B1edo-piscos-artesanales-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647685/ika-travel/bodega-tres-generaciones/03-vi%C3%B1edo-piscos-artesanales-3.jpg",
    ],
    "Viña Tacama": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647686/ika-travel/vina-tacama/01-carrusel-2-vinos.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647687/ika-travel/vina-tacama/02-detalle-vinos-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647689/ika-travel/vina-tacama/03-detalle-vinos-3.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647691/ika-travel/vina-tacama/04-act-vinos.jpg",
    ],
    "Islas Ballestas": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647692/ika-travel/islas-ballestas/01-act-ballestas1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647693/ika-travel/islas-ballestas/02-detalle-ballestas-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647694/ika-travel/islas-ballestas/03-detalle-ballestas-3.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647695/ika-travel/islas-ballestas/04-candelabro-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647696/ika-travel/islas-ballestas/05-candelabro-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647697/ika-travel/islas-ballestas/06-candelabro-3.jpg",
    ],
    "Oasis de Huacachina": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647698/ika-travel/oasis-de-huacachina/01-carrusel-1-huacachina.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647699/ika-travel/oasis-de-huacachina/02-detalle-sandboarding-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647699/ika-travel/oasis-de-huacachina/03-detalle-sandboarding-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647700/ika-travel/oasis-de-huacachina/04-carrusel-3-sandboarding.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647701/ika-travel/oasis-de-huacachina/05-act-buggy1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647701/ika-travel/oasis-de-huacachina/06-detalle-buggy-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647703/ika-travel/oasis-de-huacachina/07-detalle-buggy-3.jpg",
    ],
    "Playa Hermosa de Marcona": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796648261/ika-travel/playa-hermosa-de-marcona/01-images.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796648262/ika-travel/playa-hermosa-de-marcona/02-images-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796648263/ika-travel/playa-hermosa-de-marcona/03-images-2.jpg",
    ],
    "Reserva Nacional de Paracas": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647704/ika-travel/reserva-nacional-de-paracas/01-act-reserva1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647705/ika-travel/reserva-nacional-de-paracas/02-detalle-reserva-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647706/ika-travel/reserva-nacional-de-paracas/03-detalle-reserva-3.jpg",
    ],
}

SIN_FOTOS_PROPIAS: list[str] = []

# Lugares que todavia no estan en el catalogo y se dan de alta aqui.
#
# AVISO sobre las coordenadas: son aproximadas, tomadas de la ubicacion
# conocida de cada sitio en la ciudad de Ica. NO estan medidas sobre el
# terreno. Conviene corregirlas desde el panel DIRCETUR (Editar ficha ->
# Ubicacion en el mapa), que ya permite escribirlas, antes de confiar en el
# boton "Ver en el mapa" del turista.
NUEVOS: list[dict] = [
    {
        "name": "Museo Regional de Ica",
        "description": (
            "Museo regional con una de las colecciones mas completas de las "
            "culturas Paracas, Nasca e Ica: fardos funerarios, textiles, "
            "ceramica y craneos con trepanaciones. Es la mejor parada para "
            "entender que se estuvo viendo despues de recorrer el desierto."
        ),
        "official_recommendation": (
            "Visitalo al inicio del viaje: lo que se aprende aqui cambia como "
            "se miran las lineas y los oasis despues."
        ),
        "district": "Ica",
        "latitude": -14.0869,
        "longitude": -75.7297,
        "visit_duration_minutes": 90,
        "categories": ["cultural"],
        "images": [
            "https://res.cloudinary.com/divad3mq2/image/upload/v1796647707/ika-travel/museo-regional-de-ica/01-museo-1.jpg",
            "https://res.cloudinary.com/divad3mq2/image/upload/v1796647709/ika-travel/museo-regional-de-ica/02-museo-2.jpg",
            "https://res.cloudinary.com/divad3mq2/image/upload/v1796647711/ika-travel/museo-regional-de-ica/03-museo-3.jpg",
        ],
    },
    {
        "name": "Santuario del Senor de Luren",
        "description": (
            "Santuario del patron de Ica y centro de la devocion mas arraigada "
            "de la ciudad. El templo actual se reconstruyo tras los terremotos "
            "que derribaron el anterior, y en octubre congrega las procesiones "
            "mas concurridas de la region."
        ),
        "official_recommendation": (
            "Si viajas en octubre, consulta las fechas de la procesion: la "
            "ciudad cambia por completo esos dias."
        ),
        "district": "Ica",
        "latitude": -14.0745,
        "longitude": -75.7265,
        "visit_duration_minutes": 45,
        "categories": ["cultural"],
        "images": [
            "https://res.cloudinary.com/divad3mq2/image/upload/v1796647712/ika-travel/senor-de-luren/01-se%C3%B1or-l-1.jpg",
            "https://res.cloudinary.com/divad3mq2/image/upload/v1796647713/ika-travel/senor-de-luren/02-se%C3%B1or-l-2.jpg",
            "https://res.cloudinary.com/divad3mq2/image/upload/v1796647714/ika-travel/senor-de-luren/03-se%C3%B1or-l-3.jpg",
        ],
    },
]



async def principal(simular: bool) -> None:
    async with SesionAsincronaLocal() as db:
        cambiados = sin_encontrar = iguales = 0

        for nombre, urls in FOTOS.items():
            fila = await db.execute(
                select(Attraction)
                .where(Attraction.name == nombre)
                .options(selectinload(Attraction.images))
            )
            atr = fila.scalar_one_or_none()
            if atr is None:
                print(f"  NO EXISTE  {nombre}")
                sin_encontrar += 1
                continue

            actuales = [i.url for i in sorted(atr.images, key=lambda i: i.display_order)]
            if actuales == urls:
                iguales += 1
                continue

            print(f"  {'(simulado) ' if simular else ''}{nombre}")
            print(f"      antes: {len(actuales)} fotos")
            print(f"      ahora: {len(urls)} fotos")
            if not simular:
                atr.images.clear()
                await db.flush()
                for n, url in enumerate(urls):
                    atr.images.append(AttractionImage(url=url, display_order=n))
            cambiados += 1

        # --- Altas de lugares que aun no estan en el catalogo ---
        creados = ya_estaban = 0
        for datos in NUEVOS:
            fila = await db.execute(
                select(Attraction)
                .where(Attraction.name == datos["name"])
                .options(selectinload(Attraction.images))
            )
            if fila.scalar_one_or_none() is not None:
                ya_estaban += 1
                continue

            # Las categorias tienen que existir ya; no se inventan aqui, que
            # crear una por un error de escritura ensuciaria los filtros de
            # toda la app.
            cats = []
            for slug in datos["categories"]:
                c = (
                    await db.execute(select(Category).where(Category.slug == slug))
                ).scalar_one_or_none()
                if c is None:
                    print(f"  AVISO  categoria '{slug}' no existe; se omite")
                    continue
                cats.append(c)

            print(f"  {'(simulado) ' if simular else ''}ALTA  {datos['name']}")
            if not simular:
                atr = Attraction(
                    name=datos["name"],
                    description=datos["description"],
                    official_recommendation=datos["official_recommendation"],
                    district=datos["district"],
                    latitude=datos["latitude"],
                    longitude=datos["longitude"],
                    visit_duration_minutes=datos["visit_duration_minutes"],
                    categories=cats,
                    images=[
                        AttractionImage(url=u, display_order=n)
                        for n, u in enumerate(datos["images"])
                    ],
                )
                db.add(atr)
            creados += 1

        if not simular:
            await db.commit()

        print()
        print(f"  actualizados: {cambiados}")
        print(f"  ya correctos: {iguales}")
        print(f"  dados de alta: {creados}")
        if ya_estaban:
            print(f"  altas que ya existian: {ya_estaban}")
        if sin_encontrar:
            print(f"  no encontrados en la BD: {sin_encontrar}")
        for n in SIN_FOTOS_PROPIAS:
            print(f"  SIN FOTO PROPIA, sin tocar: {n}")

    await motor.dispose()


if __name__ == "__main__":
    asyncio.run(principal("--simular" in sys.argv))
